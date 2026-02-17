import SwiftUI
import WebKit

/// WKWebView wrapper that loads Open WebUI and bridges HealthKit data via JavaScript.
struct OpenWebUIView: UIViewRepresentable {
    @EnvironmentObject var appState: AppState
    @EnvironmentObject var healthKitManager: HealthKitManager

    func makeCoordinator() -> Coordinator {
        Coordinator(appState: appState, healthKitManager: healthKitManager)
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()

        // Register the native bridge message handler
        let contentController = WKUserContentController()
        contentController.add(context.coordinator, name: "healthKit")

        // Inject the HealthKit JavaScript bridge on page load
        let bridgeScript = WKUserScript(
            source: Self.healthKitBridgeJS,
            injectionTime: .atDocumentEnd,
            forMainFrameOnly: true
        )
        contentController.addUserScript(bridgeScript)

        config.userContentController = contentController
        config.websiteDataStore = .default()

        // Allow media playback inline (for audio features)
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = true
        webView.scrollView.contentInsetAdjustmentBehavior = .always

        #if DEBUG
        if #available(iOS 16.4, *) {
            webView.isInspectable = true
        }
        #endif

        context.coordinator.webView = webView
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        guard let url = appState.baseURL else { return }

        // Only load if the URL changed or hasn't loaded yet
        if webView.url?.host != url.host {
            var request = URLRequest(url: url)
            request.setValue("Bearer \(appState.apiToken)", forHTTPHeaderField: "Authorization")
            webView.load(request)
        }
    }

    // MARK: - JavaScript Bridge

    /// JavaScript injected into the web page to expose a `window.healthKit` API.
    static let healthKitBridgeJS = """
    (function() {
        // Pending callbacks indexed by request ID
        const pendingCallbacks = {};
        let nextId = 1;

        window.healthKit = {
            // Check if the native bridge is available
            isAvailable: function() {
                return typeof window.webkit !== 'undefined' &&
                       typeof window.webkit.messageHandlers !== 'undefined' &&
                       typeof window.webkit.messageHandlers.healthKit !== 'undefined';
            },

            // Request a health data summary for the given number of days
            getSummary: function(days) {
                return new Promise(function(resolve, reject) {
                    const id = nextId++;
                    pendingCallbacks[id] = { resolve: resolve, reject: reject };
                    window.webkit.messageHandlers.healthKit.postMessage({
                        action: 'getSummary',
                        id: id,
                        days: days || 7
                    });
                });
            },

            // Get a formatted text summary suitable for pasting into a chat
            getContextString: function(days) {
                return new Promise(function(resolve, reject) {
                    const id = nextId++;
                    pendingCallbacks[id] = { resolve: resolve, reject: reject };
                    window.webkit.messageHandlers.healthKit.postMessage({
                        action: 'getContextString',
                        id: id,
                        days: days || 7
                    });
                });
            },

            // Get daily data points for a specific metric
            getDailyData: function(metricId, days) {
                return new Promise(function(resolve, reject) {
                    const id = nextId++;
                    pendingCallbacks[id] = { resolve: resolve, reject: reject };
                    window.webkit.messageHandlers.healthKit.postMessage({
                        action: 'getDailyData',
                        id: id,
                        metricId: metricId,
                        days: days || 30
                    });
                });
            },

            // Internal: resolve a pending callback from native code
            _resolve: function(id, data) {
                if (pendingCallbacks[id]) {
                    pendingCallbacks[id].resolve(data);
                    delete pendingCallbacks[id];
                }
            },

            // Internal: reject a pending callback from native code
            _reject: function(id, error) {
                if (pendingCallbacks[id]) {
                    pendingCallbacks[id].reject(new Error(error));
                    delete pendingCallbacks[id];
                }
            }
        };

        console.log('[HealthKit Bridge] Initialized. Use window.healthKit.getSummary() to access health data.');
    })();
    """;

    // MARK: - Coordinator

    class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        let appState: AppState
        let healthKitManager: HealthKitManager
        weak var webView: WKWebView?

        init(appState: AppState, healthKitManager: HealthKitManager) {
            self.appState = appState
            self.healthKitManager = healthKitManager
        }

        // MARK: WKScriptMessageHandler

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.name == "healthKit",
                  let body = message.body as? [String: Any],
                  let action = body["action"] as? String,
                  let id = body["id"] as? Int else {
                return
            }

            Task {
                await handleBridgeMessage(action: action, id: id, body: body)
            }
        }

        @MainActor
        private func handleBridgeMessage(action: String, id: Int, body: [String: Any]) async {
            switch action {
            case "getSummary":
                let days = body["days"] as? Int ?? 7
                let summary = await healthKitManager.fetchSummary(days: days)
                let encoder = JSONEncoder()
                encoder.dateEncodingStrategy = .iso8601
                if let data = try? encoder.encode(summary),
                   let json = String(data: data, encoding: .utf8) {
                    resolveCallback(id: id, data: json)
                } else {
                    rejectCallback(id: id, error: "Failed to encode health data")
                }

            case "getContextString":
                let days = body["days"] as? Int ?? 7
                let summary = await healthKitManager.fetchSummary(days: days)
                let contextString = summary.asContextString()
                let escaped = contextString
                    .replacingOccurrences(of: "\\", with: "\\\\")
                    .replacingOccurrences(of: "'", with: "\\'")
                    .replacingOccurrences(of: "\n", with: "\\n")
                resolveCallback(id: id, data: "'\(escaped)'")

            case "getDailyData":
                guard let metricId = body["metricId"] as? String,
                      let dataType = HealthDataType.allCases.first(where: { $0.rawValue == metricId }) else {
                    rejectCallback(id: id, error: "Unknown metric ID")
                    return
                }
                let days = body["days"] as? Int ?? 30
                let points = await healthKitManager.fetchDailyDataPoints(dataType: dataType, days: days)
                let encoder = JSONEncoder()
                encoder.dateEncodingStrategy = .iso8601
                if let data = try? encoder.encode(points),
                   let json = String(data: data, encoding: .utf8) {
                    resolveCallback(id: id, data: json)
                } else {
                    rejectCallback(id: id, error: "Failed to encode data points")
                }

            default:
                rejectCallback(id: id, error: "Unknown action: \(action)")
            }
        }

        private func resolveCallback(id: Int, data: String) {
            let js = "window.healthKit._resolve(\(id), \(data));"
            webView?.evaluateJavaScript(js)
        }

        private func rejectCallback(id: Int, error: String) {
            let escaped = error.replacingOccurrences(of: "'", with: "\\'")
            let js = "window.healthKit._reject(\(id), '\(escaped)');"
            webView?.evaluateJavaScript(js)
        }

        // MARK: WKNavigationDelegate

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            // When health is connected, sync data to server on page load
            // so the HealthKit tool always has fresh data
            if appState.healthConnected {
                Task {
                    let syncService = HealthSyncService(appState: appState, healthKitManager: healthKitManager)
                    await syncService.sync()
                }
            }
        }

        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
            // Allow navigation within the Open WebUI domain; open external links in Safari
            if let url = navigationAction.request.url,
               let serverHost = appState.baseURL?.host,
               url.host != serverHost,
               navigationAction.navigationType == .linkActivated {
                await UIApplication.shared.open(url)
                return .cancel
            }
            return .allow
        }

        /// Inject a health summary as system context when the page loads.
        @MainActor
        private func injectHealthContextOnLoad() async {
            let summary = await healthKitManager.fetchSummary(days: appState.healthContextDays)
            let context = summary.asContextString()

            // Store health context in localStorage for Open WebUI custom scripts to access
            let escaped = context
                .replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "'", with: "\\'")
                .replacingOccurrences(of: "\n", with: "\\n")

            let js = "localStorage.setItem('healthkit_context', '\(escaped)');"
            try? await webView?.evaluateJavaScript(js)
        }
    }
}
