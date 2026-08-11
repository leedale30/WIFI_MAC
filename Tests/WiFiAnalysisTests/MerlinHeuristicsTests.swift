import Foundation
import Testing
@testable import WiFiAnalysis
@testable import WiFiDomain

struct MerlinHeuristicsTests {
    @Test
    func analyzerConfirmsMerlinFromSameLANFingerprint() {
        let snapshot = Self.snapshot(
            observations: [
                Self.observation(
                    id: "main",
                    ssid: "HomeWiFi",
                    bssid: "3C:7C:3F:AA:BB:CC",
                    rssi: -50,
                    noise: -92,
                    snr: nil,
                    band: .band5GHz,
                    channel: 149,
                    width: .mhz80
                )
            ],
            sameLANFingerprints: [
                SameLANFingerprintEvidence(
                    kind: .httpHeader,
                    value: "Server: Asuswrt-Merlin",
                    source: "http://192.168.50.1",
                    detail: "Router admin page response header"
                )
            ]
        )

        let analysis = SnapshotAnalyzer().analyze(snapshot: snapshot)

        #expect(analysis.merlinEvidence.contains {
            $0.source.contains("same-lan-httpHeader") && $0.confidence >= 0.95 && $0.kind == .confirmedMerlin
        })
    }

    @Test
    func analyzerTreatsAsusBrandingAndMeshFamiliesAsModerateMerlinSignals() {
        let snapshot = Self.snapshot(
            observations: [
                Self.observation(
                    id: "mesh-24",
                    ssid: "ZenWiFi Home 2G",
                    bssid: "3C:7C:3F:00:00:01",
                    rssi: -48,
                    noise: -91,
                    snr: nil,
                    band: .band2GHz,
                    channel: 1,
                    width: .mhz20
                ),
                Self.observation(
                    id: "mesh-5",
                    ssid: "ZenWiFi Home 5G",
                    bssid: "3C:7C:3F:00:00:02",
                    rssi: -46,
                    noise: -92,
                    snr: nil,
                    band: .band5GHz,
                    channel: 149,
                    width: .mhz80
                ),
                Self.observation(
                    id: "mesh-node",
                    ssid: "ZenWiFi Home Mesh Node",
                    bssid: "3C:7C:3F:00:00:03",
                    rssi: -59,
                    noise: -92,
                    snr: nil,
                    band: .band5GHz,
                    channel: 153,
                    width: .mhz80
                )
            ],
            sameLANFingerprints: [
                SameLANFingerprintEvidence(
                    kind: .hostname,
                    value: "router.asus.com",
                    source: "dns-sd",
                    detail: "Local hostname advertised the default ASUS router domain."
                )
            ]
        )

        let analysis = SnapshotAnalyzer().analyze(snapshot: snapshot)

        #expect(analysis.merlinEvidence.contains {
            $0.source.hasPrefix("same-lan-hostname:") && $0.confidence == 0.74 && $0.kind == .vendorHint
        })
        #expect(analysis.merlinEvidence.contains { $0.source == "passive-asus-vendor-signals" && $0.kind == .vendorHint })
        #expect(analysis.merlinEvidence.contains { $0.source == "passive-aimesh-grouping" && $0.kind == .topologyHint })
    }

    @Test
    func analyzerDetectsAsusGuestIotAndAiMeshHintsWithoutOverclaiming() {
        let snapshot = Self.snapshot(
            observations: [
                Self.observation(
                    id: "main-24",
                    ssid: "HomeWiFi",
                    bssid: "3C:7C:3F:AA:AA:01",
                    rssi: -49,
                    noise: -91,
                    snr: nil,
                    band: .band2GHz,
                    channel: 1,
                    width: .mhz20
                ),
                Self.observation(
                    id: "main-5",
                    ssid: "HomeWiFi-5G",
                    bssid: "3C:7C:3F:AA:AA:02",
                    rssi: -47,
                    noise: -92,
                    snr: nil,
                    band: .band5GHz,
                    channel: 149,
                    width: .mhz80
                ),
                Self.observation(
                    id: "guest-24",
                    ssid: "HomeWiFi_Guest",
                    bssid: "3C:7C:3F:AA:AA:03",
                    rssi: -58,
                    noise: -92,
                    snr: nil,
                    band: .band2GHz,
                    channel: 6,
                    width: .mhz20
                ),
                Self.observation(
                    id: "iot-24",
                    ssid: "HomeWiFi_IoT",
                    bssid: "3C:7C:3F:AA:AA:04",
                    rssi: -61,
                    noise: -93,
                    snr: nil,
                    band: .band2GHz,
                    channel: 11,
                    width: .mhz20
                )
            ]
        )

        let analysis = SnapshotAnalyzer().analyze(snapshot: snapshot)

        #expect(analysis.merlinEvidence.contains { $0.source == "passive-asus-vendor-signals" && $0.kind == .vendorHint })
        #expect(analysis.merlinEvidence.contains { $0.source == "passive-aimesh-grouping" && $0.kind == .topologyHint })
        #expect(analysis.warnings.contains { $0.id == "merlin-guest-ssid-hint" })
        #expect(analysis.warnings.contains { $0.id == "merlin-iot-ssid-hint" })
        #expect(analysis.warnings.first(where: { $0.id == "merlin-guest-ssid-hint" })?.detail.contains("topology hint only") == true)
        #expect(analysis.warnings.first(where: { $0.id == "merlin-iot-ssid-hint" })?.detail.contains("does not confirm Merlin by itself") == true)
    }

    @Test
    func analyzerDoesNotInventVendorEvidenceFromGenericGuestAndIotNamesAlone() {
        let snapshot = Self.snapshot(
            observations: [
                Self.observation(
                    id: "guest",
                    ssid: "Family Guest",
                    bssid: "11:22:33:44:55:01",
                    rssi: -57,
                    noise: -92,
                    snr: nil,
                    band: .band2GHz,
                    channel: 6,
                    width: .mhz20
                ),
                Self.observation(
                    id: "iot",
                    ssid: "Family IoT",
                    bssid: "11:22:33:44:55:02",
                    rssi: -59,
                    noise: -92,
                    snr: nil,
                    band: .band2GHz,
                    channel: 11,
                    width: .mhz20
                )
            ]
        )

        let analysis = SnapshotAnalyzer().analyze(snapshot: snapshot)

        #expect(!analysis.merlinEvidence.contains { $0.source == "passive-asus-vendor-signals" })
        #expect(!analysis.merlinEvidence.contains { $0.source == "passive-aimesh-grouping" })
        #expect(analysis.warnings.contains { $0.id == "merlin-guest-ssid-hint" })
        #expect(analysis.warnings.contains { $0.id == "merlin-iot-ssid-hint" })
    }
}

private extension MerlinHeuristicsTests {
    static func snapshot(
        capturedAt: Date = Date(timeIntervalSince1970: 1),
        observations: [NetworkObservation],
        sameLANFingerprints: [SameLANFingerprintEvidence] = []
    ) -> ScanSnapshot {
        ScanSnapshot(
            capturedAt: capturedAt,
            interfaceName: "en0",
            capabilities: capabilityReport,
            observations: observations,
            warnings: [],
            sameLANFingerprints: sameLANFingerprints
        )
    }

    static func observation(
        id: String,
        ssid: String,
        bssid: String,
        rssi: Int?,
        noise: Int?,
        snr: Int?,
        band: WiFiBand,
        channel: Int,
        width: WiFiChannelWidth
    ) -> NetworkObservation {
        NetworkObservation(
            id: id,
            ssid: ssid,
            bssid: bssid,
            rssi: rssi,
            noise: noise,
            snr: snr,
            band: band,
            primaryChannel: channel,
            channelWidth: width,
            countryCode: "CN",
            security: "WPA2 Personal",
            isHTEnabled: width != .mhz20,
            source: SourceProvenance(backend: .airport, detail: "fixture"),
            missingFields: []
        )
    }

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
        diagnostics: [],
        recommendedBackend: .airport
    )
}
