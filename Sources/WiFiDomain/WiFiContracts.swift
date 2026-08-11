import Foundation

public enum AcquisitionBackendKind: String, Codable, Sendable, CaseIterable {
    case airport
    case coreWLAN
    case diagnostics
}

public enum CapabilityState: String, Codable, Sendable {
    case available
    case unavailable
    case optional
}

public enum WiFiBand: String, Codable, Sendable, CaseIterable {
    case band2GHz = "2.4GHz"
    case band5GHz = "5GHz"
    case band6GHz = "6GHz"
    case unknown
}

public enum WiFiChannelWidth: String, Codable, Sendable {
    case mhz20 = "20MHz"
    case mhz40 = "40MHz"
    case mhz80 = "80MHz"
    case mhz160 = "160MHz"
    case unknown
}

public enum WarningSeverity: String, Codable, Sendable {
    case info
    case warning
    case error
}

public enum WarningCategory: String, Codable, Sendable {
    case capability
    case acquisition
    case permissions
    case diagnostics
    case analysis
}

public enum RecommendationKind: String, Codable, Sendable {
    case channel
    case summary
}

public enum ConfidenceLevel: String, Codable, Sendable {
    case low
    case medium
    case high
}

public struct RegionResolution: Codable, Sendable, Hashable {
    public let inferredCountryCode: String?
    public let confidence: Double
    public let confidenceLevel: ConfidenceLevel
    public let observedCountryCodes: [String]
    public let appliesChinaPolicy: Bool
    public let usesConservativeChinaFallback: Bool
    public let mismatchCountryCodes: [String]
    public let notes: [String]

    public init(
        inferredCountryCode: String?,
        confidence: Double,
        confidenceLevel: ConfidenceLevel,
        observedCountryCodes: [String],
        appliesChinaPolicy: Bool,
        usesConservativeChinaFallback: Bool,
        mismatchCountryCodes: [String],
        notes: [String]
    ) {
        self.inferredCountryCode = inferredCountryCode
        self.confidence = confidence
        self.confidenceLevel = confidenceLevel
        self.observedCountryCodes = observedCountryCodes
        self.appliesChinaPolicy = appliesChinaPolicy
        self.usesConservativeChinaFallback = usesConservativeChinaFallback
        self.mismatchCountryCodes = mismatchCountryCodes
        self.notes = notes
    }
}

public enum MissingValueReason: String, Codable, Sendable {
    case redacted
    case unavailable
    case notReported
    case backendUnavailable
    case permissionDenied
}

public enum WiFiFieldName: String, Codable, Sendable {
    case ssid
    case bssid
    case noise
    case snr
    case band
    case primaryChannel
    case channelWidth
    case countryCode
    case security
}

public struct CapabilityDetail: Codable, Sendable, Hashable {
    public let name: String
    public let state: CapabilityState
    public let isPreferred: Bool
    public let path: String?
    public let detail: String

    public init(
        name: String,
        state: CapabilityState,
        isPreferred: Bool = false,
        path: String? = nil,
        detail: String
    ) {
        self.name = name
        self.state = state
        self.isPreferred = isPreferred
        self.path = path
        self.detail = detail
    }
}

public struct CapabilityReport: Codable, Sendable, Hashable {
    public let airport: CapabilityDetail
    public let coreWLAN: CapabilityDetail
    public let diagnostics: [CapabilityDetail]
    public let recommendedBackend: AcquisitionBackendKind?

    public init(
        airport: CapabilityDetail,
        coreWLAN: CapabilityDetail,
        diagnostics: [CapabilityDetail],
        recommendedBackend: AcquisitionBackendKind?
    ) {
        self.airport = airport
        self.coreWLAN = coreWLAN
        self.diagnostics = diagnostics
        self.recommendedBackend = recommendedBackend
    }
}

public struct AnalyzerWarning: Codable, Sendable, Hashable {
    public let id: String
    public let severity: WarningSeverity
    public let category: WarningCategory
    public let summary: String
    public let detail: String
    public let affectedChannels: [Int]
    public let evidence: [String]

    public init(
        id: String,
        severity: WarningSeverity,
        category: WarningCategory,
        summary: String,
        detail: String,
        affectedChannels: [Int] = [],
        evidence: [String] = []
    ) {
        self.id = id
        self.severity = severity
        self.category = category
        self.summary = summary
        self.detail = detail
        self.affectedChannels = affectedChannels
        self.evidence = evidence
    }
}

public struct MerlinEvidence: Codable, Sendable, Hashable {
    public let kind: MerlinEvidenceKind
    public let summary: String
    public let confidence: Double
    public let source: String

    public init(kind: MerlinEvidenceKind, summary: String, confidence: Double, source: String) {
        self.kind = kind
        self.summary = summary
        self.confidence = confidence
        self.source = source
    }
}

public enum MerlinEvidenceKind: String, Codable, Sendable, Hashable {
    case confirmedMerlin
    case vendorHint
    case topologyHint
}

public enum SameLANFingerprintKind: String, Codable, Sendable, Hashable {
    case httpHeader
    case httpTitle
    case upnpModel
    case hostname
    case dnsService
    case other
}

public struct SameLANFingerprintEvidence: Codable, Sendable, Hashable {
    public let kind: SameLANFingerprintKind
    public let value: String
    public let source: String
    public let detail: String

    public init(
        kind: SameLANFingerprintKind,
        value: String,
        source: String,
        detail: String
    ) {
        self.kind = kind
        self.value = value
        self.source = source
        self.detail = detail
    }
}

public struct Recommendation: Codable, Sendable, Hashable {
    public let kind: RecommendationKind
    public let title: String
    public let band: WiFiBand?
    public let channel: Int?
    public let channelWidth: WiFiChannelWidth?
    public let score: Double?
    public let confidence: Double
    public let confidenceLevel: ConfidenceLevel
    public let reasons: [String]

    public init(
        kind: RecommendationKind = .summary,
        title: String,
        band: WiFiBand? = nil,
        channel: Int? = nil,
        channelWidth: WiFiChannelWidth? = nil,
        score: Double? = nil,
        confidence: Double,
        confidenceLevel: ConfidenceLevel,
        reasons: [String]
    ) {
        self.kind = kind
        self.title = title
        self.band = band
        self.channel = channel
        self.channelWidth = channelWidth
        self.score = score
        self.confidence = confidence
        self.confidenceLevel = confidenceLevel
        self.reasons = reasons
    }
}

public struct ObservationMetrics: Codable, Sendable, Hashable {
    public let observationID: String
    public let band: WiFiBand?
    public let primaryChannel: Int?
    public let derivedSNR: Int?
    public let rssiScore: Double?
    public let noiseScore: Double?
    public let snrScore: Double?
    public let overlapPressure: Double
    public let stabilityScore: Double
    public let compositeScore: Double

    public init(
        observationID: String,
        band: WiFiBand?,
        primaryChannel: Int?,
        derivedSNR: Int?,
        rssiScore: Double?,
        noiseScore: Double?,
        snrScore: Double?,
        overlapPressure: Double,
        stabilityScore: Double,
        compositeScore: Double
    ) {
        self.observationID = observationID
        self.band = band
        self.primaryChannel = primaryChannel
        self.derivedSNR = derivedSNR
        self.rssiScore = rssiScore
        self.noiseScore = noiseScore
        self.snrScore = snrScore
        self.overlapPressure = overlapPressure
        self.stabilityScore = stabilityScore
        self.compositeScore = compositeScore
    }
}

public struct ChannelAssessment: Codable, Sendable, Hashable {
    public let band: WiFiBand
    public let channel: Int
    public let recommendedWidth: WiFiChannelWidth
    public let score: Double
    public let overlapPressure: Double
    public let interfererCount: Int
    public let isDFS: Bool
    public let reasons: [String]

    public init(
        band: WiFiBand,
        channel: Int,
        recommendedWidth: WiFiChannelWidth,
        score: Double,
        overlapPressure: Double,
        interfererCount: Int,
        isDFS: Bool,
        reasons: [String]
    ) {
        self.band = band
        self.channel = channel
        self.recommendedWidth = recommendedWidth
        self.score = score
        self.overlapPressure = overlapPressure
        self.interfererCount = interfererCount
        self.isDFS = isDFS
        self.reasons = reasons
    }
}

public struct ExportContract: Codable, Sendable, Hashable {
    public let format: String
    public let includesProvenance: Bool
    public let includesWarnings: Bool

    public init(format: String, includesProvenance: Bool, includesWarnings: Bool) {
        self.format = format
        self.includesProvenance = includesProvenance
        self.includesWarnings = includesWarnings
    }
}

public struct SourceProvenance: Codable, Sendable, Hashable {
    public let backend: AcquisitionBackendKind
    public let detail: String

    public init(backend: AcquisitionBackendKind, detail: String) {
        self.backend = backend
        self.detail = detail
    }
}

public struct MissingField: Codable, Sendable, Hashable {
    public let field: WiFiFieldName
    public let reason: MissingValueReason
    public let detail: String

    public init(field: WiFiFieldName, reason: MissingValueReason, detail: String) {
        self.field = field
        self.reason = reason
        self.detail = detail
    }
}

public struct NetworkObservation: Codable, Sendable, Hashable, Identifiable {
    public let id: String
    public let ssid: String?
    public let bssid: String?
    public let rssi: Int?
    public let noise: Int?
    public let snr: Int?
    public let band: WiFiBand?
    public let primaryChannel: Int?
    public let channelWidth: WiFiChannelWidth?
    public let countryCode: String?
    public let security: String?
    public let isHTEnabled: Bool?
    public let source: SourceProvenance
    public let missingFields: [MissingField]

    public init(
        id: String,
        ssid: String?,
        bssid: String?,
        rssi: Int?,
        noise: Int?,
        snr: Int?,
        band: WiFiBand?,
        primaryChannel: Int?,
        channelWidth: WiFiChannelWidth?,
        countryCode: String?,
        security: String?,
        isHTEnabled: Bool?,
        source: SourceProvenance,
        missingFields: [MissingField]
    ) {
        self.id = id
        self.ssid = ssid
        self.bssid = bssid
        self.rssi = rssi
        self.noise = noise
        self.snr = snr
        self.band = band
        self.primaryChannel = primaryChannel
        self.channelWidth = channelWidth
        self.countryCode = countryCode
        self.security = security
        self.isHTEnabled = isHTEnabled
        self.source = source
        self.missingFields = missingFields
    }
}

public struct ScanSnapshot: Codable, Sendable, Hashable {
    public let capturedAt: Date
    public let interfaceName: String?
    public let capabilities: CapabilityReport
    public let observations: [NetworkObservation]
    public let warnings: [AnalyzerWarning]
    public let recommendations: [Recommendation]
    public let merlinEvidence: [MerlinEvidence]
    public let sameLANFingerprints: [SameLANFingerprintEvidence]
    public let supportedExports: [ExportContract]

    public init(
        capturedAt: Date,
        interfaceName: String?,
        capabilities: CapabilityReport,
        observations: [NetworkObservation],
        warnings: [AnalyzerWarning],
        recommendations: [Recommendation] = [],
        merlinEvidence: [MerlinEvidence] = [],
        sameLANFingerprints: [SameLANFingerprintEvidence] = [],
        supportedExports: [ExportContract] = []
    ) {
        self.capturedAt = capturedAt
        self.interfaceName = interfaceName
        self.capabilities = capabilities
        self.observations = observations
        self.warnings = warnings
        self.recommendations = recommendations
        self.merlinEvidence = merlinEvidence
        self.sameLANFingerprints = sameLANFingerprints
        self.supportedExports = supportedExports
    }
}

public extension WiFiBand {
    static func from(channel: Int?, channelWidth: WiFiChannelWidth? = nil) -> WiFiBand? {
        guard let channel else {
            return nil
        }

        switch channel {
        case 1...14:
            if channelWidth == .mhz80 || channelWidth == .mhz160 {
                return .band6GHz
            }
            return .band2GHz
        case 32...177:
            return .band5GHz
        case 181...233:
            return .band6GHz
        default:
            return .unknown
        }
    }
}
