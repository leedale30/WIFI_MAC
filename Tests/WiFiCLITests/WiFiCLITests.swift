import Foundation
import Testing
@testable import WiFiCLI
@testable import WiFiDomain

struct WiFiCLITests {
    @Test
    func scanTextOutputIncludesFindingsWarningsAndRecommendations() {
        let app = WiFiCLIApplication(service: StubWiFiService(snapshot: Self.fixtureSnapshot))

        let result = app.execute(arguments: ["scan"])

        #expect(result.exitCode == 0)
        #expect(result.stdout.contains("Top Findings:"))
        #expect(result.stdout.contains("Warnings:"))
        #expect(result.stdout.contains("Region Notes:"))
        #expect(result.stdout.contains("Scope Limits:"))
        #expect(result.stdout.contains("Merlin Evidence & Hints:"))
        #expect(result.stdout.contains("Provenance:"))
        #expect(result.stdout.contains("Ranked Recommendations:"))
        #expect(result.stdout.contains("Observed Networks:"))
        #expect(result.stdout.contains("Prefer 5GHz channel"))
    }

    @Test
    func scanJSONOutputIncludesWarningsRegionNotesAndSameLANEvidence() {
        let app = WiFiCLIApplication(service: StubWiFiService(snapshot: Self.fixtureSnapshot))

        let result = app.execute(arguments: ["scan", "--json", "--same-lan"])

        #expect(result.exitCode == 0)
        #expect(result.stdout.contains(#""analysis-country-mode-hint-mismatch""#))
        #expect(result.stdout.contains(#""scopeLimitations""#))
        #expect(result.stdout.contains(#""sameLANFingerprints""#))
        #expect(result.stdout.contains(#""ASUSWRT-Merlin""#))
        #expect(result.stdout.contains(#""Country-mode mismatch signals: AU.""#))
    }

    @Test
    func scanJSONOutputIsDeterministicAndMachineReadable() {
        let app = WiFiCLIApplication(service: StubWiFiService(snapshot: Self.fixtureSnapshot))

        let first = app.execute(arguments: ["scan", "--json"])
        let second = app.execute(arguments: ["scan", "--json"])

        #expect(first.exitCode == 0)
        #expect(first.stdout == second.stdout)
        #expect(first.stdout.contains(#""command" : "scan""#))
        #expect(first.stdout.contains(#""capturedAt" : "1970-01-01T00:00:01Z""#))
        #expect(first.stdout.contains(#""provenance""#))
        #expect(first.stdout.contains(#""regionNotes""#))
        #expect(first.stdout.contains(#""merlinEvidence""#))
        #expect(first.stdout.contains(#""recommendations""#))
    }

    @Test
    func capabilitiesTextOutputListsBackendsAndDiagnostics() {
        let app = WiFiCLIApplication(service: StubWiFiService(snapshot: Self.fixtureSnapshot))

        let result = app.execute(arguments: ["capabilities"])

        #expect(result.exitCode == 0)
        #expect(result.stdout.contains("Recommended backend: airport"))
        #expect(result.stdout.contains("- airport: available"))
        #expect(result.stdout.contains("- system_profiler: available"))
    }

    @Test
    func exportWritesJSONReportAndReturnsMetadata() throws {
        let tempDirectory = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: tempDirectory, withIntermediateDirectories: true)
        defer {
            try? FileManager.default.removeItem(at: tempDirectory)
        }

        let outputURL = tempDirectory.appendingPathComponent("report.json")
        let app = WiFiCLIApplication(service: StubWiFiService(snapshot: Self.fixtureSnapshot))

        let result = app.execute(arguments: [
            "export",
            "--format", "json",
            "--output", outputURL.path,
            "--json"
        ])

        #expect(result.exitCode == 0)
        #expect(FileManager.default.fileExists(atPath: outputURL.path))
        let contents = try String(contentsOf: outputURL, encoding: .utf8)
        #expect(contents.contains(#""analysis""#))
        #expect(contents.contains(#""snapshot""#))
        #expect(contents.contains(#""provenance""#))
        #expect(contents.contains(#""regionNotes""#))
        let metadata = try JSONSerialization.jsonObject(with: Data(result.stdout.utf8)) as? [String: Any]
        #expect(metadata?["outputPath"] as? String == outputURL.path)
    }

    @Test
    func diagnosticsReturnsStructuredOutputWhenScanFails() {
        let app = WiFiCLIApplication(service: StubWiFiService(snapshot: nil, scanError: StubError.failedScan))

        let result = app.execute(arguments: ["diagnostics", "--json"])

        #expect(result.exitCode == 0)
        #expect(result.stdout.contains(#""command" : "diagnostics""#))
        #expect(result.stdout.contains(#""scanError" : "scan fixture failed""#))
        #expect(result.stdout.contains(#""limitations""#))
    }

    @Test
    func diagnosticsTextOutputSummarizesPlatformLimitsAndFailureDetails() {
        let app = WiFiCLIApplication(service: StubWiFiService(snapshot: nil, scanError: StubError.failedScan))

        let result = app.execute(arguments: ["diagnostics"])

        #expect(result.exitCode == 0)
        #expect(result.stdout.contains("Diagnostics"))
        #expect(result.stdout.contains("Platform limits & scope:"))
        #expect(result.stdout.contains("Scan status: failed"))
        #expect(result.stdout.contains("Scan detail: scan fixture failed"))
        #expect(result.stdout.contains("The private `airport` backend is best-effort only"))
    }

    @Test
    func channelAnalysisAliasUsesAnalysisCommandPath() {
        let app = WiFiCLIApplication(service: StubWiFiService(snapshot: Self.fixtureSnapshot))

        let result = app.execute(arguments: ["channel-analysis", "--json"])

        #expect(result.exitCode == 0)
        #expect(result.stdout.contains(#""command" : "analyze""#))
    }

    @Test
    func diagnosticsExplainsInterfaceSelectionLimits() {
        let app = WiFiCLIApplication(service: StubWiFiService(snapshot: Self.fixtureSnapshot))

        let result = app.execute(arguments: ["diagnostics"])

        #expect(result.exitCode == 0)
        #expect(result.stdout.contains("invalid interface overrides fail closed instead of silently falling back"))
        #expect(result.stdout.contains("successful CoreWLAN scans report the resolved interface"))
    }

    @Test
    func scanOutputSurfacesPermissionDeniedWarningsWithoutInventingMeasurements() {
        let app = WiFiCLIApplication(service: StubWiFiService(snapshot: Self.permissionDeniedSnapshot))

        let result = app.execute(arguments: ["scan"])

        #expect(result.exitCode == 0)
        #expect(result.stdout.contains("macOS denied Wi-Fi metadata for this scan."))
        #expect(result.stdout.contains("macOS fully redacted Wi-Fi metadata for this scan."))
        #expect(result.stdout.contains("Strongest RSSI: n/a"))
        #expect(result.stdout.contains("No ranked channel recommendation is available from this snapshot."))
    }

    @Test
    func scanJSONOutputKeepsPermissionDeniedMeasurementsNull() {
        let app = WiFiCLIApplication(service: StubWiFiService(snapshot: Self.permissionDeniedSnapshot))

        let result = app.execute(arguments: ["scan", "--json"])

        #expect(result.exitCode == 0)
        #expect(result.stdout.contains(#""acquisition-permission-denied""#))
        #expect(result.stdout.contains(#""acquisition-fully-redacted""#))
        #expect(result.stdout.contains(#""strongestRSSI" : null"#))
        #expect(result.stdout.contains(#""topRecommendation" : null"#))
    }
}

private extension WiFiCLITests {
    static let fixtureSnapshot = ScanSnapshot(
        capturedAt: Date(timeIntervalSince1970: 1),
        interfaceName: "en0",
        capabilities: capabilityReport,
        observations: [
            NetworkObservation(
                id: "main-149",
                ssid: "Main5",
                bssid: "aa:bb:cc:dd:ee:01",
                rssi: -47,
                noise: -92,
                snr: nil,
                band: .band5GHz,
                primaryChannel: 149,
                channelWidth: .mhz80,
                countryCode: "CN",
                security: "WPA2 Personal",
                isHTEnabled: true,
                source: SourceProvenance(backend: .airport, detail: "fixture"),
                missingFields: []
            ),
            NetworkObservation(
                id: "neighbor-100",
                ssid: "NeighborDFS",
                bssid: "aa:bb:cc:dd:ee:02",
                rssi: -51,
                noise: -93,
                snr: nil,
                band: .band5GHz,
                primaryChannel: 100,
                channelWidth: .mhz80,
                countryCode: "AU",
                security: "WPA2 Personal",
                isHTEnabled: true,
                source: SourceProvenance(backend: .airport, detail: "fixture"),
                missingFields: []
            ),
            NetworkObservation(
                id: "neighbor-6",
                ssid: "Neighbor24",
                bssid: "aa:bb:cc:dd:ee:03",
                rssi: -55,
                noise: -91,
                snr: nil,
                band: .band2GHz,
                primaryChannel: 6,
                channelWidth: .mhz40,
                countryCode: "CN",
                security: "WPA2 Personal",
                isHTEnabled: true,
                source: SourceProvenance(backend: .airport, detail: "fixture"),
                missingFields: []
            )
        ],
        warnings: [
            AnalyzerWarning(
                id: "fixture-warning",
                severity: .info,
                category: .diagnostics,
                summary: "Fixture warning",
                detail: "Fixture warning detail"
            )
        ],
        merlinEvidence: [
            MerlinEvidence(
                kind: .confirmedMerlin,
                summary: "Same-LAN fingerprint exposes Merlin-specific branding via httpTitle.",
                confidence: 0.98,
                source: "same-lan-httpTitle:merlin"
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
        capturedAt: Date(timeIntervalSince1970: 2),
        interfaceName: "en0",
        capabilities: capabilityReport,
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
                source: SourceProvenance(backend: .airport, detail: "permission denied fixture"),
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

    static let capabilityReport = CapabilityReport(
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
            ),
            CapabilityDetail(
                name: "wdutil",
                state: .optional,
                path: "/usr/bin/wdutil",
                detail: "not installed"
            )
        ],
        recommendedBackend: .airport
    )
}

private struct StubWiFiService: WiFiCommandService {
    let snapshot: ScanSnapshot?
    var scanError: Error?

    func detectCapabilities() -> CapabilityReport {
        WiFiCLITests.capabilityReport
    }

    func scan(interfaceName: String?, includeSameLANFingerprints: Bool) throws -> ScanSnapshot {
        if let scanError {
            throw scanError
        }
        guard let snapshot else {
            throw StubError.failedScan
        }
        return snapshot
    }
}

private enum StubError: Error, LocalizedError {
    case failedScan

    var errorDescription: String? {
        switch self {
        case .failedScan:
            return "scan fixture failed"
        }
    }
}
