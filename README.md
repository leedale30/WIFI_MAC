<p align="center">
  <img src="Assets/hero-banner.jpg" alt="WIFI_MAC hero banner" width="100%">
</p>

<h1 align="center">WIFI_MAC</h1>

<p align="center">
  A native macOS Wi-Fi analyzer for nearby network inspection, channel ranking, ASUS Merlin heuristics, and exportable reports — shipped as a scriptable CLI and a lightweight SwiftUI app.
</p>

<p align="center">
  <img alt="Swift" src="https://img.shields.io/badge/Swift-6.0-F05138?logo=swift&logoColor=white">
  <img alt="Platform" src="https://img.shields.io/badge/platform-macOS%2013%2B-000000?logo=apple&logoColor=white">
  <img alt="SwiftPM" src="https://img.shields.io/badge/SwiftPM-package-FA7343?logo=swift&logoColor=white">
  <img alt="License" src="https://img.shields.io/badge/license-MIT-blue">
  <img alt="Tests" src="https://img.shields.io/badge/tests-53%20passing-2EA44F">
  <img alt="Backends" src="https://img.shields.io/badge/backends-airport%20%7C%20CoreWLAN-555555">
</p>

---

## Why

Dedicated RF hardware and enterprise spectrum tools are overkill when you just want to pick a cleaner 5 GHz channel or sanity-check an ASUS Merlin deployment. WIFI_MAC stays honest about what macOS actually exposes: it ranks channels, surfaces Merlin hints, and tells you — in plain language — when macOS redacted the data instead of inventing it.

## Highlights

| Area | What you get |
|---|---|
| **Dual backends** | Prefers Apple's private `airport`, falls back to `CoreWLAN`, fails closed if neither works |
| **Channel ranking** | Scored recommendations with confidence grades and stability scoring |
| **Merlin heuristics** | Detects ASUS Merlin routers, country-mode mismatches, and AiMesh / guest / IoT topology hints |
| **Degraded-mode honesty** | Missing SSID/BSSID/noise/SNR stay `nil`; warnings explain why instead of guessing |
| **Export** | Deterministic JSON and text reports with full provenance, warnings, and snapshot data |
| **Two fronts** | Scriptable `WiFiCLI` for terminals and automation; `WiFiGUIApp` SwiftUI host for live use |

## Architecture

```mermaid
graph TD
    Domain["WiFiDomain<br/>contracts · provenance · warnings"]

    Capture["WiFiCapture<br/>airport · CoreWLAN · capabilities"]
    Analysis["WiFiAnalysis<br/>ranking · Merlin · China policy"]
    Reports["WiFiReports<br/>JSON · text renderer"]

    CLI["WiFiCLI<br/>executable"]
    GUI["WiFiGUI<br/>SwiftUI root view"]
    GUIApp["WiFiGUIApp<br/>macOS app host"]

    Domain --> Capture
    Domain --> Analysis
    Domain --> Reports
    Analysis --> Reports

    Capture --> CLI
    Reports --> CLI
    Analysis --> CLI

    Reports --> GUI
    Analysis --> GUI
    Capture --> GUIApp
    GUI --> GUIApp
```

Each layer depends only on `WiFiDomain` (and `WiFiAnalysis` for reporting), so capture churn never leaks into analysis or UI. The boundary is enforced by `ArchitectureBoundariesTests`.

## Requirements

- macOS 13 or newer
- Xcode 16 or a Swift 6 toolchain
- A Mac with Wi-Fi hardware for live scans

## Quick start

```bash
git clone https://github.com/leedale30/WIFI_MAC.git
cd WIFI_MAC
swift build
swift run WiFiCLI scan
```

Or launch the GUI:

```bash
swift run WiFiGUIApp
```

> If `swift build` fails with `sandbox-exec: Operation not permitted` on your machine, run with `--disable-sandbox`.

## CLI reference

| Command | Purpose |
|---|---|
| `swift run WiFiCLI capabilities` | Show detected backend capability state |
| `swift run WiFiCLI scan` | Human-readable scan report |
| `swift run WiFiCLI scan --json` | Machine-readable scan |
| `swift run WiFiCLI diagnostics` | Capability state + scope limits in one place (best for support handoff) |
| `swift run WiFiCLI diagnostics --interface en0` | Force CoreWLAN interface targeting |
| `swift run WiFiCLI export --format json --output ./wifi-report.json` | Export a report to disk |

Notes:
- `scan`, `analyze`, and `channel-analysis` share the same report path today.
- `--interface` only works through CoreWLAN; the private `airport` backend cannot target an interface.
- `--same-lan` is an extension hook — stock builds ship no active same-LAN probe.

## Backend selection

```mermaid
flowchart TD
    Start([Scan requested]) --> A{airport runnable?}
    A -- yes --> B[Try airport]
    B -- ok --> D[Emit report]
    B -- fail --> C{CoreWLAN available?}
    A -- no --> C
    C -- yes --> E[Use CoreWLAN<br/>+ degraded-mode warning]
    C -- no --> F[Fail closed<br/>no fabricated result]
    E --> D
```

## Permissions & degraded mode

macOS may redact or omit Wi-Fi metadata even when a scan succeeds. WIFI_MAC never fills gaps with guesses.

- Missing SSID, BSSID, noise, SNR, country code, or channel width remain `nil` / empty.
- Reports and GUI states surface warnings instead of inventing measurements.
- The GUI first-launch state explains why the dashboard is empty before the first scan.

Typical causes of reduced fidelity: ungranted location/Wi-Fi permissions, a present-but-blocked `airport`, CoreWLAN exposing fewer fields than `airport`, or hardware/OS limits.

## Project structure

```text
.
├── Examples/Reports/      Example JSON and text outputs for verification
├── Sources/
│   ├── WiFiDomain/         Shared contracts, provenance, warnings, export models
│   ├── WiFiCapture/        Capability detection + airport/CoreWLAN acquisition
│   ├── WiFiAnalysis/       Metrics, channel ranking, Merlin heuristics, China policy
│   ├── WiFiReports/        Text and JSON report rendering
│   ├── WiFiCLI/            Executable CLI entry point
│   ├── WiFiGUI/            Reusable SwiftUI root view and GUI state helpers
│   └── WiFiGUIApp/         Minimal standalone macOS SwiftUI app host
├── Tests/                  Unit, fixture, CLI, report, and GUI state coverage
└── Package.swift           SwiftPM manifest
```

## Verification

```bash
swift test            # 53 tests across 8 suites
swift build
swift build --product WiFiGUIApp
swift run WiFiCLI diagnostics
```

## Roadmap & non-goals

Intentionally narrower than a dedicated spectrum analyzer or enterprise RF suite.

**Not in scope:**
- Legality determination for China or any other regulatory domain
- Dedicated spectrum, waterfall, or packet-capture tooling
- Active throughput, roaming, retry-rate, or airtime testing
- Stock same-LAN fingerprint probe in the default build
- Ranked 6 GHz planning (6 GHz observations are surfaced when macOS exposes them)
- Claiming parity with WiFi Explorer, NetSpot, or hardware-backed analyzers field-for-field

**Ready for extension:**
- Channel widths beyond 80 MHz (160 MHz, 320 MHz)
- Multi-Link Operation (MLO) domain models for Wi-Fi 7
- BE-series Merlin naming, firmware tokens, and new ASUS topology conventions
- PSC / wider-channel / regulatory-context 6 GHz planning once capture paths expose them reliably

## License

[MIT](LICENSE) — © 2026 leedale30
