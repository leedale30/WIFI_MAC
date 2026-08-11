import Foundation
import Testing
@testable import WiFiCapture
@testable import WiFiDomain

struct WiFiCaptureTests {
    @Test
    func airportParserPreservesMissingFieldsWithoutFabrication() throws {
        let parser = AirportScanParser()
        let snapshot = try parser.parse(
            scanOutput: Self.airportOutput,
            interfaceName: "en0",
            capabilities: Self.capabilityReport(airportAvailable: true)
        )

        #expect(snapshot.observations.count == 2)
        #expect(snapshot.observations[0].ssid == "Home Network")
        #expect(snapshot.observations[0].primaryChannel == 149)
        #expect(snapshot.observations[0].band == .band5GHz)
        #expect(snapshot.observations[1].ssid == nil)
        #expect(snapshot.observations[1].primaryChannel == 6)
        #expect(snapshot.observations[1].band == .band2GHz)
        #expect(snapshot.observations[1].missingFields.contains { $0.field == .ssid && $0.reason == .redacted })
        #expect(snapshot.warnings.contains { $0.id == "airport-missing-fields" })
    }

    @Test
    func airportParserNormalizesHiddenAndInvalidColumnsWithoutInventingValues() throws {
        let parser = AirportScanParser()
        let snapshot = try parser.parse(
            scanOutput: Self.airportNormalizationOutput,
            interfaceName: "en1",
            capabilities: Self.capabilityReport(airportAvailable: true),
            capturedAt: Date(timeIntervalSince1970: 5)
        )

        #expect(snapshot.interfaceName == "en1")
        #expect(snapshot.observations.count == 2)

        let hidden = snapshot.observations[0]
        #expect(hidden.id == "airport-0")
        #expect(hidden.ssid == nil)
        #expect(hidden.bssid == nil)
        #expect(hidden.primaryChannel == nil)
        #expect(hidden.band == nil)
        #expect(hidden.security == nil)
        #expect(hidden.isHTEnabled == false)
        #expect(hidden.missingFields.contains { $0.field == .ssid && $0.reason == .redacted })
        #expect(hidden.missingFields.contains { $0.field == .bssid && $0.reason == .redacted })
        #expect(hidden.missingFields.contains { $0.field == .primaryChannel && $0.reason == .notReported })
        #expect(hidden.missingFields.contains { $0.field == .band && $0.reason == .notReported })
        #expect(hidden.missingFields.contains { $0.field == .security && $0.reason == .notReported })

        let bonded = snapshot.observations[1]
        #expect(bonded.ssid == "Mesh Backhaul")
        #expect(bonded.primaryChannel == 157)
        #expect(bonded.band == .band5GHz)
        #expect(bonded.isHTEnabled == true)
        #expect(bonded.countryCode == "CN")
    }

    @Test
    func airportParserRejectsOutputWithoutExpectedHeader() {
        let parser = AirportScanParser()

        #expect(throws: AirportScanParserError.missingHeader) {
            try parser.parse(
                scanOutput: "Not airport output",
                interfaceName: "en0",
                capabilities: Self.capabilityReport(airportAvailable: true)
            )
        }
    }

    @Test
    func capabilityDetectorPrefersAirportWhenPresent() {
        let detector = WiFiCapabilityDetector(
            pathChecker: MockPathChecker(executablePaths: [WiFiCapabilityDetector.airportPath, "/usr/sbin/system_profiler"])
        )

        let report = detector.detect()

        #expect(report.airport.state == .available)
        #expect(report.recommendedBackend == .airport)
        #expect(report.coreWLAN.state == .available)
    }

    @Test
    func coreWLANBackendReportsResolvedInterfaceName() throws {
        let backend = CoreWLANScanBackend(
            provider: MockCoreWLANProvider(
                result: CoreWLANScanResult(
                    interfaceName: "en0",
                    observations: [
                        CoreWLANObservation(
                            ssid: "Resolved",
                            bssid: "11:22:33:44:55:aa",
                            rssi: -57,
                            noise: -92,
                            channel: 149,
                            channelWidth: .mhz80,
                            countryCode: "CN",
                            security: nil
                        )
                    ]
                )
            )
        )

        let snapshot = try backend.scan(
            interfaceName: "en9",
            capabilities: Self.capabilityReport(airportAvailable: false)
        )

        #expect(snapshot.interfaceName == "en0")
        #expect(snapshot.observations.count == 1)
    }

    @Test
    func acquisitionServiceFallsBackToCoreWLANWhenAirportFails() throws {
        let detector = WiFiCapabilityDetector(
            pathChecker: MockPathChecker(executablePaths: [WiFiCapabilityDetector.airportPath])
        )

        let expectedSnapshot = ScanSnapshot(
            capturedAt: Date(timeIntervalSince1970: 1),
            interfaceName: "en0",
            capabilities: Self.capabilityReport(airportAvailable: true),
            observations: [
                NetworkObservation(
                    id: "corewlan-1",
                    ssid: "Fallback",
                    bssid: "11:22:33:44:55:66",
                    rssi: -55,
                    noise: -92,
                    snr: 37,
                    band: .band5GHz,
                    primaryChannel: 149,
                    channelWidth: .mhz80,
                    countryCode: "CN",
                    security: "WPA2 Personal",
                    isHTEnabled: true,
                    source: SourceProvenance(backend: .coreWLAN, detail: "test"),
                    missingFields: []
                )
            ],
            warnings: []
        )

        let service = WiFiAcquisitionService(
            detector: detector,
            airportBackend: ThrowingBackend(error: WiFiCaptureError.commandFailed("airport failed")),
            coreWLANBackend: SnapshotBackend(snapshot: expectedSnapshot)
        )

        let snapshot = try service.scan(interfaceName: nil)

        #expect(snapshot.observations == expectedSnapshot.observations)
        #expect(snapshot.warnings.contains { $0.id == "airport-degraded-mode" })
    }

    @Test
    func acquisitionServiceFailsClosedForInvalidExplicitInterface() {
        let service = WiFiAcquisitionService(
            detector: WiFiCapabilityDetector(
                pathChecker: MockPathChecker(executablePaths: [WiFiCapabilityDetector.airportPath])
            ),
            airportBackend: SnapshotBackend(snapshot: Self.emptySnapshot(interfaceName: nil)),
            coreWLANBackend: ThrowingBackend(
                error: WiFiCaptureError.scanFailed(
                    "The requested Wi-Fi interface 'en9' is not available for CoreWLAN scanning."
                )
            )
        )

        do {
            _ = try service.scan(interfaceName: "en9")
            Issue.record("Expected explicit invalid interface selection to fail closed.")
        } catch {
            #expect(
                error.localizedDescription == "The requested Wi-Fi interface 'en9' is not available for CoreWLAN scanning."
            )
        }
    }

    @Test
    func acquisitionServiceAttachesSameLANFingerprintsWhenOptedIn() throws {
        let expectedSnapshot = ScanSnapshot(
            capturedAt: Date(timeIntervalSince1970: 2),
            interfaceName: "en0",
            capabilities: Self.capabilityReport(airportAvailable: true),
            observations: [],
            warnings: []
        )

        let service = WiFiAcquisitionService(
            detector: WiFiCapabilityDetector(
                pathChecker: MockPathChecker(executablePaths: [WiFiCapabilityDetector.airportPath])
            ),
            airportBackend: SnapshotBackend(snapshot: expectedSnapshot),
            coreWLANBackend: SnapshotBackend(snapshot: expectedSnapshot),
            sameLANFingerprintProbe: StaticFingerprintProbe(
                fingerprints: [
                    SameLANFingerprintEvidence(
                        kind: .httpHeader,
                        value: "Server: Asuswrt-Merlin",
                        source: "http://192.168.50.1",
                        detail: "fixture"
                    )
                ]
            )
        )

        let snapshot = try service.scan(
            interfaceName: "en0",
            includeSameLANFingerprints: true
        )

        #expect(snapshot.sameLANFingerprints.count == 1)
        #expect(snapshot.sameLANFingerprints.first?.value == "Server: Asuswrt-Merlin")
    }

    @Test
    func acquisitionServicePassesResolvedCoreWLANInterfaceToSameLANProbe() throws {
        let probe = RecordingFingerprintProbe()
        let expectedSnapshot = Self.emptySnapshot(interfaceName: "en3")

        let service = WiFiAcquisitionService(
            detector: WiFiCapabilityDetector(pathChecker: MockPathChecker(executablePaths: [])),
            airportBackend: SnapshotBackend(snapshot: Self.emptySnapshot(interfaceName: nil)),
            coreWLANBackend: SnapshotBackend(snapshot: expectedSnapshot),
            sameLANFingerprintProbe: probe
        )

        let snapshot = try service.scan(interfaceName: nil, includeSameLANFingerprints: true)

        #expect(snapshot.interfaceName == "en3")
        #expect(probe.receivedInterfaceNames == ["en3"])
    }

    @Test
    func acquisitionServiceWarnsWhenSameLANProbeIsUnavailableInStockBuild() throws {
        let expectedSnapshot = ScanSnapshot(
            capturedAt: Date(timeIntervalSince1970: 3),
            interfaceName: "en0",
            capabilities: Self.capabilityReport(airportAvailable: true),
            observations: [],
            warnings: []
        )

        let service = WiFiAcquisitionService(
            detector: WiFiCapabilityDetector(
                pathChecker: MockPathChecker(executablePaths: [WiFiCapabilityDetector.airportPath])
            ),
            airportBackend: SnapshotBackend(snapshot: expectedSnapshot),
            coreWLANBackend: SnapshotBackend(snapshot: expectedSnapshot)
        )

        let snapshot = try service.scan(
            interfaceName: nil,
            includeSameLANFingerprints: true
        )

        #expect(snapshot.sameLANFingerprints.isEmpty)
        #expect(snapshot.warnings.contains {
            $0.id == "same-lan-fingerprint-unavailable" &&
            $0.detail.contains("custom probe implementation is injected")
        })
    }

    @Test
    func acquisitionServiceSurfacesPermissionDeniedAndFullyRedactedScans() throws {
        let service = WiFiAcquisitionService(
            detector: WiFiCapabilityDetector(
                pathChecker: MockPathChecker(executablePaths: [WiFiCapabilityDetector.airportPath])
            ),
            airportBackend: SnapshotBackend(snapshot: Self.permissionDeniedSnapshot),
            coreWLANBackend: SnapshotBackend(snapshot: Self.permissionDeniedSnapshot)
        )

        let snapshot = try service.scan(interfaceName: nil)

        #expect(snapshot.observations.count == 1)
        #expect(snapshot.observations[0].rssi == nil)
        #expect(snapshot.observations[0].missingFields.contains { $0.field == .ssid && $0.reason == .permissionDenied })
        #expect(snapshot.warnings.contains {
            $0.id == "acquisition-permission-denied" &&
            $0.summary == "macOS denied Wi-Fi metadata for this scan."
        })
        #expect(snapshot.warnings.contains {
            $0.id == "acquisition-fully-redacted" &&
            $0.detail.contains("avoid promoting the redacted entries as complete RF measurements")
        })
    }

    @Test
    func acquisitionServiceUsesCoreWLANWhenExplicitInterfaceIsRequested() throws {
        let expectedSnapshot = ScanSnapshot(
            capturedAt: Date(timeIntervalSince1970: 4),
            interfaceName: "en1",
            capabilities: Self.capabilityReport(airportAvailable: true),
            observations: [
                NetworkObservation(
                    id: "corewlan-interface",
                    ssid: "Targeted",
                    bssid: "11:22:33:44:55:67",
                    rssi: -60,
                    noise: -93,
                    snr: 33,
                    band: .band5GHz,
                    primaryChannel: 149,
                    channelWidth: .mhz80,
                    countryCode: "CN",
                    security: "WPA2 Personal",
                    isHTEnabled: true,
                    source: SourceProvenance(backend: .coreWLAN, detail: "test"),
                    missingFields: []
                )
            ],
            warnings: []
        )

        let service = WiFiAcquisitionService(
            detector: WiFiCapabilityDetector(
                pathChecker: MockPathChecker(executablePaths: [WiFiCapabilityDetector.airportPath])
            ),
            airportBackend: ThrowingBackend(error: WiFiCaptureError.commandFailed("airport should not run")),
            coreWLANBackend: SnapshotBackend(snapshot: expectedSnapshot)
        )

        let snapshot = try service.scan(interfaceName: "en1")

        #expect(snapshot.interfaceName == "en1")
        #expect(snapshot.observations.first?.source.backend == .coreWLAN)
        #expect(snapshot.warnings.contains {
            $0.id == "interface-selection-corewlan" &&
            $0.detail.contains("private airport backend cannot target a specific interface") &&
            $0.detail.contains("CoreWLAN resolved the scan to 'en1'")
        })
    }
}

private extension WiFiCaptureTests {
    static let airportOutput = """
                                SSID BSSID             RSSI CHANNEL HT CC SECURITY (auth/unicast/group)
                        Home Network aa:bb:cc:dd:ee:ff -45  149     Y  US WPA2(PSK/AES/AES)
                                     11:22:33:44:55:66 -83  6       Y  CN WPA2(PSK/AES/AES)
        """

    static let airportNormalizationOutput = """
                                SSID BSSID             RSSI CHANNEL HT CC SECURITY (auth/unicast/group)
                                     --                -76  ???     N  CN
                        Mesh Backhaul aa:aa:aa:aa:aa:aa -55  157,+1  Y  CN WPA3(PSK/AES/AES)
        """

    static func capabilityReport(airportAvailable: Bool) -> CapabilityReport {
        CapabilityReport(
            airport: CapabilityDetail(
                name: "airport",
                state: airportAvailable ? .available : .unavailable,
                isPreferred: airportAvailable,
                path: WiFiCapabilityDetector.airportPath,
                detail: airportAvailable ? "present" : "missing"
            ),
            coreWLAN: CapabilityDetail(
                name: "CoreWLAN",
                state: .available,
                isPreferred: !airportAvailable,
                detail: "available"
            ),
            diagnostics: [],
            recommendedBackend: airportAvailable ? .airport : .coreWLAN
        )
    }

    static func emptySnapshot(interfaceName: String?) -> ScanSnapshot {
        ScanSnapshot(
            capturedAt: Date(timeIntervalSince1970: 9),
            interfaceName: interfaceName,
            capabilities: capabilityReport(airportAvailable: false),
            observations: [],
            warnings: []
        )
    }

    static let permissionDeniedSnapshot = ScanSnapshot(
        capturedAt: Date(timeIntervalSince1970: 11),
        interfaceName: "en0",
        capabilities: capabilityReport(airportAvailable: true),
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
        warnings: []
    )
}

private struct MockPathChecker: PathChecking {
    let executablePaths: Set<String>

    func isExecutableFile(atPath path: String) -> Bool {
        executablePaths.contains(path)
    }
}

private struct ThrowingBackend: ScanBackend {
    let error: Error

    func scan(interfaceName: String?, capabilities: CapabilityReport) throws -> ScanSnapshot {
        throw error
    }
}

private struct SnapshotBackend: ScanBackend {
    let snapshot: ScanSnapshot

    func scan(interfaceName: String?, capabilities: CapabilityReport) throws -> ScanSnapshot {
        snapshot
    }
}

private struct StaticFingerprintProbe: SameLANFingerprintProbing {
    let fingerprints: [SameLANFingerprintEvidence]

    func collect(interfaceName: String?) throws -> [SameLANFingerprintEvidence] {
        fingerprints
    }
}

private struct MockCoreWLANProvider: CoreWLANProviding {
    let result: CoreWLANScanResult

    func scan(interfaceName: String?) throws -> CoreWLANScanResult {
        result
    }
}

private final class RecordingFingerprintProbe: @unchecked Sendable, SameLANFingerprintProbing {
    private(set) var receivedInterfaceNames: [String?] = []

    func collect(interfaceName: String?) throws -> [SameLANFingerprintEvidence] {
        receivedInterfaceNames.append(interfaceName)
        return []
    }
}
