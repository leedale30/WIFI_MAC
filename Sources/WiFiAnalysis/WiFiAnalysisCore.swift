import Foundation
import WiFiDomain

public struct SnapshotAnalysisSummary: Codable, Sendable, Hashable {
    public let networkCount: Int
    public let strongestRSSI: Int?
    public let stabilityScore: Double
    public let confidence: Double
    public let confidenceLevel: ConfidenceLevel
    public let regionResolution: RegionResolution
    public let observationMetrics: [ObservationMetrics]
    public let channelAssessments: [ChannelAssessment]
    public let warnings: [AnalyzerWarning]
    public let merlinEvidence: [MerlinEvidence]
    public let recommendations: [Recommendation]

    public init(
        networkCount: Int,
        strongestRSSI: Int?,
        stabilityScore: Double,
        confidence: Double,
        confidenceLevel: ConfidenceLevel,
        regionResolution: RegionResolution,
        observationMetrics: [ObservationMetrics],
        channelAssessments: [ChannelAssessment],
        warnings: [AnalyzerWarning],
        merlinEvidence: [MerlinEvidence],
        recommendations: [Recommendation]
    ) {
        self.networkCount = networkCount
        self.strongestRSSI = strongestRSSI
        self.stabilityScore = stabilityScore
        self.confidence = confidence
        self.confidenceLevel = confidenceLevel
        self.regionResolution = regionResolution
        self.observationMetrics = observationMetrics
        self.channelAssessments = channelAssessments
        self.warnings = warnings
        self.merlinEvidence = merlinEvidence
        self.recommendations = recommendations
    }
}

public struct SnapshotAnalyzer {
    public init() {}

    public func summarize(snapshot: ScanSnapshot) -> SnapshotAnalysisSummary {
        analyze(snapshot: snapshot)
    }

    public func analyze(
        snapshot: ScanSnapshot,
        history: [ScanSnapshot] = []
    ) -> SnapshotAnalysisSummary {
        let recentHistory = Array(history.suffix(3))
        let strongestRSSI = snapshot.observations.compactMap(\.rssi).max()
        let regionResolution = Self.resolveRegion(for: snapshot)
        let stabilityScore = Self.rounded(Self.deriveStabilityScore(current: snapshot, history: recentHistory))
        let observationMetrics = snapshot.observations.map {
            Self.makeObservationMetrics(for: $0, observations: snapshot.observations, stabilityScore: stabilityScore)
        }
        let hasUsableChannelMeasurements = Self.hasUsableChannelMeasurements(snapshot)
        let channelAssessments = hasUsableChannelMeasurements
            ? Self.makeChannelAssessments(
                for: snapshot,
                regionResolution: regionResolution,
                history: recentHistory,
                stabilityScore: stabilityScore,
                observationMetrics: observationMetrics
            )
            : []
        let confidence = Self.rounded(
            Self.deriveConfidence(
                snapshot: snapshot,
                regionResolution: regionResolution,
                history: recentHistory,
                stabilityScore: stabilityScore
            )
        )
        let confidenceLevel = Self.confidenceLevel(for: confidence)
        let analysisWarnings = Self.makeWarnings(
            snapshot: snapshot,
            regionResolution: regionResolution,
            stabilityScore: stabilityScore,
            confidence: confidence,
            confidenceLevel: confidenceLevel,
            channelAssessments: channelAssessments,
            historyCount: recentHistory.count
        )
        let merlinHeuristics = MerlinHeuristicAnalyzer().analyze(snapshot: snapshot)
        let warnings = Self.mergeWarnings(snapshot.warnings + analysisWarnings + merlinHeuristics.warnings)
        let merlinEvidence = Self.mergeMerlinEvidence(snapshot.merlinEvidence + merlinHeuristics.evidence)
        let recommendations = Self.makeRecommendations(
            from: channelAssessments,
            confidence: confidence,
            regionResolution: regionResolution
        )

        return SnapshotAnalysisSummary(
            networkCount: snapshot.observations.count,
            strongestRSSI: strongestRSSI,
            stabilityScore: stabilityScore,
            confidence: confidence,
            confidenceLevel: confidenceLevel,
            regionResolution: regionResolution,
            observationMetrics: observationMetrics,
            channelAssessments: channelAssessments,
            warnings: warnings,
            merlinEvidence: merlinEvidence,
            recommendations: recommendations
        )
    }
}

private extension SnapshotAnalyzer {
    static let preferred24GHzChannels = [1, 6, 11]
    static let nonDFSCandidates5GHz = [36, 40, 44, 48, 149, 153, 157, 161]
    static let dfsCandidates5GHz = [52, 56, 60, 64, 100, 104, 108, 112, 116, 120, 124, 128, 132, 136, 140, 144]
    static let chinaPreferred24GHzChannels = [1, 6, 11]
    static let chinaCompatibility24GHzChannels = [13]
    static let chinaPreferred5GHzChannels = [149, 153, 157, 161]
    static let chinaSecondary5GHzChannels = [36, 40, 44, 48]
    static let chinaDFS5GHzChannels = [52, 56, 60, 64]
    static let chinaLimited5GHzChannels = [165]

    static func makeObservationMetrics(
        for observation: NetworkObservation,
        observations: [NetworkObservation],
        stabilityScore: Double
    ) -> ObservationMetrics {
        let derivedSNR = observation.snr ?? {
            guard let rssi = observation.rssi, let noise = observation.noise else {
                return nil
            }
            return rssi - noise
        }()

        let rssiScore = observation.rssi.map(scoreRSSI(_:))
        let noiseScore = observation.noise.map(scoreNoise(_:))
        let snrScore = derivedSNR.map(scoreSNR(_:))
        let overlapPressure = rounded(
            deriveOverlapPressure(
                candidateChannel: observation.primaryChannel,
                band: observation.band,
                observations: observations.filter { $0.id != observation.id }
            )
        )

        let qualityComponents = [rssiScore, noiseScore, snrScore].compactMap { $0 }
        let cleanliness = clamp01(1 - (overlapPressure / 2.6))
        let compositeScore = rounded(
            clamp01(
                (qualityComponents.average ?? 0.35) * 0.75 +
                cleanliness * 0.10 +
                stabilityScore * 0.15
            )
        )

        return ObservationMetrics(
            observationID: observation.id,
            band: observation.band,
            primaryChannel: observation.primaryChannel,
            derivedSNR: derivedSNR,
            rssiScore: rssiScore.map { rounded($0) },
            noiseScore: noiseScore.map { rounded($0) },
            snrScore: snrScore.map { rounded($0) },
            overlapPressure: overlapPressure,
            stabilityScore: stabilityScore,
            compositeScore: compositeScore
        )
    }

    static func hasUsableChannelMeasurements(_ snapshot: ScanSnapshot) -> Bool {
        snapshot.observations.contains { observation in
            observation.band != nil &&
            observation.primaryChannel != nil &&
            observation.rssi != nil
        }
    }

    static func makeChannelAssessments(
        for snapshot: ScanSnapshot,
        regionResolution: RegionResolution,
        history: [ScanSnapshot],
        stabilityScore: Double,
        observationMetrics: [ObservationMetrics]
    ) -> [ChannelAssessment] {
        let averageObservationQuality = observationMetrics
            .filter { $0.band == .band2GHz || $0.band == .band5GHz }
            .map(\.compositeScore)
            .average ?? 0.5
        let has40MHzIn24GHz = snapshot.observations.contains {
            $0.band == .band2GHz && ($0.channelWidth == .mhz40 || $0.channelWidth == .mhz80 || $0.channelWidth == .mhz160)
        }

        let bandsToScore = Set(snapshot.observations.compactMap(\.band)).union([.band2GHz, .band5GHz])
        let candidateBands = bandsToScore.filter { $0 == .band2GHz || $0 == .band5GHz }.sorted { $0.rawValue < $1.rawValue }

        return candidateBands.flatMap { band in
            let bestPreferred24GHzCleanliness = if band == .band2GHz && (regionResolution.appliesChinaPolicy || regionResolution.usesConservativeChinaFallback) {
                chinaPreferred24GHzChannels.map { preferredChannel in
                    clamp01(
                        1 - (
                            deriveOverlapPressure(
                                candidateChannel: preferredChannel,
                                band: band,
                                observations: snapshot.observations
                            ) / pressureNormalizer(for: band)
                        )
                    )
                }
                .max() ?? 0.0
            } else {
                0.0
            }

            return candidateChannels(for: band, regionResolution: regionResolution).map { candidate in
                let overlapPressure = deriveOverlapPressure(
                    candidateChannel: candidate,
                    band: band,
                    observations: snapshot.observations
                )
                let interferers = snapshot.observations.filter {
                    overlaps(candidateChannel: candidate, band: band, observation: $0) > 0.15
                }
                let dfsPenalty = isDFS(channel: candidate) ? deriveDFSPenalty(snapshot: snapshot) : 0
                let widthPenalty = band == .band2GHz && has40MHzIn24GHz ? 0.08 : 0
                let baseCleanliness = clamp01(1 - (overlapPressure / pressureNormalizer(for: band)))
                let channel13Penalty = chinaCompatibilityPenalty(
                    band: band,
                    channel: candidate,
                    baseCleanliness: baseCleanliness,
                    bestPreferred24GHzCleanliness: bestPreferred24GHzCleanliness,
                    regionResolution: regionResolution
                )
                let preferenceBonus = preferenceBonus(
                    for: band,
                    channel: candidate,
                    regionResolution: regionResolution
                )
                let score = clamp01(
                    baseCleanliness * 0.58 +
                    stabilityScore * 0.22 +
                    averageObservationQuality * 0.10 +
                    preferenceBonus -
                    channel13Penalty -
                    dfsPenalty -
                    widthPenalty
                )
                let reasons = makeReasons(
                    band: band,
                    channel: candidate,
                    regionResolution: regionResolution,
                    overlapPressure: overlapPressure,
                    interfererCount: interferers.count,
                    stabilityScore: stabilityScore,
                    has40MHzIn24GHz: has40MHzIn24GHz
                )

                return ChannelAssessment(
                    band: band,
                    channel: candidate,
                    recommendedWidth: recommendedWidth(for: band, channel: candidate),
                    score: rounded(score * 100, places: 1),
                    overlapPressure: rounded(overlapPressure),
                    interfererCount: interferers.count,
                    isDFS: isDFS(channel: candidate),
                    reasons: reasons
                )
            }
        }
        .sorted { lhs, rhs in
            if lhs.score == rhs.score {
                return lhs.channel < rhs.channel
            }
            return lhs.score > rhs.score
        }
    }

    static func makeRecommendations(
        from assessments: [ChannelAssessment],
        confidence: Double,
        regionResolution: RegionResolution
    ) -> [Recommendation] {
        assessments.prefix(6).map { assessment in
            let recommendationConfidence = rounded(
                clamp01(
                    confidence -
                    (assessment.isDFS ? 0.12 : 0) -
                    (regionResolution.usesConservativeChinaFallback ? 0.08 : 0) +
                    (assessment.score >= 85 ? 0.05 : 0)
                )
            )
            let confidenceLevel = confidenceLevel(for: recommendationConfidence)
            let title = "Prefer \(assessment.band.rawValue) channel \(assessment.channel) (\(assessment.recommendedWidth.rawValue))"

            return Recommendation(
                kind: .channel,
                title: title,
                band: assessment.band,
                channel: assessment.channel,
                channelWidth: assessment.recommendedWidth,
                score: assessment.score,
                confidence: recommendationConfidence,
                confidenceLevel: confidenceLevel,
                reasons: recommendationReasons(
                    for: assessment,
                    regionResolution: regionResolution
                )
            )
        }
    }

    static func makeWarnings(
        snapshot: ScanSnapshot,
        regionResolution: RegionResolution,
        stabilityScore: Double,
        confidence: Double,
        confidenceLevel: ConfidenceLevel,
        channelAssessments: [ChannelAssessment],
        historyCount: Int
    ) -> [AnalyzerWarning] {
        var warnings: [AnalyzerWarning] = []

        let overlapping24GHz = snapshot.observations.filter {
            $0.band == .band2GHz &&
            ($0.primaryChannel.map { !preferred24GHzChannels.contains($0) } ?? false) &&
            interfererStrength(from: $0.rssi) >= 0.55
        }
        if !overlapping24GHz.isEmpty {
            let channels = overlapping24GHz.compactMap(\.primaryChannel).uniquedSorted()
            warnings.append(
                AnalyzerWarning(
                    id: "analysis-overlapping-channels",
                    severity: .warning,
                    category: .analysis,
                    summary: "Overlapping 2.4 GHz channels are increasing adjacent-channel contention.",
                    detail: "Strong neighboring BSSIDs were observed on overlapping 2.4 GHz channels \(channels.map(String.init).joined(separator: ", ")), which penalizes nearby channel recommendations beyond normal co-channel reuse.",
                    affectedChannels: channels,
                    evidence: overlapping24GHz.map(channelEvidence(for:))
                )
            )
        }

        let wide24GHz = snapshot.observations.filter {
            $0.band == .band2GHz && ($0.channelWidth == .mhz40 || $0.channelWidth == .mhz80 || $0.channelWidth == .mhz160)
        }
        if !wide24GHz.isEmpty {
            warnings.append(
                AnalyzerWarning(
                    id: "analysis-40mhz-interference",
                    severity: .warning,
                    category: .analysis,
                    summary: "40 MHz operation in 2.4 GHz is likely widening interference.",
                    detail: "At least one 2.4 GHz network is advertising channel bonding above 20 MHz. Recommendations prefer 20 MHz in 2.4 GHz to reduce adjacent-channel spillover.",
                    affectedChannels: wide24GHz.compactMap(\.primaryChannel).uniquedSorted(),
                    evidence: wide24GHz.map(channelEvidence(for:))
                )
            )
        }

        let dfsObservations = snapshot.observations.filter { observation in
            guard observation.band == .band5GHz, let channel = observation.primaryChannel else {
                return false
            }
            return isDFS(channel: channel)
        }
        let congestedDFS = dfsObservations.filter { interfererStrength(from: $0.rssi) >= 0.45 }
        let dfsRecommendationPressure = channelAssessments
            .filter(\.isDFS)
            .map(\.overlapPressure)
            .average ?? 0
        if congestedDFS.count >= 2 || dfsRecommendationPressure >= 1.15 {
            warnings.append(
                AnalyzerWarning(
                    id: "analysis-dfs-congestion",
                    severity: .warning,
                    category: .analysis,
                    summary: "DFS channels look busy or risky in the current 5 GHz environment.",
                    detail: "Observed DFS activity is heavy enough that non-DFS 5 GHz channels are ranked ahead by default unless DFS is materially cleaner.",
                    affectedChannels: congestedDFS.compactMap(\.primaryChannel).uniquedSorted(),
                    evidence: congestedDFS.map(channelEvidence(for:))
                )
            )
        }

        if regionResolution.usesConservativeChinaFallback {
            warnings.append(
                AnalyzerWarning(
                    id: "analysis-region-hint-only",
                    severity: .info,
                    category: .analysis,
                    summary: "China-oriented guidance is hint-only because no physical region was explicitly selected.",
                    detail: "Nearby router country codes suggest a China deployment, but this snapshot does not include an explicit user-selected physical region. Recommendations therefore use a conservative China-oriented compatibility profile and must not be treated as a legality determination.",
                    evidence: regionResolutionEvidence(regionResolution)
                )
            )
        }

        if regionResolution.appliesChinaPolicy, !regionResolution.mismatchCountryCodes.isEmpty {
            let mismatchLabels = regionResolution.mismatchCountryCodes.map(countryDisplayName(for:))
            warnings.append(
                AnalyzerWarning(
                    id: "analysis-country-mode-mismatch",
                    severity: .warning,
                    category: .analysis,
                    summary: "Observed router country mode conflicts with the selected China physical region.",
                    detail: "The physical region is explicitly set to China, but one or more routers advertise \(mismatchLabels.joined(separator: ", ")) mode. Rankings keep China legality first because foreign country mode can create compliance, stability, and client-compatibility issues.",
                    affectedChannels: snapshot.observations.compactMap(\.primaryChannel).uniquedSorted(),
                    evidence: regionResolutionEvidence(regionResolution)
                )
            )
        }
        if regionResolution.usesConservativeChinaFallback, !regionResolution.mismatchCountryCodes.isEmpty {
            let mismatchLabels = regionResolution.mismatchCountryCodes.map(countryDisplayName(for:))
            warnings.append(
                AnalyzerWarning(
                    id: "analysis-country-mode-hint-mismatch",
                    severity: .info,
                    category: .analysis,
                    summary: "Observed router country mode conflicts with China-oriented environment hints.",
                    detail: "Nearby router country codes suggest China, but one or more routers advertise \(mismatchLabels.joined(separator: ", ")) mode. Treat this as a topology or configuration hint only and verify the physical deployment region directly before making compliance decisions.",
                    affectedChannels: snapshot.observations.compactMap(\.primaryChannel).uniquedSorted(),
                    evidence: regionResolutionEvidence(regionResolution)
                )
            )
        }

        let illegalUnderChinaPolicy = regionResolution.appliesChinaPolicy ? snapshot.observations.filter { observation in
            guard let band = observation.band, let channel = observation.primaryChannel else {
                return false
            }
            return !chinaLegalChannels(for: band).contains(channel)
        } : []
        if !illegalUnderChinaPolicy.isEmpty {
            warnings.append(
                AnalyzerWarning(
                    id: "analysis-china-illegal-channels-observed",
                    severity: .warning,
                    category: .analysis,
                    summary: "Some observed channels fall outside the China-safe legal set.",
                    detail: "At least one observed network is operating on a channel that the analyzer does not treat as China-safe. Recommendations exclude those channels even if they look clean.",
                    affectedChannels: illegalUnderChinaPolicy.compactMap(\.primaryChannel).uniquedSorted(),
                    evidence: illegalUnderChinaPolicy.map(channelEvidence(for:))
                )
            )
        }

        let observed6GHzChannels = snapshot.observations
            .filter { $0.band == .band6GHz }
            .compactMap(\.primaryChannel)
            .uniquedSorted()
        if !observed6GHzChannels.isEmpty {
            warnings.append(
                AnalyzerWarning(
                    id: "analysis-6ghz-partial-support",
                    severity: .info,
                    category: .analysis,
                    summary: "6 GHz networks were observed, but ranked 6 GHz planning is out of scope for this build.",
                    detail: "The snapshot records 6 GHz observations when macOS exposes enough channel clues, but ranked 6 GHz recommendations stay disabled because the current capture paths do not reliably expose the full frequency and PSC context needed for correct planning.",
                    affectedChannels: observed6GHzChannels,
                    evidence: observed6GHzChannels.map { "6ghz-channel=\($0)" }
                )
            )
        }

        if confidenceLevel == .low {
            let missingMetricCount = snapshot.observations.reduce(into: 0) { partialResult, observation in
                if observation.noise == nil || (observation.snr == nil && (observation.rssi == nil || observation.noise == nil)) {
                    partialResult += 1
                }
            }

            warnings.append(
                AnalyzerWarning(
                    id: "analysis-low-confidence",
                    severity: .info,
                    category: .analysis,
                    summary: "Recommendation confidence is limited.",
                    detail: "Confidence is \(Int(confidence * 100))% with a stability score of \(Int(stabilityScore * 100))%. The analyzer currently has \(historyCount + 1) scan(s) and \(missingMetricCount) observation(s) missing noise or SNR support.",
                    evidence: [
                        "scan-count=\(historyCount + 1)",
                        "stability-score=\(rounded(stabilityScore))",
                        "confidence=\(rounded(confidence))"
                    ]
                )
            )
        }

        return warnings
    }

    static func deriveStabilityScore(current: ScanSnapshot, history: [ScanSnapshot]) -> Double {
        guard !history.isEmpty else {
            return 0.35
        }

        let currentOccupancy = occupancyMap(for: current)
        let occupancyDrift = history.map { snapshot -> Double in
            let historicalOccupancy = occupancyMap(for: snapshot)
            let keys = Set(currentOccupancy.keys).union(historicalOccupancy.keys)
            guard !keys.isEmpty else {
                return 0
            }

            let perChannelDrift = keys.map { key in
                let currentValue = currentOccupancy[key] ?? 0
                let historicalValue = historicalOccupancy[key] ?? 0
                let divisor = Swift.max(Swift.max(currentValue, historicalValue), 1)
                return abs(currentValue - historicalValue) / divisor
            }

            return perChannelDrift.average ?? 1
        }

        let averageHistoricalCount = history.map { Double($0.observations.count) }.average ?? 0
        let countDivisor = Swift.max(Swift.max(Double(current.observations.count), averageHistoricalCount), 1)
        let countDrift = abs(Double(current.observations.count) - averageHistoricalCount) / countDivisor
        let occupancyConsistency = clamp01(1 - (occupancyDrift.average ?? 1))
        let sampleBonus = min(Double(history.count + 1) / 3, 1)

        return clamp01(
            occupancyConsistency * 0.65 +
            (1 - countDrift) * 0.20 +
            sampleBonus * 0.15
        )
    }

    static func deriveConfidence(
        snapshot: ScanSnapshot,
        regionResolution: RegionResolution,
        history: [ScanSnapshot],
        stabilityScore: Double
    ) -> Double {
        let totalScans = history.count + 1
        let sampleScore = min(Double(totalScans) / 3, 1)
        let completeObservations = snapshot.observations.filter {
            $0.primaryChannel != nil && ($0.snr != nil || ($0.rssi != nil && $0.noise != nil))
        }
        let completenessScore = snapshot.observations.isEmpty ? 0 : Double(completeObservations.count) / Double(snapshot.observations.count)
        let warningPenalty = snapshot.observations.contains { $0.channelWidth == nil } ? 0.08 : 0
        let regionPenalty = regionResolution.usesConservativeChinaFallback ? 0.08 : 0

        let confidence = clamp01(
            stabilityScore * 0.42 +
            completenessScore * 0.33 +
            sampleScore * 0.25 -
            warningPenalty -
            regionPenalty
        )

        switch totalScans {
        case ...1:
            return min(confidence, 0.45)
        case 2:
            return min(confidence, 0.65)
        default:
            return confidence
        }
    }

    static func deriveOverlapPressure(
        candidateChannel: Int?,
        band: WiFiBand?,
        observations: [NetworkObservation]
    ) -> Double {
        guard let candidateChannel, let band else {
            return 0
        }

        return observations.reduce(0) { partialResult, observation in
            partialResult +
            overlaps(candidateChannel: candidateChannel, band: band, observation: observation) *
            interfererStrength(from: observation.rssi)
        }
    }

    static func overlaps(
        candidateChannel: Int,
        band: WiFiBand,
        observation: NetworkObservation
    ) -> Double {
        guard observation.band == band, let observedChannel = observation.primaryChannel else {
            return 0
        }

        let delta = abs(candidateChannel - observedChannel)
        let widthMultiplier = widthMultiplier(for: observation.channelWidth, band: band)

        switch band {
        case .band2GHz:
            switch delta {
            case 0:
                return 1.0 * widthMultiplier
            case 1:
                return 0.8 * widthMultiplier
            case 2:
                return 0.55 * widthMultiplier
            case 3:
                return 0.3 * widthMultiplier
            case 4:
                return 0.12 * widthMultiplier
            default:
                return 0
            }

        case .band5GHz, .band6GHz:
            switch delta {
            case 0:
                return 1.0 * widthMultiplier
            case 1...4:
                return 0.45 * widthMultiplier
            case 5...8:
                return 0.20 * widthMultiplier
            case 9...12:
                return 0.08 * widthMultiplier
            default:
                return 0
            }

        case .unknown:
            return 0
        }
    }

    static func occupancyMap(for snapshot: ScanSnapshot) -> [String: Double] {
        snapshot.observations.reduce(into: [:]) { partialResult, observation in
            guard let band = observation.band, let channel = observation.primaryChannel else {
                return
            }

            let key = "\(band.rawValue)-\(channel)"
            partialResult[key, default: 0] += interfererStrength(from: observation.rssi)
        }
    }

    static func resolveRegion(for snapshot: ScanSnapshot) -> RegionResolution {
        let observationsWithCountry = snapshot.observations.compactMap { observation -> (String, Double)? in
            guard let countryCode = normalizeCountryCode(observation.countryCode) else {
                return nil
            }
            return (countryCode, interfererStrength(from: observation.rssi))
        }

        guard !observationsWithCountry.isEmpty else {
            return RegionResolution(
                inferredCountryCode: nil,
                confidence: 0.2,
                confidenceLevel: .low,
                observedCountryCodes: [],
                appliesChinaPolicy: false,
                usesConservativeChinaFallback: false,
                mismatchCountryCodes: [],
                notes: ["No router country-code evidence was visible."]
            )
        }

        var weightedCountryCounts: [String: Double] = [:]
        var countryOccurrences: [String: Int] = [:]
        for (countryCode, weight) in observationsWithCountry {
            weightedCountryCounts[countryCode, default: 0] += weight
            countryOccurrences[countryCode, default: 0] += 1
        }

        let totalWeight = weightedCountryCounts.values.reduce(0, +)
        let dominantCountry = weightedCountryCounts.max { lhs, rhs in
            if lhs.value == rhs.value {
                return lhs.key > rhs.key
            }
            return lhs.value < rhs.value
        }?.key

        let chinaWeight = weightedCountryCounts["CN"] ?? 0
        let chinaOccurrenceCount = countryOccurrences["CN"] ?? 0
        let observationCount = observationsWithCountry.count
        let chinaSignalScore = max(
            totalWeight == 0 ? 0 : chinaWeight / totalWeight,
            observationCount == 0 ? 0 : Double(chinaOccurrenceCount) / Double(observationCount)
        )

        let inferredCountryCode = if chinaOccurrenceCount >= 2 && chinaSignalScore >= 0.34 {
            "CN"
        } else {
            dominantCountry
        }

        let confidence = rounded(
            clamp01(
                inferredCountryCode == "CN"
                    ? chinaSignalScore
                    : (inferredCountryCode.flatMap { weightedCountryCounts[$0] }.map { $0 / max(totalWeight, 1) } ?? 0.2)
            )
        )
        let confidenceLevel = confidenceLevel(for: confidence)
        let appliesChinaPolicy = false
        let usesConservativeChinaFallback = inferredCountryCode == "CN"
        let observedCountryCodes = Array(weightedCountryCounts.keys).sorted()
        let mismatchCountryCodes = inferredCountryCode == "CN" ? observedCountryCodes.filter { $0 != "CN" } : []

        var notes: [String] = []
        if usesConservativeChinaFallback {
            notes.append("Nearby router country codes hint at a China deployment, but no explicit physical region was selected. China-oriented guidance stays conservative and must not be treated as a legality claim.")
        } else if let inferredCountryCode {
            notes.append("Nearby router country codes currently resolve more strongly to \(countryDisplayName(for: inferredCountryCode)).")
        }

        return RegionResolution(
            inferredCountryCode: inferredCountryCode,
            confidence: confidence,
            confidenceLevel: confidenceLevel,
            observedCountryCodes: observedCountryCodes,
            appliesChinaPolicy: appliesChinaPolicy,
            usesConservativeChinaFallback: usesConservativeChinaFallback,
            mismatchCountryCodes: mismatchCountryCodes,
            notes: notes
        )
    }

    static func candidateChannels(for band: WiFiBand, regionResolution: RegionResolution) -> [Int] {
        if regionResolution.appliesChinaPolicy || regionResolution.usesConservativeChinaFallback {
            switch band {
            case .band2GHz:
                return regionResolution.appliesChinaPolicy
                    ? chinaPreferred24GHzChannels + chinaCompatibility24GHzChannels
                    : chinaPreferred24GHzChannels
            case .band5GHz:
                return regionResolution.appliesChinaPolicy
                    ? chinaPreferred5GHzChannels + chinaSecondary5GHzChannels + chinaDFS5GHzChannels + chinaLimited5GHzChannels
                    : chinaPreferred5GHzChannels + chinaSecondary5GHzChannels
            case .band6GHz, .unknown:
                return []
            }
        }

        switch band {
        case .band2GHz:
            return preferred24GHzChannels
        case .band5GHz:
            return nonDFSCandidates5GHz + dfsCandidates5GHz
        case .band6GHz, .unknown:
            return []
        }
    }

    static func preferenceBonus(for band: WiFiBand, channel: Int, regionResolution: RegionResolution) -> Double {
        if regionResolution.appliesChinaPolicy || regionResolution.usesConservativeChinaFallback {
            switch band {
            case .band2GHz:
                if chinaPreferred24GHzChannels.contains(channel) {
                    return 0.10
                }
                if chinaCompatibility24GHzChannels.contains(channel) {
                    return -0.05
                }
                return -0.20
            case .band5GHz:
                if chinaPreferred5GHzChannels.contains(channel) {
                    return 0.14
                }
                if chinaSecondary5GHzChannels.contains(channel) {
                    return 0.05
                }
                if chinaLimited5GHzChannels.contains(channel) {
                    return 0.0
                }
                if chinaDFS5GHzChannels.contains(channel) {
                    return regionResolution.usesConservativeChinaFallback ? -0.10 : -0.03
                }
                return -0.20
            case .band6GHz, .unknown:
                return 0
            }
        }

        switch band {
        case .band2GHz:
            return preferred24GHzChannels.contains(channel) ? 0.08 : 0
        case .band5GHz:
            return isDFS(channel: channel) ? 0.01 : 0.05
        case .band6GHz, .unknown:
            return 0
        }
    }

    static func chinaCompatibilityPenalty(
        band: WiFiBand,
        channel: Int,
        baseCleanliness: Double,
        bestPreferred24GHzCleanliness: Double,
        regionResolution: RegionResolution
    ) -> Double {
        guard
            band == .band2GHz,
            channel == 13,
            regionResolution.appliesChinaPolicy || regionResolution.usesConservativeChinaFallback
        else {
            return 0
        }

        return baseCleanliness >= (bestPreferred24GHzCleanliness + 0.08) ? 0 : 0.10
    }

    static func recommendedWidth(for band: WiFiBand, channel: Int) -> WiFiChannelWidth {
        switch band {
        case .band2GHz:
            return .mhz20
        case .band5GHz:
            return channel == 165 ? .mhz20 : .mhz80
        case .band6GHz, .unknown:
            return .unknown
        }
    }

    static func deriveDFSPenalty(snapshot: ScanSnapshot) -> Double {
        let dfsLoad = snapshot.observations
            .filter { observation in
                guard observation.band == .band5GHz, let channel = observation.primaryChannel else {
                    return false
                }
                return isDFS(channel: channel)
            }
            .map { interfererStrength(from: $0.rssi) }
            .reduce(0, +)

        if dfsLoad >= 2.6 {
            return 0.18
        }
        if dfsLoad >= 1.2 {
            return 0.10
        }
        return 0.05
    }

    static func makeReasons(
        band: WiFiBand,
        channel: Int,
        regionResolution: RegionResolution,
        overlapPressure: Double,
        interfererCount: Int,
        stabilityScore: Double,
        has40MHzIn24GHz: Bool
    ) -> [String] {
        var reasons: [String] = []

        if overlapPressure <= 0.55 {
            reasons.append("Low overlap pressure from nearby BSSIDs keeps this channel comparatively clean.")
        } else if overlapPressure <= 1.1 {
            reasons.append("Moderate channel pressure keeps this option usable without being the cleanest choice.")
        } else {
            reasons.append("Higher overlap pressure limits headroom, but this channel still ranks above noisier alternatives.")
        }

        if stabilityScore >= 0.75 {
            reasons.append("Repeated scans show a stable RF environment for this recommendation.")
        } else if stabilityScore >= 0.5 {
            reasons.append("Recent scans are reasonably consistent, so the ranking is directionally useful.")
        } else {
            reasons.append("Sparse or shifting scan history limits certainty, so monitor this channel over additional scans.")
        }

        if regionResolution.appliesChinaPolicy || regionResolution.usesConservativeChinaFallback {
            if band == .band2GHz {
                if chinaCompatibility24GHzChannels.contains(channel) {
                    reasons.append("Channel 13 remains a China-oriented compatibility fallback and only ranks well when it is materially cleaner than 1, 6, or 11.")
                } else if has40MHzIn24GHz {
                    reasons.append("China-oriented compatibility guidance keeps 20 MHz operation on 1, 6, or 11 because bonded channels were observed nearby.")
                } else {
                    reasons.append("China-oriented compatibility guidance prefers channels 1, 6, and 11 for broad client compatibility.")
                }
            } else if chinaPreferred5GHzChannels.contains(channel) {
                reasons.append("China-oriented compatibility guidance prefers upper non-DFS channels 149, 153, 157, and 161 when they are clean.")
            } else if chinaSecondary5GHzChannels.contains(channel) {
                reasons.append("This lower 5 GHz channel is commonly used in China deployments, but it ranks behind the cleaner upper non-DFS set when both are available.")
            } else if chinaLimited5GHzChannels.contains(channel) {
                reasons.append("Channel 165 can be a China-oriented compatibility fallback, but narrower 20 MHz operation limits capacity.")
            } else if isDFS(channel: channel) {
                reasons.append("This DFS channel stays behind non-DFS China-oriented options because radar events can still force a channel move.")
            }
        } else if band == .band2GHz {
            if has40MHzIn24GHz {
                reasons.append("20 MHz is preferred in 2.4 GHz because wider bonded channels were observed nearby.")
            } else {
                reasons.append("Using a non-overlapping 2.4 GHz primary channel helps contain adjacent-channel spillover.")
            }
        } else if isDFS(channel: channel) {
            reasons.append("DFS status keeps this channel as a fallback behind cleaner non-DFS options.")
        } else {
            reasons.append("Non-DFS 5 GHz avoids radar-triggered channel moves while keeping good capacity.")
        }

        if interfererCount == 0 {
            reasons.append("No direct interferers were observed on this candidate during the latest scan.")
        }

        return Array(reasons.prefix(4))
    }

    static func recommendationReasons(
        for assessment: ChannelAssessment,
        regionResolution: RegionResolution
    ) -> [String] {
        var reasons = assessment.reasons

        if regionResolution.usesConservativeChinaFallback {
            reasons.append("Nearby router country codes hint at China, so conservative China-oriented compatibility guidance is favored. This is not a legality claim because no physical region was explicitly selected.")
        } else if regionResolution.appliesChinaPolicy {
            reasons.append("An explicit China physical-region selection is active, so legality is applied before congestion ranking.")
        }

        return Array(reasons.prefix(4))
    }

    static func mergeWarnings(_ warnings: [AnalyzerWarning]) -> [AnalyzerWarning] {
        var seen = Set<String>()
        return warnings.filter { warning in
            seen.insert(warning.id).inserted
        }
    }

    static func mergeMerlinEvidence(_ evidence: [MerlinEvidence]) -> [MerlinEvidence] {
        var seen = Set<String>()
        return evidence.filter { item in
            let key = "\(item.source)|\(item.summary)"
            return seen.insert(key).inserted
        }
    }

    static func confidenceLevel(for confidence: Double) -> ConfidenceLevel {
        switch confidence {
        case 0.75...:
            return .high
        case 0.5...:
            return .medium
        default:
            return .low
        }
    }

    static func scoreRSSI(_ rssi: Int) -> Double {
        clamp01((Double(rssi) + 90) / 40)
    }

    static func scoreNoise(_ noise: Int) -> Double {
        clamp01((abs(Double(noise)) - 70) / 25)
    }

    static func scoreSNR(_ snr: Int) -> Double {
        clamp01(Double(snr) / 40)
    }

    static func interfererStrength(from rssi: Int?) -> Double {
        guard let rssi else {
            return 0.35
        }
        return 0.25 + scoreRSSI(rssi) * 0.75
    }

    static func widthMultiplier(for width: WiFiChannelWidth?, band: WiFiBand) -> Double {
        guard let width else {
            return band == .band2GHz ? 1.05 : 1.10
        }

        switch width {
        case .mhz20:
            return 1.0
        case .mhz40:
            return band == .band2GHz ? 1.45 : 1.15
        case .mhz80:
            return 1.30
        case .mhz160:
            return 1.55
        case .unknown:
            return band == .band2GHz ? 1.05 : 1.10
        }
    }

    static func pressureNormalizer(for band: WiFiBand) -> Double {
        switch band {
        case .band2GHz:
            return 2.6
        case .band5GHz:
            return 2.8
        case .band6GHz, .unknown:
            return 3.0
        }
    }

    static func isDFS(channel: Int) -> Bool {
        (52...144).contains(channel)
    }

    static func chinaLegalChannels(for band: WiFiBand) -> Set<Int> {
        switch band {
        case .band2GHz:
            return Set(chinaPreferred24GHzChannels + chinaCompatibility24GHzChannels)
        case .band5GHz:
            return Set(chinaPreferred5GHzChannels + chinaSecondary5GHzChannels + chinaDFS5GHzChannels + chinaLimited5GHzChannels)
        case .band6GHz, .unknown:
            return []
        }
    }

    static func normalizeCountryCode(_ value: String?) -> String? {
        guard let value else {
            return nil
        }

        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if trimmed.count == 2 {
            return trimmed
        }

        switch trimmed {
        case "CHINA":
            return "CN"
        case "AUSTRALIA":
            return "AU"
        case "UNITED STATES", "USA", "US":
            return "US"
        case "JAPAN":
            return "JP"
        default:
            return nil
        }
    }

    static func countryDisplayName(for code: String) -> String {
        switch code {
        case "CN":
            return "China"
        case "AU":
            return "Australia"
        case "US":
            return "United States"
        case "JP":
            return "Japan"
        default:
            return code
        }
    }

    static func regionResolutionEvidence(_ regionResolution: RegionResolution) -> [String] {
        var evidence = [
            "inferred-country=\(regionResolution.inferredCountryCode ?? "unknown")",
            "region-confidence=\(rounded(regionResolution.confidence))"
        ]

        evidence.append(contentsOf: regionResolution.observedCountryCodes.map { "observed-country=\($0)" })
        evidence.append(contentsOf: regionResolution.mismatchCountryCodes.map { "mismatch-country=\($0)" })
        return evidence
    }

    static func channelEvidence(for observation: NetworkObservation) -> String {
        let name = observation.ssid ?? observation.bssid ?? observation.id
        let channel = observation.primaryChannel.map(String.init) ?? "unknown"
        let rssi = observation.rssi.map(String.init) ?? "unknown"
        return "\(name) channel=\(channel) rssi=\(rssi)"
    }

    static func clamp01(_ value: Double) -> Double {
        min(max(value, 0), 1)
    }

    static func rounded(_ value: Double, places: Int = 3) -> Double {
        let multiplier = pow(10, Double(places))
        return (value * multiplier).rounded() / multiplier
    }
}

private extension Sequence where Element == Double {
    var average: Double? {
        var iterator = makeIterator()
        guard let first = iterator.next() else {
            return nil
        }

        var total = first
        var count = 1.0

        while let next = iterator.next() {
            total += next
            count += 1
        }

        return total / count
    }
}

private extension Sequence where Element == Int {
    func uniquedSorted() -> [Int] {
        Array(Set(self)).sorted()
    }
}
