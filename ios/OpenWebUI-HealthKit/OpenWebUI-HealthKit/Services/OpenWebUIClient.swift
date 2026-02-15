import Foundation

/// API client for interacting with the Open WebUI backend.
/// Used for operations that go beyond the embedded WebView,
/// such as programmatically creating chats with health context.
class OpenWebUIClient {
    let baseURL: URL
    let apiToken: String

    private let session: URLSession
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    init(baseURL: URL, apiToken: String) {
        self.baseURL = baseURL
        self.apiToken = apiToken

        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 30
        self.session = URLSession(configuration: config)

        encoder.dateEncodingStrategy = .iso8601
        decoder.dateDecodingStrategy = .iso8601
    }

    // MARK: - Health Check

    func checkHealth() async throws -> Bool {
        let url = baseURL.appendingPathComponent("health")
        let (_, response) = try await request(url: url, method: "GET")
        return (response as? HTTPURLResponse)?.statusCode == 200
    }

    // MARK: - Models

    struct ModelListResponse: Codable {
        let data: [Model]
    }

    struct Model: Codable {
        let id: String
        let name: String?
    }

    func listModels() async throws -> [Model] {
        let url = baseURL.appendingPathComponent("api/models")
        let (data, _) = try await request(url: url, method: "GET")
        let response = try decoder.decode(ModelListResponse.self, from: data)
        return response.data
    }

    // MARK: - Chat with Health Context

    struct ChatRequest: Codable {
        let model: String
        let messages: [ChatMessage]
        let stream: Bool
    }

    struct ChatMessage: Codable {
        let role: String
        let content: String
    }

    struct ChatResponse: Codable {
        let id: String?
        let choices: [Choice]?
    }

    struct Choice: Codable {
        let message: ChatMessage?
    }

    /// Send a chat completion request with health data injected as system context.
    func chatWithHealthContext(
        model: String,
        userMessage: String,
        healthContext: String
    ) async throws -> String {
        let url = baseURL.appendingPathComponent("api/chat/completions")

        let systemMessage = ChatMessage(
            role: "system",
            content: """
            You are a helpful health assistant. The user has shared their HealthKit data with you. \
            Use this data to provide personalized health insights when relevant. \
            Always remind the user that you are not a medical professional and they should \
            consult their doctor for medical advice.

            \(healthContext)
            """
        )

        let userMsg = ChatMessage(role: "user", content: userMessage)

        let chatRequest = ChatRequest(
            model: model,
            messages: [systemMessage, userMsg],
            stream: false
        )

        let body = try encoder.encode(chatRequest)
        let (data, _) = try await request(url: url, method: "POST", body: body)
        let response = try decoder.decode(ChatResponse.self, from: data)

        return response.choices?.first?.message?.content ?? "No response received."
    }

    // MARK: - Private

    private func request(url: URL, method: String, body: Data? = nil) async throws -> (Data, URLResponse) {
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.setValue("Bearer \(apiToken)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.httpBody = body

        let (data, response) = try await session.data(for: req)

        if let httpResponse = response as? HTTPURLResponse,
           !(200...299).contains(httpResponse.statusCode) {
            let errorBody = String(data: data, encoding: .utf8) ?? "Unknown error"
            throw OpenWebUIError.httpError(statusCode: httpResponse.statusCode, body: errorBody)
        }

        return (data, response)
    }
}

enum OpenWebUIError: LocalizedError {
    case httpError(statusCode: Int, body: String)

    var errorDescription: String? {
        switch self {
        case .httpError(let code, let body):
            return "HTTP \(code): \(body)"
        }
    }
}
