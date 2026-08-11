import Foundation
import Testing
@testable import WiFiAnalysis
@testable import WiFiDomain

struct WiFiAnalysisTests {
    @Test
    func analyzerDerivesMetricsAndFlagsOverlapPressure() {
        let snapshot = Self.snapshot(
            observations: [
                Self.observation(id: "ap-1", ssid: "Main", rssi: -48, noise: -92, snr: nil, band: .band2GHz, channel: 1, width: .mhz20),
                Self.observation(id: "ap-4", ssid: "Neighbor", rssi: -58, noise: -90, snr: nil, band: .band2GHz, channel: 4, width: .mhz20),
                Self.observation(id: "ap-8", ssid: "Far", rssi: -74, noise: -94, snr: nil, band: .band2GHz, channel: 8, width: .mhz20)
            ]
        )

        let analysis = SnapshotAnalyzer().analyze(snapshot: snapshot)

        #expect(analysis.observationMetrics.count == 3)
        #expect(analysis.observationMetrics.contains { $0.observationID == "ap-1" && $0.derivedSNR == 44 })
        #expect(analysis.warnings.contains { $0.id == "analysis-overlapping-channels" })

        let best24GHz = analysis.channelAssessments
            .filter { $0.band == .band2GHz }
            .max { $0.score < $1.score }

        #expect(best24GHz?.channel == 11)
    }

    @Test
    func analyzerPromotesConfidenceFromLowToMediumAndHighAcrossStableSamples() {
        let current = Self.snapshot(
            capturedAt: Date(timeIntervalSince1970: 40),
            observations: [
                Self.observation(id: "stable-24", ssid: "Stable24", rssi: -48, noise: -92, snr: nil, band: .band2GHz, channel: 1, width: .mhz20),
                Self.observation(id: "stable-5", ssid: "Stable5", rssi: -50, noise: -94, snr: nil, band: .band5GHz, channel: 149, width: .mhz80)
            ]
        )
        let mediumHistory = [
            Self.snapshot(
                capturedAt: Date(timeIntervalSince1970: 30),
                observations: [
                    Self.observation(id: "stable-24-h1", ssid: "Stable24", rssi: -49, noise: -92, snr: nil, band: .band2GHz, channel: 1, width: .mhz20),
                    Self.observation(id: "stable-5-h1", ssid: "Stable5", rssi: -51, noise: -94, snr: nil, band: .band5GHz, channel: 149, width: .mhz80)
                ]
            )
        ]
        let highHistory = mediumHistory + [
            Self.snapshot(
                capturedAt: Date(timeIntervalSince1970: 35),
                observations: [
                    Self.observation(id: "stable-24-h2", ssid: "Stable24", rssi: -47, noise: -92, snr: nil, band: .band2GHz, channel: 1, width: .mhz20),
                    Self.observation(id: "stable-5-h2", ssid: "Stable5", rssi: -49, noise: -94, snr: nil, band: .band5GHz, channel: 149, width: .mhz80)
                ]
            )
        ]

        let low = SnapshotAnalyzer().analyze(snapshot: current)
        let medium = SnapshotAnalyzer().analyze(snapshot: current, history: mediumHistory)
        let high = SnapshotAnalyzer().analyze(snapshot: current, history: highHistory)

        #expect(low.confidenceLevel == .low)
        #expect(medium.confidenceLevel == .medium)
        #expect(high.confidenceLevel == .high)
        #expect(low.confidence < medium.confidence)
        #expect(medium.confidence < high.confidence)
    }

    @Test
    func analyzerWarnsOn40MHzIn24GHzAndLowConfidence() {
        let snapshot = Self.snapshot(
            observations: [
                Self.observation(id: "wide-24", ssid: "Wide", rssi: -51, noise: -90, snr: nil, band: .band2GHz, channel: 6, width: .mhz40),
                Self.observation(id: "clean-5", ssid: "Backhaul", rssi: -60, noise: -95, snr: nil, band: .band5GHz, channel: 149, width: .mhz80)
            ]
        )

        let analysis = SnapshotAnalyzer().analyze(snapshot: snapshot)

        #expect(analysis.confidenceLevel == .low)
        #expect(analysis.warnings.contains { $0.id == "analysis-40mhz-interference" })
        #expect(analysis.warnings.contains { $0.id == "analysis-low-confidence" })
    }

    @Test
    func analyzerDenseApartmentFixtureFavorsNonOverlapping24GHzChannels() {
        let snapshot = Self.snapshot(
            observations: Self.denseApartmentObservations
        )

        let analysis = SnapshotAnalyzer().analyze(snapshot: snapshot)
        let best24GHz = analysis.channelAssessments
            .filter { $0.band == .band2GHz }
            .max { $0.score < $1.score }

        #expect(analysis.networkCount == Self.denseApartmentObservations.count)
        #expect(analysis.warnings.contains { $0.id == "analysis-overlapping-channels" })
        #expect(analysis.warnings.contains { $0.id == "analysis-40mhz-interference" })
        #expect(best24GHz?.channel == 11)
    }

    @Test
    func analyzerPrefersNonDFSRecommendationsWhenDFSLooksBusyAndHistoryIsStable() {
        let current = Self.snapshot(
            capturedAt: Date(timeIntervalSince1970: 30),
            observations: [
                Self.observation(id: "dfs-1", ssid: "DFS-1", rssi: -53, noise: -93, snr: nil, band: .band5GHz, channel: 100, width: .mhz80),
                Self.observation(id: "dfs-2", ssid: "DFS-2", rssi: -57, noise: -94, snr: nil, band: .band5GHz, channel: 104, width: .mhz80),
                Self.observation(id: "non-dfs", ssid: "Clean", rssi: -71, noise: -95, snr: nil, band: .band5GHz, channel: 149, width: .mhz80)
            ]
        )
        let history = [
            Self.snapshot(
                capturedAt: Date(timeIntervalSince1970: 10),
                observations: [
                    Self.observation(id: "dfs-1-h1", ssid: "DFS-1", rssi: -54, noise: -93, snr: nil, band: .band5GHz, channel: 100, width: .mhz80),
                    Self.observation(id: "dfs-2-h1", ssid: "DFS-2", rssi: -58, noise: -94, snr: nil, band: .band5GHz, channel: 104, width: .mhz80),
                    Self.observation(id: "non-dfs-h1", ssid: "Clean", rssi: -70, noise: -95, snr: nil, band: .band5GHz, channel: 149, width: .mhz80)
                ]
            ),
            Self.snapshot(
                capturedAt: Date(timeIntervalSince1970: 20),
                observations: [
                    Self.observation(id: "dfs-1-h2", ssid: "DFS-1", rssi: -52, noise: -93, snr: nil, band: .band5GHz, channel: 100, width: .mhz80),
                    Self.observation(id: "dfs-2-h2", ssid: "DFS-2", rssi: -56, noise: -94, snr: nil, band: .band5GHz, channel: 104, width: .mhz80),
                    Self.observation(id: "non-dfs-h2", ssid: "Clean", rssi: -69, noise: -95, snr: nil, band: .band5GHz, channel: 149, width: .mhz80)
                ]
            )
        ]

        let analysis = SnapshotAnalyzer().analyze(snapshot: current, history: history)

        #expect(analysis.stabilityScore > 0.75)
        #expect(analysis.confidenceLevel != .low)
        #expect(analysis.warnings.contains { $0.id == "analysis-dfs-congestion" })

        let top5GHzRecommendation = analysis.recommendations.first { $0.band == .band5GHz }
        #expect(top5GHzRecommendation?.channel != nil)
        #expect(top5GHzRecommendation?.channel.map { !(52...144).contains($0) } == true)
    }

    @Test
    func analyzerAppliesChinaLegalityAndPrefersChinaSafeDefaultsWhenConfidenceIsHigh() {
        let snapshot = Self.snapshot(
            observations: [
                Self.observation(id: "cn-main-24", ssid: "Main24", rssi: -50, noise: -92, snr: nil, band: .band2GHz, channel: 1, width: .mhz20),
                Self.observation(id: "cn-neighbor-24", ssid: "Neighbor24", rssi: -55, noise: -92, snr: nil, band: .band2GHz, channel: 6, width: .mhz20),
                Self.observation(id: "cn-main-5", ssid: "Main5", rssi: -52, noise: -94, snr: nil, band: .band5GHz, channel: 149, width: .mhz80),
                Self.observation(id: "cn-neighbor-5", ssid: "Neighbor5", rssi: -58, noise: -94, snr: nil, band: .band5GHz, channel: 153, width: .mhz80)
            ]
        )

        let analysis = SnapshotAnalyzer().analyze(snapshot: snapshot)

        #expect(analysis.regionResolution.usesConservativeChinaFallback)
        #expect(analysis.regionResolution.inferredCountryCode == "CN")

        let best24GHz = analysis.channelAssessments
            .filter { $0.band == .band2GHz }
            .max { $0.score < $1.score }
        let best5GHz = analysis.channelAssessments
            .filter { $0.band == .band5GHz }
            .max { $0.score < $1.score }

        #expect(best24GHz?.channel == 11)
        #expect(best5GHz.map { [149, 153, 157, 161].contains($0.channel) } == true)
        #expect(!analysis.channelAssessments.contains { $0.band == .band5GHz && (100...144).contains($0.channel) })
    }

    @Test
    func analyzerKeepsChannel13AsFallbackWithoutExplicitRegionSelection() {
        let snapshot = Self.snapshot(
            observations: [
                Self.observation(id: "busy-1", ssid: "Busy1", rssi: -41, noise: -91, snr: nil, band: .band2GHz, channel: 1, width: .mhz20),
                Self.observation(id: "busy-2", ssid: "Busy2", rssi: -42, noise: -91, snr: nil, band: .band2GHz, channel: 2, width: .mhz20),
                Self.observation(id: "busy-3", ssid: "Busy3", rssi: -43, noise: -91, snr: nil, band: .band2GHz, channel: 3, width: .mhz20),
                Self.observation(id: "busy-4", ssid: "Busy4", rssi: -42, noise: -91, snr: nil, band: .band2GHz, channel: 4, width: .mhz20),
                Self.observation(id: "busy-6", ssid: "Busy6", rssi: -42, noise: -91, snr: nil, band: .band2GHz, channel: 6, width: .mhz20),
                Self.observation(id: "busy-9", ssid: "Busy9", rssi: -41, noise: -91, snr: nil, band: .band2GHz, channel: 9, width: .mhz20),
                Self.observation(id: "busy-10", ssid: "Busy10", rssi: -42, noise: -91, snr: nil, band: .band2GHz, channel: 10, width: .mhz20)
            ]
        )

        let analysis = SnapshotAnalyzer().analyze(snapshot: snapshot)

        let best24GHz = analysis.channelAssessments
            .filter { $0.band == .band2GHz }
            .max { $0.score < $1.score }

        #expect(analysis.regionResolution.usesConservativeChinaFallback)
        #expect(best24GHz?.channel == 11)
        #expect(!analysis.channelAssessments.contains { $0.band == .band2GHz && $0.channel == 13 })
    }

    @Test
    func analyzerUsesConservativeChinaFallbackWhenCountryEvidenceIsMixed() {
        let snapshot = Self.snapshot(
            observations: [
                Self.observation(id: "cn-24-1", ssid: "CN-1", rssi: -54, noise: -92, snr: nil, band: .band2GHz, channel: 1, width: .mhz20, countryCode: "CN"),
                Self.observation(id: "cn-24-2", ssid: "CN-2", rssi: -54, noise: -92, snr: nil, band: .band2GHz, channel: 6, width: .mhz20, countryCode: "CN"),
                Self.observation(id: "au-5-1", ssid: "AU-1", rssi: -54, noise: -94, snr: nil, band: .band5GHz, channel: 149, width: .mhz80, countryCode: "AU"),
                Self.observation(id: "au-5-2", ssid: "AU-2", rssi: -54, noise: -94, snr: nil, band: .band5GHz, channel: 153, width: .mhz80, countryCode: "AU")
            ]
        )

        let analysis = SnapshotAnalyzer().analyze(snapshot: snapshot)

        #expect(analysis.regionResolution.usesConservativeChinaFallback)
        #expect(analysis.warnings.contains { $0.id == "analysis-region-hint-only" })
        #expect(!analysis.channelAssessments.contains { $0.band == .band5GHz && $0.isDFS })
        #expect(analysis.recommendations.first { $0.band == .band5GHz }?.reasons.contains {
            $0.contains("China-oriented compatibility guidance")
        } == true)
    }

    @Test
    func analyzerWarnsWhenAustraliaModeAppearsInsideLikelyChinaEnvironment() {
        let snapshot = Self.snapshot(
            observations: [
                Self.observation(id: "cn-main-1", ssid: "ChinaMain", rssi: -50, noise: -92, snr: nil, band: .band2GHz, channel: 1, width: .mhz20, countryCode: "CN"),
                Self.observation(id: "cn-main-2", ssid: "ChinaMain5", rssi: -53, noise: -94, snr: nil, band: .band5GHz, channel: 149, width: .mhz80, countryCode: "CN"),
                Self.observation(id: "au-router", ssid: "ForeignMode", rssi: -44, noise: -93, snr: nil, band: .band5GHz, channel: 100, width: .mhz80, countryCode: "AU")
            ]
        )

        let analysis = SnapshotAnalyzer().analyze(snapshot: snapshot)

        #expect(analysis.regionResolution.usesConservativeChinaFallback)
        #expect(analysis.regionResolution.mismatchCountryCodes == ["AU"])
        #expect(analysis.warnings.contains {
            $0.id == "analysis-country-mode-hint-mismatch" && $0.detail.contains("Australia")
        })
    }
}

private extension WiFiAnalysisTests {
    static func snapshot(
        capturedAt: Date = Date(timeIntervalSince1970: 1),
        observations: [NetworkObservation]
    ) -> ScanSnapshot {
        ScanSnapshot(
            capturedAt: capturedAt,
            interfaceName: "en0",
            capabilities: capabilityReport,
            observations: observations,
            warnings: []
        )
    }

    static func observation(
        id: String,
        ssid: String,
        rssi: Int?,
        noise: Int?,
        snr: Int?,
        band: WiFiBand,
        channel: Int,
        width: WiFiChannelWidth,
        countryCode: String = "CN"
    ) -> NetworkObservation {
        NetworkObservation(
            id: id,
            ssid: ssid,
            bssid: "\(id)-bssid",
            rssi: rssi,
            noise: noise,
            snr: snr,
            band: band,
            primaryChannel: channel,
            channelWidth: width,
            countryCode: countryCode,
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

    static let denseApartmentObservations = [
        observation(id: "apt-1", ssid: "Apartment-1", rssi: -43, noise: -91, snr: nil, band: .band2GHz, channel: 1, width: .mhz20, countryCode: "US"),
        observation(id: "apt-2", ssid: "Apartment-2", rssi: -46, noise: -91, snr: nil, band: .band2GHz, channel: 2, width: .mhz20, countryCode: "US"),
        observation(id: "apt-3", ssid: "Apartment-3", rssi: -47, noise: -90, snr: nil, band: .band2GHz, channel: 3, width: .mhz20, countryCode: "US"),
        observation(id: "apt-4", ssid: "Apartment-4", rssi: -50, noise: -90, snr: nil, band: .band2GHz, channel: 4, width: .mhz20, countryCode: "US"),
        observation(id: "apt-5", ssid: "Apartment-5", rssi: -49, noise: -90, snr: nil, band: .band2GHz, channel: 6, width: .mhz40, countryCode: "US"),
        observation(id: "apt-6", ssid: "Apartment-6", rssi: -52, noise: -91, snr: nil, band: .band2GHz, channel: 7, width: .mhz20, countryCode: "US"),
        observation(id: "apt-7", ssid: "Apartment-7", rssi: -51, noise: -92, snr: nil, band: .band2GHz, channel: 9, width: .mhz20, countryCode: "US"),
        observation(id: "apt-8", ssid: "Apartment-8", rssi: -53, noise: -91, snr: nil, band: .band2GHz, channel: 10, width: .mhz20, countryCode: "US"),
        observation(id: "apt-9", ssid: "Apartment-9", rssi: -61, noise: -92, snr: nil, band: .band2GHz, channel: 11, width: .mhz20, countryCode: "US"),
        observation(id: "apt-10", ssid: "Apartment-10", rssi: -63, noise: -93, snr: nil, band: .band5GHz, channel: 149, width: .mhz80, countryCode: "US")
    ]
}
