import Foundation
import Testing
@testable import WiFiDomain
@testable import WiFiReports

struct WiFiReportRendererTests {
    @Test
    func jsonReportIncludesProvenanceWarningsRegionNotesAndMerlinEvidence() throws {
        let renderer = WiFiReportRenderer()
        let report = renderer.report(for: Self.fixtureSnapshot)
        let json = try renderer.renderJSON(report: report)
        let object = try #require(
            try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any]
        )

        #expect(object["schemaVersion"] as? String == "1.0")
        #expect(object["provenance"] != nil)
        #expect(object["warnings"] != nil)
        #expect(object["regionNotes"] != nil)
        #expect(object["scopeLimitations"] != nil)
        #expect(object["merlinEvidence"] != nil)
        #expect(json.contains(#""recommendedBackend" : "airport""#))
        #expect(json.contains(#""source" : "same-lan-httpTitle:asuswrt-merlin""#))
        #expect(json.contains(#""Country-mode mismatch signals: AU.""#))
    }

    @Test
    func textReportIncludesSharedSectionsForExportVerification() {
        let renderer = WiFiReportRenderer()
        let report = renderer.report(for: Self.fixtureSnapshot)
        let text = renderer.renderText(report: report)

        #expect(text.contains("Warnings:"))
        #expect(text.contains("Region Notes:"))
        #expect(text.contains("Scope Limits:"))
        #expect(text.contains("Merlin Evidence & Hints:"))
        #expect(text.contains("Provenance:"))
        #expect(text.contains("Country-mode mismatch signals: AU."))
        #expect(text.contains("Confirmed Merlin: Same-LAN fingerprint exposes Merlin-specific branding via httpTitle."))
        #expect(text.contains("airport | observations: 3 | Parsed from private airport scan output."))
    }

    @Test
    func exampleOutputsStayInSyncWithSharedSnapshotRenderer() throws {
        let renderer = WiFiReportRenderer()
        let snapshotURL = Self.examplesDirectory.appendingPathComponent("merlin-china-mismatch-snapshot.json")
        let reportJSONURL = Self.examplesDirectory.appendingPathComponent("merlin-china-mismatch-report.json")
        let reportTextURL = Self.examplesDirectory.appendingPathComponent("merlin-china-mismatch-report.txt")

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let snapshotData = try Data(contentsOf: snapshotURL)
        let decodedSnapshot = try decoder.decode(ScanSnapshot.self, from: snapshotData)
        #expect(decodedSnapshot == Self.fixtureSnapshot)

        let renderedReport = renderer.report(for: decodedSnapshot)
        let renderedJSON = try renderer.renderJSON(report: renderedReport)
        let renderedText = renderer.renderText(report: renderedReport)

        let expectedJSON = try String(contentsOf: reportJSONURL, encoding: .utf8)
        let expectedText = try String(contentsOf: reportTextURL, encoding: .utf8)

        #expect(renderedJSON == expectedJSON)
        #expect(renderedText == expectedText)
    }

    @Test
    func permissionDeniedReportPreservesWarningsAndNullMeasurements() throws {
        let renderer = WiFiReportRenderer()
        let report = renderer.report(for: Self.permissionDeniedSnapshot)
        let json = try renderer.renderJSON(report: report)
        let text = renderer.renderText(report: report)

        #expect(report.summary.strongestRSSI == nil)
        #expect(report.summary.topRecommendation == nil)
        #expect(report.warnings.contains { $0.id == "acquisition-permission-denied" })
        #expect(report.warnings.contains { $0.id == "acquisition-fully-redacted" })
        #expect(json.contains(#""strongestRSSI" : null"#))
        #expect(json.contains(#""topRecommendation" : null"#))
        #expect(json.contains(#""acquisition-permission-denied""#))
        #expect(text.contains("Strongest RSSI: n/a"))
        #expect(text.contains("No ranked channel recommendation is available from this snapshot."))
        #expect(text.contains("macOS fully redacted Wi-Fi metadata for this scan."))
    }
}

private extension WiFiReportRendererTests {
    static var examplesDirectory: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Examples/Reports", isDirectory: true)
    }

    static let fixtureSnapshot = ScanSnapshot(
        capturedAt: Date(timeIntervalSince1970: 1_736_899_200),
        interfaceName: "en0",
        capabilities: CapabilityReport(
            airport: CapabilityDetail(
                name: "airport",
                state: .available,
                isPreferred: true,
                path: "/System/Library/PrivateFrameworks/Apple80211.framework/Versions/Current/Resources/airport",
                detail: "present"
            ),
            coreWLAN: CapabilityDetail(
                name: "CoreWLAN",
                state: .available,
                detail: "available"
            ),
            diagnostics: [
                CapabilityDetail(
                    name: "system_profiler",
                    state: .available,
                    path: "/usr/sbin/system_profiler",
                    detail: "present"
                )
            ],
            recommendedBackend: .airport
        ),
        observations: [
            NetworkObservation(
                id: "asus-main-5g",
                ssid: "AsusMain_5G",
                bssid: "04:d9:f5:00:00:01",
                rssi: -44,
                noise: -92,
                snr: nil,
                band: .band5GHz,
                primaryChannel: 149,
                channelWidth: .mhz80,
                countryCode: "CN",
                security: "WPA2/WPA3 Personal",
                isHTEnabled: true,
                source: SourceProvenance(
                    backend: .airport,
                    detail: "Parsed from private airport scan output."
                ),
                missingFields: [
                    MissingField(
                        field: .snr,
                        reason: .notReported,
                        detail: "SNR can be derived from RSSI and noise during analysis."
                    )
                ]
            ),
            NetworkObservation(
                id: "asus-guest-5g",
                ssid: "AsusMain_Guest",
                bssid: "04:d9:f5:00:00:02",
                rssi: -52,
                noise: -91,
                snr: nil,
                band: .band5GHz,
                primaryChannel: 153,
                channelWidth: .mhz80,
                countryCode: "AU",
                security: "WPA2 Personal",
                isHTEnabled: true,
                source: SourceProvenance(
                    backend: .airport,
                    detail: "Parsed from private airport scan output."
                ),
                missingFields: [
                    MissingField(
                        field: .snr,
                        reason: .notReported,
                        detail: "SNR can be derived from RSSI and noise during analysis."
                    )
                ]
            ),
            NetworkObservation(
                id: "asus-iot-24g",
                ssid: "AsusMain_IoT_2G",
                bssid: "04:d9:f5:00:00:03",
                rssi: -58,
                noise: -90,
                snr: nil,
                band: .band2GHz,
                primaryChannel: 6,
                channelWidth: .mhz40,
                countryCode: "CN",
                security: "WPA2 Personal",
                isHTEnabled: true,
                source: SourceProvenance(
                    backend: .airport,
                    detail: "Parsed from private airport scan output."
                ),
                missingFields: [
                    MissingField(
                        field: .snr,
                        reason: .notReported,
                        detail: "SNR can be derived from RSSI and noise during analysis."
                    )
                ]
            )
        ],
        warnings: [
            AnalyzerWarning(
                id: "airport-missing-fields",
                severity: .warning,
                category: .permissions,
                summary: "Some airport fields were missing or redacted.",
                detail: "The airport backend returned incomplete fields for one or more observations, so the snapshot preserves nil values instead of fabricating data."
            )
        ],
        sameLANFingerprints: [
            SameLANFingerprintEvidence(
                kind: .httpTitle,
                value: "ASUSWRT-Merlin",
                source: "http://router.asus.com",
                detail: "Router admin page title contained ASUSWRT-Merlin branding."
            )
        ],
        supportedExports: [
            ExportContract(format: "json", includesProvenance: true, includesWarnings: true),
            ExportContract(format: "text", includesProvenance: true, includesWarnings: true)
        ]
    )

    static let permissionDeniedSnapshot = ScanSnapshot(
        capturedAt: Date(timeIntervalSince1970: 1_736_899_260),
        interfaceName: "en0",
        capabilities: fixtureSnapshot.capabilities,
        observations: [
            NetworkObservation(
                id: "permission-redacted-0",
                ssid: nil,
                bssid: nil,
                rssi: nil,
                noise: nil,
                snr: nil,
                band: nil,
                primaryChannel: nil,
                channelWidth: nil,
                countryCode: nil,
                security: nil,
                isHTEnabled: nil,
                source: SourceProvenance(
                    backend: .airport,
                    detail: "permission denied fixture"
                ),
                missingFields: [
                    MissingField(field: .ssid, reason: .permissionDenied, detail: "macOS denied access to SSID metadata."),
                    MissingField(field: .bssid, reason: .permissionDenied, detail: "macOS denied access to BSSID metadata."),
                    MissingField(field: .band, reason: .permissionDenied, detail: "macOS denied access to channel-band metadata."),
                    MissingField(field: .primaryChannel, reason: .permissionDenied, detail: "macOS denied access to primary-channel metadata."),
                    MissingField(field: .channelWidth, reason: .permissionDenied, detail: "macOS denied access to channel-width metadata."),
                    MissingField(field: .countryCode, reason: .permissionDenied, detail: "macOS denied access to country-code metadata."),
                    MissingField(field: .security, reason: .permissionDenied, detail: "macOS denied access to security metadata.")
                ]
            )
        ],
        warnings: [
            AnalyzerWarning(
                id: "acquisition-permission-denied",
                severity: .warning,
                category: .permissions,
                summary: "macOS denied Wi-Fi metadata for this scan.",
                detail: "One or more observations were returned with permission-denied Wi-Fi fields. The snapshot preserves SSID, BSSID, channel, security, and related metadata as empty values instead of treating them as valid measurements."
            ),
            AnalyzerWarning(
                id: "acquisition-fully-redacted",
                severity: .warning,
                category: .permissions,
                summary: "macOS fully redacted Wi-Fi metadata for this scan.",
                detail: "The scan returned observations without usable identity, channel, or security metadata. CLI and shared reports keep those fields empty and avoid promoting the redacted entries as complete RF measurements."
            )
        ],
        supportedExports: [
            ExportContract(format: "json", includesProvenance: true, includesWarnings: true),
            ExportContract(format: "text", includesProvenance: true, includesWarnings: true)
        ]
    )
}
