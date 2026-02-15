# Open WebUI HealthKit - iOS Wrapper

A native iOS application that wraps [Open WebUI](https://github.com/open-webui/open-webui) in a `WKWebView` and bridges Apple HealthKit data into your AI chat sessions -- like Claude's or ChatGPT's health integration, but with **your own local LLMs** for full privacy.

## What It Does

- **Connected Apps toggle** (like Claude's) -- one switch to connect Apple Health
- Reads HealthKit data on-device, syncs it to your self-hosted Open WebUI server
- Provides a **HealthKit Tool** that the LLM calls on-demand when you ask health questions
- Your health data never leaves your private server -- no cloud AI sees it
- 24 health metrics: activity, vitals, sleep, nutrition, body measurements

## Architecture

```
┌─────────────────────────────────────────────┐
│              iOS App (SwiftUI)              │
│                                             │
│  ┌────────────┐  ┌───────────────────────┐  │
│  │ HealthKit  │  │  WKWebView (Open WebUI)│  │
│  │  Manager   │  │                       │  │
│  │  24 metrics│  │  JS Bridge:           │  │
│  └─────┬──────┘  │  window.healthKit.*   │  │
│        │         └──────────┬────────────┘  │
│  ┌─────▼──────┐             │               │
│  │ HealthSync │─────────────┘               │
│  │  Service   │ Syncs health data           │
│  └─────┬──────┘ to server on toggle/load    │
│        │                                    │
└────────┼────────────────────────────────────┘
         │ POST /api/v1/health/sync
         ▼
┌─────────────────────────────────────────────┐
│           Open WebUI Server                 │
│                                             │
│  ┌─────────────────┐  ┌──────────────────┐  │
│  │ /api/v1/health  │  │  HealthKit Tool  │  │
│  │ (stores per-    │◄─│  (LLM calls      │  │
│  │  user data)     │  │   on-demand)     │  │
│  └─────────────────┘  └──────────────────┘  │
│                                             │
│  ┌──────────────────────────────────────┐   │
│  │  Local LLM (Ollama / any model)     │   │
│  │  "How was my sleep this week?"      │   │
│  │  → calls get_health_summary()       │   │
│  │  → responds with personalized data  │   │
│  └──────────────────────────────────────┘   │
└─────────────────────────────────────────────┘
```

## How It Works (Claude/ChatGPT pattern)

This follows the same pattern as Claude's and ChatGPT's health integrations:

1. **You toggle "Apple Health" on** in the iOS app's Settings > Connected Apps
2. The app requests HealthKit authorization and **syncs your data** to your server
3. On the server, a **HealthKit Tool** is available that the LLM can call
4. When you ask *"How was my sleep this week?"* the LLM **calls the tool** to fetch your data
5. The LLM responds with personalized insights based on your actual metrics

The key difference: your data stays on **your server** with **your local LLMs**. No health data goes to OpenAI, Anthropic, or any third party.

## Requirements

- iOS 17.0+
- Xcode 15.0+
- A running Open WebUI instance (self-hosted)
- An Open WebUI API token (Settings > Account > API Keys)
- Apple Developer account (for HealthKit entitlement)

## Setup

### 1. Server Side -- Install the HealthKit Tool

The backend components are already included in this fork:

- **Backend endpoint**: `backend/open_webui/routers/health.py` -- stores synced health data per-user
- **HealthKit Tool**: `backend/open_webui/tools/healthkit_tool.py` -- the LLM-callable tool
- **Database migration**: `backend/open_webui/migrations/versions/e1f2a3b4c5d6_add_health_data_table.py`

To install the tool in Open WebUI:
1. Go to **Workspace > Tools > Create Tool**
2. Copy the contents of `backend/open_webui/tools/healthkit_tool.py`
3. Save it -- the tool will auto-register with three functions:
   - `get_health_summary` -- full health overview
   - `get_health_metric` -- specific metric lookup
   - `list_available_health_metrics` -- see what's available

### 2. iOS App -- Build & Run

```bash
open ios/OpenWebUI-HealthKit/OpenWebUI-HealthKit.xcodeproj
```

1. Select the project > **Signing & Capabilities** > set your development team
2. Ensure the **HealthKit** capability is present
3. Build to a **physical device** (HealthKit unavailable in Simulator)
4. Follow the onboarding to connect to your Open WebUI server

### 3. Connect Apple Health

In the app's **Settings > Connected Apps**:

1. Toggle **Apple Health** on
2. Approve the HealthKit authorization prompt
3. The app syncs your data to your server
4. Ask your LLM a health question -- it will call the HealthKit tool automatically

## Supported Health Data Types

| Category | Metrics |
|----------|---------|
| **Activity** | Steps, Active Calories, Exercise Minutes, Stand Hours, Distance, Flights Climbed |
| **Body** | Weight, Height, BMI, Body Fat % |
| **Vitals** | Heart Rate, Resting HR, HRV, Blood Oxygen, Respiratory Rate, Blood Pressure |
| **Sleep** | Sleep Analysis (duration, per-night averages) |
| **Nutrition** | Calories, Protein, Carbs, Fat, Water, Caffeine |

Each data type can be individually enabled/disabled in Settings > Health Settings > Data Types.

## The HealthKit Tool (Server Side)

The tool at `backend/open_webui/tools/healthkit_tool.py` exposes three functions to the LLM:

| Function | When the LLM calls it |
|----------|----------------------|
| `get_health_summary()` | User asks about overall health, fitness, or wellness |
| `get_health_metric(metric_name)` | User asks about a specific metric ("my heart rate", "how many steps") |
| `list_available_health_metrics()` | LLM needs to know what data is available |

The tool supports fuzzy matching -- asking about "steps", "step count", or "walking" all work.

### Example Conversation

```
You: How was my sleep this week?

[LLM calls get_health_summary()]

AI: Based on your HealthKit data from the past 7 days, here's your sleep summary:

- Average: 7.2 hours per night
- Best night: 8.4 hours
- Shortest night: 6.1 hours

Your sleep has been fairly consistent. The 6.1-hour night on Tuesday
was below the recommended 7-9 hours. Overall, you're averaging within
a healthy range.

Note: I'm not a medical professional. Please consult your doctor
for medical advice.
```

## JavaScript Bridge API

The `window.healthKit` JavaScript bridge is still available for advanced use cases (custom Open WebUI functions, client-side scripts):

```javascript
if (window.healthKit?.isAvailable()) {
    const summary = await window.healthKit.getSummary(7);
    const context = await window.healthKit.getContextString(7);
    const steps = await window.healthKit.getDailyData(
        'HKQuantityTypeIdentifierStepCount', 30
    );
}
```

## Privacy & Security

- Health data is read **on-device** via Apple's HealthKit framework
- Data syncs only to **your self-hosted Open WebUI server** over HTTPS
- **No health data goes to third-party AI providers** -- use local LLMs (Ollama, etc.)
- Apple's HealthKit authorization gives you per-metric control
- Disconnecting the toggle **deletes your health data from the server**
- The app requests **read-only** access

## Project Structure

```
ios/OpenWebUI-HealthKit/
├── OpenWebUI-HealthKit.xcodeproj/
├── OpenWebUI-HealthKit/
│   ├── OpenWebUIHealthKitApp.swift       # App entry point
│   ├── Info.plist                         # HealthKit usage descriptions
│   ├── OpenWebUI-HealthKit.entitlements   # HealthKit entitlement
│   ├── Models/
│   │   ├── AppState.swift                 # Server config + healthConnected toggle
│   │   └── HealthData.swift               # 24 health data types & models
│   ├── HealthKit/
│   │   └── HealthKitManager.swift         # HealthKit queries & authorization
│   ├── WebView/
│   │   └── WebViewCoordinator.swift       # WKWebView + JS bridge + auto-sync
│   ├── Views/
│   │   ├── ContentView.swift              # Root view router
│   │   ├── OnboardingView.swift           # Setup wizard
│   │   ├── MainTabView.swift              # Tab bar (Chat/Health/Settings)
│   │   ├── HealthDashboardView.swift      # Native health data viewer
│   │   └── SettingsView.swift             # Connected Apps toggle + config
│   ├── Services/
│   │   ├── OpenWebUIClient.swift          # REST API client
│   │   └── HealthSyncService.swift        # Syncs HealthKit data to server
│   └── Extensions/

backend/open_webui/
├── models/health.py                       # Health data DB model & storage
├── routers/health.py                      # /api/v1/health endpoints
├── tools/healthkit_tool.py                # LLM-callable HealthKit tool
└── migrations/versions/e1f2a3b4c5d6_*     # Database migration
```

## Development Notes

- **Simulator**: HealthKit is unavailable in the iOS Simulator. Use a physical device.
- **Debug Web Inspector**: In debug builds on iOS 16.4+, the WKWebView has `isInspectable = true`. Connect Safari > Develop > [Device] to inspect.
- **Sync frequency**: Health data syncs when you toggle health on, open the chat tab, or tap "Sync Now" in settings.
- **Background Delivery**: The entitlements file includes `com.apple.developer.healthkit.background-delivery` for future periodic sync support.
