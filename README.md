# WIFI_MAC

Local macOS Wi-Fi analyzer for nearby network inspection, channel ranking, ASUS Merlin heuristics, and exportable reports. The package ships a scriptable CLI and a lightweight SwiftUI GUI while staying explicit about private API risk, missing-field behavior, and macOS platform limits.

## What Is In The Repo

```text
.
├── Examples/Reports/         Example JSON and text outputs used for verification
├── Sources/
│   ├── WiFiDomain/           Shared contracts, provenance, warnings, and export models
│   ├── WiFiCapture/          Capability detection plus airport/CoreWLAN acquisition
│   ├── WiFiAnalysis/         Metrics, channel ranking, Merlin heuristics, China policy
│   ├── WiFiReports/          Text and JSON report rendering
│   ├── WiFiCLI/              Executable CLI entry point
│   ├── WiFiGUI/              Reusable SwiftUI root view and GUI state helpers
│   └── WiFiGUIApp/           Minimal standalone macOS SwiftUI app host
├── Tests/                    Unit, fixture, CLI, report, and GUI state coverage
└── Package.swift             SwiftPM manifest
```

## Requirements

- macOS 13 or newer
- Xcode 16 or a Swift 6 toolchain
- A Mac with Wi-Fi hardware if you want live scans

## Build

Build everything:

```bash
swift build
```

Build only the CLI:

```bash
swift build --product WiFiCLI
```

Build only the GUI host:

```bash
swift build --product WiFiGUIApp
```

## Run The CLI

Show detected capability state:

```bash
swift run WiFiCLI capabilities
```

Run a human-readable scan report:

```bash
swift run WiFiCLI scan
```

Run a machine-readable scan:

```bash
swift run WiFiCLI scan --json
```

Force explicit interface selection through CoreWLAN:

```bash
swift run WiFiCLI diagnostics --interface en0
```

Export a report to disk:

```bash
swift run WiFiCLI export --format json --output ./wifi-report.json
```

Important CLI notes:

- `scan`, `analyze`, and `channel-analysis` share the same report path today.
- `--interface` only works through CoreWLAN. The private `airport` backend cannot target an interface.
- `--same-lan` is best treated as an extension hook. Stock builds do not ship an active same-LAN probe implementation.
- `diagnostics` is the best command for support and trust review because it surfaces both capability state and scope limits.

## Run The GUI

Launch the standalone SwiftUI app host from SwiftPM:

```bash
swift run WiFiGUIApp
```

What the GUI host does:

- Reuses the existing `WiFiGUIRootView` package view instead of introducing a second UI stack.
- Detects capabilities on launch so the empty state can explain backend and permission limits before the first scan.
- Runs a live scan when you press `Run First Scan` or `Run Scan`.
- Keeps prior snapshots in memory for the built-in history/comparison section during the current app session.

If you prefer Xcode:

```bash
open Package.swift
```

Then select the `WiFiGUIApp` scheme and run it as a macOS app.

## airport Integration Notes

The capture layer intentionally treats `airport` as opportunistic, not guaranteed:

- Expected path: `/System/Library/PrivateFrameworks/Apple80211.framework/Versions/Current/Resources/airport`
- Role: preferred best-effort backend when the binary is present and executable
- Constraint: cannot honor explicit interface selection
- Risk: private Apple tooling can disappear, change output shape, or fail on future macOS releases

Backend selection behavior:

1. If `airport` is runnable, the app tries it first.
2. If `airport` fails and CoreWLAN is available, the scan falls back to CoreWLAN and adds an explicit degraded-mode warning.
3. If `airport` is absent, CoreWLAN becomes the public fallback.
4. If neither backend is available, scanning fails closed instead of fabricating a partial result.

## Permissions And Degraded Mode

macOS may redact or omit Wi-Fi metadata even when scanning succeeds.

Expected behaviors:

- Missing SSID, BSSID, noise, SNR, country code, or channel width remain `nil` or empty.
- Reports and GUI states surface warnings instead of filling gaps with guesses.
- The GUI first-launch state explicitly tells the user why the dashboard is empty.
- The CLI `diagnostics` command explains capability state, scan status, and scope limits in one place.

Typical causes of reduced fidelity:

- macOS location or Wi-Fi related permission prompts have not been granted yet
- The private `airport` command is present but blocked or returns incomplete fields
- CoreWLAN is available but exposes fewer fields than `airport`
- The Mac hardware or current OS release does not expose the same fields as dedicated RF tools

Examples of degraded-mode disclosures already implemented:

- `airport integration is unavailable for this scan.`
- `airport integration is unavailable on this host.`
- `Some airport fields were missing or redacted.`
- `Optional same-LAN fingerprint probing did not complete.`

## Example Outputs

Representative exports live in `Examples/Reports/`:

- `merlin-china-mismatch-report.txt`
- `merlin-china-mismatch-report.json`
- `merlin-china-mismatch-snapshot.json`

Excerpt from the text report:

```text
Top Findings:
- Prefer 5GHz channel 161 (80MHz) [score: 80.4, confidence: 37%]
- 7 warning(s) require review before making a final channel change.
- Nearby router country codes hint at a China deployment, but no explicit physical region was selected.
```

The JSON export preserves:

- provenance and observed backend list
- warnings and affected channels
- Merlin evidence and same-LAN evidence
- region notes and scope-limit disclosures
- full snapshot content for regression or automation use

## Optimization Suggestions

These are operational suggestions, not hard requirements:

- Run repeated scans before changing channels so the stability score has more than one observation window.
- Use `diagnostics` before support handoff so backend selection and limitations are captured with the report.
- Prefer JSON exports for automation, fixtures, and regression comparisons; prefer text exports for operator review.
- Use `--interface` only when you need deterministic interface targeting and accept the CoreWLAN-only path.
- Treat Merlin hints as confidence-graded evidence. Only same-LAN proof should be treated as confirmation.

## Out Of Scope

This project is intentionally narrower than a dedicated spectrum analyzer or enterprise RF suite.

Current non-goals and trust boundaries:

- No legality determination for China or any other regulatory domain
- No dedicated spectrum, waterfall, or packet-capture tooling
- No active throughput, roaming, retry-rate, or airtime testing
- No stock same-LAN fingerprint probe in the default build
- No ranked 6 GHz planning despite surfacing some 6 GHz observations when macOS exposes them
- No claim that macOS built-in scan APIs match WiFi Explorer, NetSpot, or hardware-backed analyzers field-for-field

## Future-Proofing Notes

Wi-Fi 7 and newer Merlin BE-class routers will require model and capture expansion beyond the current build.

Areas intentionally left ready for extension:

- Add channel-width support beyond `80MHz`, especially `160MHz` and `320MHz`.
- Extend domain models for Multi-Link Operation (MLO) so one logical network can expose multiple coordinated radios.
- Preserve per-link evidence instead of assuming one BSSID maps to one planning decision.
- Expand Merlin heuristics with BE-series naming, firmware tokens, and new ASUS topology conventions.
- Revisit 6 GHz planning once capture paths reliably expose PSC, wider-channel, and regulatory-context data.
- Keep `airport` parsing isolated so backend churn does not leak into analysis or UI layers.

## Verification

Run the full test suite:

```bash
swift test
```

Recommended release checks:

```bash
swift build
swift build --product WiFiGUIApp
swift run WiFiCLI diagnostics
```
