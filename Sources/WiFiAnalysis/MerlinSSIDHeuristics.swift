import Foundation
import WiFiDomain

enum MerlinSSIDHeuristics {
    private static let asusOUIPrefixes: Set<String> = [
        "04D9F5", "08606E", "10BF48", "2C56DC", "3085A9",
        "3C7C3F", "50465D", "6045BD", "6CB0CE", "704D7B",
        "88D7F6", "9C5C8E", "AC9E17", "B06EBF", "BCEE7B",
        "D850E6", "F02F74", "FC3497"
    ]

    private static let asusSSIDTokens = [
        "asus", "zenwifi", "rog", "tuf", "expertwifi", "lyra", "aimesh"
    ]

    private static let guestTokens: Set<String> = [
        "guest", "guest1", "guest2", "guest3", "visitor", "visitors"
    ]

    private static let iotTokens: Set<String> = [
        "iot", "smart", "smarthome", "device", "devices"
    ]

    private static let bandTokens: Set<String> = [
        "2g", "2ghz", "24g", "24ghz", "5g", "5ghz", "6g", "6ghz"
    ]

    private static let meshTokens: Set<String> = [
        "mesh", "node", "satellite", "aimesh"
    ]

    static func analyze(
        observations: [NetworkObservation],
        fingerprintAnalysis: MerlinFingerprintAnalysis
    ) -> MerlinHeuristicResult {
        guard !observations.isEmpty else {
            return MerlinHeuristicResult(evidence: fingerprintAnalysis.evidence, warnings: [])
        }

        let vendorMatches = observations.filter { isLikelyASUSVendorSignal($0) }
        let guestObservations = observations.filter { observation in
            guard let ssid = observation.ssid else {
                return false
            }
            return containsToken(ssid, from: guestTokens)
        }
        let iotObservations = observations.filter { observation in
            guard let ssid = observation.ssid else {
                return false
            }
            return containsToken(ssid, from: iotTokens)
        }
        let families = Dictionary(
            grouping: observations.compactMap { observation -> (String, NetworkObservation)? in
                guard let ssid = observation.ssid, let family = normalizedFamilyStem(for: ssid) else {
                    return nil
                }
                return (family, observation)
            },
            by: \.0
        )
        .mapValues { $0.map(\.1) }

        let aimeshFamilies = families.filter { familyName, familyObservations in
            guard familyObservations.count >= 3 else {
                return false
            }

            let bandCount = Set(familyObservations.compactMap(\.band)).count
            let hasMeshToken = familyObservations.contains { observation in
                guard let ssid = observation.ssid else {
                    return false
                }
                return containsToken(ssid, from: meshTokens)
            }
            let asusFamilyMembers = familyObservations.filter(isLikelyASUSVendorSignal).count
            let explicitFingerprint = fingerprintAnalysis.hasExplicitMerlinFingerprint || fingerprintAnalysis.hasAsusFingerprint

            return bandCount >= 2 && (hasMeshToken || asusFamilyMembers >= 2 || explicitFingerprint || familyName.contains("mesh"))
        }

        var evidence: [MerlinEvidence] = []
        var warnings: [AnalyzerWarning] = []

        if !vendorMatches.isEmpty {
            let confidence = min(
                0.82,
                0.56 +
                (vendorMatches.count >= 2 ? 0.10 : 0) +
                (observations.contains(where: isLikelyASUSNamedSSID) ? 0.08 : 0) +
                (fingerprintAnalysis.hasAsusFingerprint ? 0.08 : 0)
            )
            evidence.append(
                MerlinEvidence(
                    kind: .vendorHint,
                    summary: "Observed \(vendorMatches.count) passive ASUS vendor signal(s) from BSSID OUI or SSID naming.",
                    confidence: confidence,
                    source: "passive-asus-vendor-signals"
                )
            )
        }

        for (familyName, familyObservations) in aimeshFamilies.sorted(by: { $0.key < $1.key }) {
            let bandList = Set(familyObservations.compactMap(\.band).map(\.rawValue)).sorted()
            let confidence = min(
                0.84,
                0.48 +
                (familyObservations.filter(isLikelyASUSVendorSignal).count >= 2 ? 0.12 : 0) +
                (fingerprintAnalysis.hasExplicitMerlinFingerprint ? 0.14 : 0) +
                (fingerprintAnalysis.hasAsusFingerprint ? 0.08 : 0)
            )
            evidence.append(
                MerlinEvidence(
                    kind: .topologyHint,
                    summary: "SSID family '\(familyName)' groups \(familyObservations.count) radios across \(bandList.joined(separator: ", ")), which looks AiMesh-like.",
                    confidence: confidence,
                    source: "passive-aimesh-grouping"
                )
            )
        }

        if !guestObservations.isEmpty {
            let confidence = min(
                0.72,
                0.36 +
                (vendorMatches.isEmpty ? 0 : 0.12) +
                (fingerprintAnalysis.hasAsusFingerprint ? 0.10 : 0) +
                (fingerprintAnalysis.hasExplicitMerlinFingerprint ? 0.12 : 0)
            )
            let guestNames = guestObservations.compactMap(\.ssid).sorted()
            evidence.append(
                MerlinEvidence(
                    kind: .topologyHint,
                    summary: "Guest SSID naming patterns are present in the current scan set.",
                    confidence: confidence,
                    source: "passive-guest-ssid-patterns"
                )
            )
            warnings.append(
                AnalyzerWarning(
                    id: "merlin-guest-ssid-hint",
                    severity: .info,
                    category: .analysis,
                    summary: "Guest SSID naming may reflect ASUS or Merlin guest profiles.",
                    detail: "Observed guest-style SSIDs (\(guestNames.joined(separator: ", "))) resemble patterns often used on ASUS-class routers. Treat this as a topology hint only and verify guest isolation or intranet access rules in the router UI before assuming Merlin behavior.",
                    evidence: [
                        "confidence=\(rounded(confidence))",
                        "guest-count=\(guestObservations.count)"
                    ]
                )
            )
        }

        if !iotObservations.isEmpty {
            let confidence = min(
                0.74,
                0.38 +
                (vendorMatches.isEmpty ? 0 : 0.10) +
                (fingerprintAnalysis.hasAsusFingerprint ? 0.10 : 0) +
                (fingerprintAnalysis.hasExplicitMerlinFingerprint ? 0.14 : 0)
            )
            let iotNames = iotObservations.compactMap(\.ssid).sorted()
            evidence.append(
                MerlinEvidence(
                    kind: .topologyHint,
                    summary: "IoT-focused SSID naming patterns are present in the current scan set.",
                    confidence: confidence,
                    source: "passive-iot-ssid-patterns"
                )
            )
            warnings.append(
                AnalyzerWarning(
                    id: "merlin-iot-ssid-hint",
                    severity: .info,
                    category: .analysis,
                    summary: "IoT SSID naming suggests a dedicated device segment may be configured.",
                    detail: "Observed IoT-style SSIDs (\(iotNames.joined(separator: ", "))) resemble naming used for 2.4 GHz-only or segmented device networks. This does not confirm Merlin by itself, so verify VLAN, LAN-access, and isolation policies directly on the router.",
                    evidence: [
                        "confidence=\(rounded(confidence))",
                        "iot-count=\(iotObservations.count)"
                    ]
                )
            )
        }

        return MerlinHeuristicResult(
            evidence: evidence,
            warnings: warnings
        )
    }

    private static func isLikelyASUSVendorSignal(_ observation: NetworkObservation) -> Bool {
        isLikelyASUSOUI(observation.bssid) || isLikelyASUSNamedSSID(observation)
    }

    private static func isLikelyASUSOUI(_ bssid: String?) -> Bool {
        guard let bssid else {
            return false
        }

        let hexOnly = bssid.uppercased().filter(\.isHexDigit)
        guard hexOnly.count >= 6 else {
            return false
        }

        return asusOUIPrefixes.contains(String(hexOnly.prefix(6)))
    }

    private static func isLikelyASUSNamedSSID(_ observation: NetworkObservation) -> Bool {
        guard let ssid = observation.ssid?.lowercased() else {
            return false
        }

        return asusSSIDTokens.contains(where: ssid.contains)
    }

    private static func containsToken(_ value: String, from tokenSet: Set<String>) -> Bool {
        let tokens = tokenized(value)
        return !tokenSet.isDisjoint(with: tokens)
    }

    private static func tokenized(_ value: String) -> Set<String> {
        Set(
            value
                .lowercased()
                .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
                .map(String.init)
        )
    }

    private static func normalizedFamilyStem(for ssid: String) -> String? {
        let filteredTokens = tokenized(ssid).filter { token in
            !guestTokens.contains(token) &&
            !iotTokens.contains(token) &&
            !bandTokens.contains(token) &&
            !meshTokens.contains(token)
        }

        guard !filteredTokens.isEmpty else {
            return nil
        }

        let stem = filteredTokens.sorted().joined(separator: " ")
        return stem.count >= 3 ? stem : nil
    }

    private static func rounded(_ value: Double) -> Double {
        let multiplier = pow(10.0, 3.0)
        return (value * multiplier).rounded() / multiplier
    }
}
