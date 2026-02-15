# Open WebUI HealthKit - iOS Wrapper

A native iOS application that wraps [Open WebUI](https://github.com/open-webui/open-webui) in a `WKWebView` and bridges Apple HealthKit data into your AI chat sessions.

## What It Does

- Loads your self-hosted Open WebUI instance inside a native iOS app
- Reads HealthKit data (steps, heart rate, sleep, nutrition, etc.) on-device
- Injects health data as context so the AI can provide personalized insights
- Exposes a `window.healthKit` JavaScript API for the web UI to query health data programmatically
- Provides a native Health Dashboard view to inspect your data before sharing

## Architecture

```
┌──────────────────────────────────────┐
│           iOS App (SwiftUI)          │
│                                      │
│  ┌────────────┐  ┌────────────────┐  │
│  │ HealthKit  │  │   WKWebView    │  │
│  │  Manager   │──│  (Open WebUI)  │  │
│  │            │  │                │  │
│  │ - Steps    │  │  JS Bridge:    │  │
│  │ - Heart    │  │  window.       │  │
│  │ - Sleep    │  │  healthKit.    │  │
│  │ - Weight   │  │  getSummary()  │  │
│  │ - etc.     │  │                │  │
│  └────────────┘  └───────┬────────┘  │
│                          │           │
└──────────────────────────┼───────────┘
                           │ HTTPS
                    ┌──────▼──────┐
                    │  Open WebUI │
                    │   Server    │
                    └─────────────┘
```

## Requirements

- iOS 17.0+
- Xcode 15.0+
- A running Open WebUI instance (self-hosted or cloud)
- An Open WebUI API token (Settings > Account > API Keys)
- Apple Developer account (for HealthKit entitlement)

## Setup

### 1. Open the Xcode Project

```bash
open ios/OpenWebUI-HealthKit/OpenWebUI-HealthKit.xcodeproj
```

### 2. Configure Signing

1. Select the project in the navigator
2. Go to **Signing & Capabilities**
3. Select your development team
4. Ensure the **HealthKit** capability is present (it should be, from the entitlements file)

### 3. Build & Run

1. Select a physical device (HealthKit is unavailable in the Simulator)
2. Build and run (Cmd+R)
3. Follow the onboarding flow to connect to your Open WebUI server

## Onboarding Flow

1. **Welcome** - Introduction to the app
2. **Server Connection** - Enter your Open WebUI URL and API token
3. **HealthKit Authorization** - Grant read access to health data types

## Supported Health Data Types

| Category | Metrics |
|----------|---------|
| **Activity** | Steps, Active Calories, Exercise Minutes, Stand Hours, Distance, Flights Climbed |
| **Body** | Weight, Height, BMI, Body Fat % |
| **Vitals** | Heart Rate, Resting HR, HRV, Blood Oxygen, Respiratory Rate, Blood Pressure |
| **Sleep** | Sleep Analysis (duration, per-night breakdown) |
| **Nutrition** | Calories, Protein, Carbs, Fat, Water, Caffeine |

Each data type can be individually enabled/disabled in Settings.

## JavaScript Bridge API

When Open WebUI loads inside the app, a `window.healthKit` object is injected. This allows custom Open WebUI functions or scripts to access health data:

```javascript
// Check if running inside the iOS wrapper
if (window.healthKit && window.healthKit.isAvailable()) {

    // Get structured JSON summary (last 7 days)
    const summary = await window.healthKit.getSummary(7);
    console.log(summary.metrics);

    // Get a text summary suitable for LLM context
    const context = await window.healthKit.getContextString(7);

    // Get daily data points for a specific metric (last 30 days)
    const steps = await window.healthKit.getDailyData(
        'HKQuantityTypeIdentifierStepCount', 30
    );
}
```

### Available Methods

| Method | Returns | Description |
|--------|---------|-------------|
| `isAvailable()` | `boolean` | Whether the native bridge is present |
| `getSummary(days)` | `Promise<HealthDataSummary>` | Structured health data as JSON |
| `getContextString(days)` | `Promise<string>` | Plain-text summary for LLM prompts |
| `getDailyData(metricId, days)` | `Promise<DataPoint[]>` | Time-series data for one metric |

## How Health Context Injection Works

When **Auto-inject health context** is enabled (default), the app:

1. Fetches your health summary on page load
2. Stores it in `localStorage` under the key `healthkit_context`
3. This makes it available for Open WebUI custom functions or model system prompts

### Using with Open WebUI Functions

You can create an Open WebUI function that reads the health context. Example system prompt approach:

```
You are a health-aware assistant. The user's recent HealthKit data is available.
When they ask about their health, fitness, or wellness, reference this data.
Always note that you are not a medical professional.
```

The health context text looks like:

```
=== HealthKit Data Summary ===
Period: Last 7 days (as of Feb 15, 2026)

[Activity]
  Steps: 52,431 steps total
  Active Calories: 2,847 kcal total
  Exercise Minutes: 210 min total

[Vitals]
  Heart Rate: avg 72 bpm, min 55 bpm, max 142 bpm
  Resting Heart Rate: avg 58 bpm, min 56 bpm, max 61 bpm

[Sleep]
  Sleep: avg 7.2 hrs, min 6.1 hrs, max 8.4 hrs
```

## Privacy & Security

- Health data is read **on-device only** via Apple's HealthKit framework
- Data is sent only to **your configured Open WebUI server** over HTTPS
- No health data is sent to third parties
- Apple's HealthKit authorization UI lets users control exactly which data types are shared
- The app requests **read-only** access by default
- API tokens are stored in the app's sandboxed `UserDefaults`

## Project Structure

```
ios/OpenWebUI-HealthKit/
├── OpenWebUI-HealthKit.xcodeproj/
├── OpenWebUI-HealthKit/
│   ├── OpenWebUIHealthKitApp.swift     # App entry point
│   ├── Info.plist                       # HealthKit usage descriptions
│   ├── OpenWebUI-HealthKit.entitlements # HealthKit entitlement
│   ├── Models/
│   │   ├── AppState.swift               # Server config & app state
│   │   └── HealthData.swift             # Health data types & models
│   ├── HealthKit/
│   │   └── HealthKitManager.swift       # HealthKit queries & authorization
│   ├── WebView/
│   │   └── WebViewCoordinator.swift     # WKWebView + JS bridge
│   ├── Views/
│   │   ├── ContentView.swift            # Root view router
│   │   ├── OnboardingView.swift         # Setup wizard
│   │   ├── MainTabView.swift            # Tab bar (Chat/Health/Settings)
│   │   ├── HealthDashboardView.swift    # Native health data viewer
│   │   └── SettingsView.swift           # App configuration
│   ├── Services/
│   │   └── OpenWebUIClient.swift        # REST API client
│   └── Extensions/
└── README.md
```

## Development Notes

- **Simulator**: HealthKit is not available in the iOS Simulator. Use a physical device for testing.
- **Debug Web Inspector**: In debug builds on iOS 16.4+, the WKWebView has `isInspectable = true`. Connect Safari > Develop > [Device] to inspect.
- **Background Delivery**: The entitlements file includes `com.apple.developer.healthkit.background-delivery` for future use (e.g., periodic health summary updates).
