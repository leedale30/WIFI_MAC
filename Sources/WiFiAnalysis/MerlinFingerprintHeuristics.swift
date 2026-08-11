import Foundation
import WiFiDomain

enum MerlinFingerprintHeuristics {
    private static let explicitMerlinTokens = [
        "asuswrt-merlin",
        "merlin firmware",
        "powered by merlin",
        "merlin"
    ]

    private static let asusTokens = [
        "asus",
        "asusrouter",
        "zenwifi",
        "router.asus.com"
    ]

    static func analyze(_ fingerprints: [SameLANFingerprintEvidence]) -> MerlinFingerprintAnalysis {
        guard !fingerprints.isEmpty else {
            return .empty
        }

        var evidence: [MerlinEvidence] = []
        var strongestConfidence = 0.0
        var hasExplicitMerlinFingerprint = false
        var hasAsusFingerprint = false

        for fingerprint in fingerprints {
            let haystack = "\(fingerprint.value) \(fingerprint.detail)".lowercased()

            if let token = explicitMerlinTokens.first(where: { haystack.contains($0) }) {
                hasExplicitMerlinFingerprint = true
                strongestConfidence = max(strongestConfidence, 0.98)
                evidence.append(
                    MerlinEvidence(
                        kind: .confirmedMerlin,
                        summary: "Same-LAN fingerprint exposes Merlin-specific branding via \(fingerprint.kind.rawValue).",
                        confidence: 0.98,
                        source: "same-lan-\(fingerprint.kind.rawValue):\(token)"
                    )
                )
                continue
            }

            if let token = asusTokens.first(where: { haystack.contains($0) }) {
                hasAsusFingerprint = true
                strongestConfidence = max(strongestConfidence, 0.74)
                evidence.append(
                    MerlinEvidence(
                        kind: .vendorHint,
                        summary: "Same-LAN fingerprint matches ASUS router branding via \(fingerprint.kind.rawValue).",
                        confidence: 0.74,
                        source: "same-lan-\(fingerprint.kind.rawValue):\(token)"
                    )
                )
            }
        }

        return MerlinFingerprintAnalysis(
            evidence: evidence,
            strongestConfidence: strongestConfidence,
            hasExplicitMerlinFingerprint: hasExplicitMerlinFingerprint,
            hasAsusFingerprint: hasAsusFingerprint
        )
    }
}
