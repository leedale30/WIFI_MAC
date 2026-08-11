import Foundation
import WiFiDomain

struct MerlinHeuristicAnalyzer {
    func analyze(snapshot: ScanSnapshot) -> MerlinHeuristicResult {
        let fingerprintAnalysis = MerlinFingerprintHeuristics.analyze(snapshot.sameLANFingerprints)
        let ssidAnalysis = MerlinSSIDHeuristics.analyze(
            observations: snapshot.observations,
            fingerprintAnalysis: fingerprintAnalysis
        )

        return MerlinHeuristicResult(
            evidence: fingerprintAnalysis.evidence + ssidAnalysis.evidence,
            warnings: ssidAnalysis.warnings
        )
    }
}

struct MerlinHeuristicResult {
    let evidence: [MerlinEvidence]
    let warnings: [AnalyzerWarning]
}

struct MerlinFingerprintAnalysis {
    let evidence: [MerlinEvidence]
    let strongestConfidence: Double
    let hasExplicitMerlinFingerprint: Bool
    let hasAsusFingerprint: Bool

    static let empty = MerlinFingerprintAnalysis(
        evidence: [],
        strongestConfidence: 0,
        hasExplicitMerlinFingerprint: false,
        hasAsusFingerprint: false
    )
}
