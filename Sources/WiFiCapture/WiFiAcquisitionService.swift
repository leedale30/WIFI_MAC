import Foundation
import WiFiDomain

public struct WiFiAcquisitionService {
    private let detector: WiFiCapabilityDetector
    private let airportBackend: ScanBackend
    private let coreWLANBackend: ScanBackend
    private let sameLANFingerprintProbe: SameLANFingerprintProbing

    public init(
        detector: WiFiCapabilityDetector = WiFiCapabilityDetector(),
        airportBackend: ScanBackend = AirportScanBackend(),
        coreWLANBackend: ScanBackend = CoreWLANScanBackend(),
        sameLANFingerprintProbe: SameLANFingerprintProbing = NoopSameLANFingerprintProbe()
    ) {
        self.detector = detector
        self.airportBackend = airportBackend
        self.coreWLANBackend = coreWLANBackend
        self.sameLANFingerprintProbe = sameLANFingerprintProbe
    }

    public func detectCapabilities() -> CapabilityReport {
        detector.detect()
    }

    public func scan(
        interfaceName: String? = nil,
        includeSameLANFingerprints: Bool = false
    ) throws -> ScanSnapshot {
        let sanitizedInterfaceName = Self.sanitizedInterfaceName(interfaceName)
        let interfaceWarning = Self.interfaceSelectionWarning(for: interfaceName)
        let capabilities = detector.detect()

        if let sanitizedInterfaceName {
            guard capabilities.coreWLAN.state == .available else {
                throw WiFiCaptureError.backendUnavailable(
                    "The requested interface '\(sanitizedInterfaceName)' cannot be honored because CoreWLAN is unavailable and the private airport backend does not support explicit interface selection."
                )
            }

            var interfaceSnapshot = try coreWLANBackend.scan(interfaceName: sanitizedInterfaceName, capabilities: capabilities)
            let resolvedInterfaceName = interfaceSnapshot.interfaceName ?? sanitizedInterfaceName
            interfaceSnapshot = ScanSnapshot(
                capturedAt: interfaceSnapshot.capturedAt,
                interfaceName: interfaceSnapshot.interfaceName,
                capabilities: interfaceSnapshot.capabilities,
                observations: interfaceSnapshot.observations,
                warnings: interfaceSnapshot.warnings + [
                    AnalyzerWarning(
                        id: "interface-selection-corewlan",
                        severity: .info,
                        category: .capability,
                        summary: "Interface selection forced the public CoreWLAN backend.",
                        detail: "The requested interface '\(sanitizedInterfaceName)' was scanned via CoreWLAN because the private airport backend cannot target a specific interface. CoreWLAN resolved the scan to '\(resolvedInterfaceName)'."
                    )
                ],
                recommendations: interfaceSnapshot.recommendations,
                merlinEvidence: interfaceSnapshot.merlinEvidence,
                sameLANFingerprints: interfaceSnapshot.sameLANFingerprints,
                supportedExports: interfaceSnapshot.supportedExports
            )
            interfaceSnapshot = withPermissionWarnings(snapshot: interfaceSnapshot)
            interfaceSnapshot = withInterfaceWarnings(interfaceWarning, snapshot: interfaceSnapshot)
            return withSameLANFingerprints(
                attachedTo: interfaceSnapshot,
                interfaceName: interfaceSnapshot.interfaceName,
                includeSameLANFingerprints: includeSameLANFingerprints
            )
        }

        if capabilities.airport.state == .available {
            do {
                let snapshot = try airportBackend.scan(interfaceName: sanitizedInterfaceName, capabilities: capabilities)
                let normalizedSnapshot = withPermissionWarnings(snapshot: snapshot)
                let augmentedSnapshot = withInterfaceWarnings(interfaceWarning, snapshot: normalizedSnapshot)
                return withSameLANFingerprints(
                    attachedTo: augmentedSnapshot,
                    interfaceName: augmentedSnapshot.interfaceName,
                    includeSameLANFingerprints: includeSameLANFingerprints
                )
            } catch {
                guard capabilities.coreWLAN.state == .available else {
                    throw error
                }

                var fallbackSnapshot = try coreWLANBackend.scan(interfaceName: sanitizedInterfaceName, capabilities: capabilities)
                fallbackSnapshot = ScanSnapshot(
                    capturedAt: fallbackSnapshot.capturedAt,
                    interfaceName: fallbackSnapshot.interfaceName,
                    capabilities: fallbackSnapshot.capabilities,
                    observations: fallbackSnapshot.observations,
                    warnings: fallbackSnapshot.warnings + [
                        AnalyzerWarning(
                            id: "airport-degraded-mode",
                            severity: .warning,
                            category: .capability,
                            summary: "airport integration is unavailable for this scan.",
                            detail: "The private airport backend failed and the scan fell back to CoreWLAN. Results may expose fewer fields and carry different provenance."
                        )
                    ],
                    recommendations: fallbackSnapshot.recommendations,
                    merlinEvidence: fallbackSnapshot.merlinEvidence,
                    sameLANFingerprints: fallbackSnapshot.sameLANFingerprints,
                    supportedExports: fallbackSnapshot.supportedExports
                )
                fallbackSnapshot = withPermissionWarnings(snapshot: fallbackSnapshot)
                fallbackSnapshot = withInterfaceWarnings(interfaceWarning, snapshot: fallbackSnapshot)
                return withSameLANFingerprints(
                    attachedTo: fallbackSnapshot,
                    interfaceName: fallbackSnapshot.interfaceName,
                    includeSameLANFingerprints: includeSameLANFingerprints
                )
            }
        }

        guard capabilities.coreWLAN.state == .available else {
            throw WiFiCaptureError.backendUnavailable("Neither airport nor CoreWLAN is available for scanning on this host.")
        }

        var snapshot = try coreWLANBackend.scan(interfaceName: sanitizedInterfaceName, capabilities: capabilities)
        snapshot = ScanSnapshot(
            capturedAt: snapshot.capturedAt,
            interfaceName: snapshot.interfaceName,
            capabilities: snapshot.capabilities,
            observations: snapshot.observations,
            warnings: snapshot.warnings + [
                AnalyzerWarning(
                    id: "airport-unavailable",
                    severity: .warning,
                    category: .capability,
                    summary: "airport integration is unavailable on this host.",
                    detail: "The scan used the public CoreWLAN fallback because the private airport binary is missing or not executable."
                )
            ],
            recommendations: snapshot.recommendations,
            merlinEvidence: snapshot.merlinEvidence,
            sameLANFingerprints: snapshot.sameLANFingerprints,
            supportedExports: snapshot.supportedExports
        )
        snapshot = withPermissionWarnings(snapshot: snapshot)
        snapshot = withInterfaceWarnings(interfaceWarning, snapshot: snapshot)
        return withSameLANFingerprints(
            attachedTo: snapshot,
            interfaceName: snapshot.interfaceName,
            includeSameLANFingerprints: includeSameLANFingerprints
        )
    }

    private func withSameLANFingerprints(
        attachedTo snapshot: ScanSnapshot,
        interfaceName: String?,
        includeSameLANFingerprints: Bool
    ) -> ScanSnapshot {
        guard includeSameLANFingerprints else {
            return snapshot
        }

        do {
            let fingerprints = try sameLANFingerprintProbe.collect(interfaceName: interfaceName)
            return ScanSnapshot(
                capturedAt: snapshot.capturedAt,
                interfaceName: snapshot.interfaceName,
                capabilities: snapshot.capabilities,
                observations: snapshot.observations,
                warnings: snapshot.warnings,
                recommendations: snapshot.recommendations,
                merlinEvidence: snapshot.merlinEvidence,
                sameLANFingerprints: fingerprints,
                supportedExports: snapshot.supportedExports
            )
        } catch {
            return ScanSnapshot(
                capturedAt: snapshot.capturedAt,
                interfaceName: snapshot.interfaceName,
                capabilities: snapshot.capabilities,
                observations: snapshot.observations,
                warnings: snapshot.warnings + [
                    AnalyzerWarning(
                        id: "same-lan-fingerprint-unavailable",
                        severity: .info,
                        category: .diagnostics,
                        summary: "Optional same-LAN fingerprint probing did not complete.",
                        detail: "The main Wi-Fi scan succeeded, but same-LAN probing is unavailable unless a custom probe implementation is injected. Probe detail: \(error.localizedDescription)"
                    )
                ],
                recommendations: snapshot.recommendations,
                merlinEvidence: snapshot.merlinEvidence,
                sameLANFingerprints: [],
                supportedExports: snapshot.supportedExports
            )
        }
    }

    private func withInterfaceWarnings(
        _ warning: AnalyzerWarning?,
        snapshot: ScanSnapshot
    ) -> ScanSnapshot {
        guard let warning else {
            return snapshot
        }

        return ScanSnapshot(
            capturedAt: snapshot.capturedAt,
            interfaceName: snapshot.interfaceName,
            capabilities: snapshot.capabilities,
            observations: snapshot.observations,
            warnings: snapshot.warnings + [warning],
            recommendations: snapshot.recommendations,
            merlinEvidence: snapshot.merlinEvidence,
            sameLANFingerprints: snapshot.sameLANFingerprints,
            supportedExports: snapshot.supportedExports
        )
    }

    private func withPermissionWarnings(snapshot: ScanSnapshot) -> ScanSnapshot {
        let permissionDeniedEvidence = Self.permissionDeniedEvidence(for: snapshot.observations)
        let fullyRedactedObservations = snapshot.observations.filter(Self.isFullyRedactedObservation(_:))
        var appendedWarnings: [AnalyzerWarning] = []

        if !permissionDeniedEvidence.isEmpty {
            appendedWarnings.append(
                AnalyzerWarning(
                    id: "acquisition-permission-denied",
                    severity: .warning,
                    category: .permissions,
                    summary: "macOS denied Wi-Fi metadata for this scan.",
                    detail: "One or more observations were returned with permission-denied Wi-Fi fields. The snapshot preserves SSID, BSSID, channel, security, and related metadata as empty values instead of treating them as valid measurements.",
                    evidence: permissionDeniedEvidence
                )
            )
        }

        if !fullyRedactedObservations.isEmpty {
            appendedWarnings.append(
                AnalyzerWarning(
                    id: "acquisition-fully-redacted",
                    severity: .warning,
                    category: .permissions,
                    summary: fullyRedactedObservations.count == snapshot.observations.count
                        ? "macOS fully redacted Wi-Fi metadata for this scan."
                        : "Some observed networks were fully redacted by macOS.",
                    detail: "The scan returned observations without usable identity, channel, or security metadata. CLI and shared reports keep those fields empty and avoid promoting the redacted entries as complete RF measurements.",
                    evidence: [
                        "fully-redacted-observations=\(fullyRedactedObservations.count)",
                        "total-observations=\(snapshot.observations.count)"
                    ]
                )
            )
        }

        let deduplicatedWarnings = appendedWarnings.filter { candidate in
            !snapshot.warnings.contains(where: { $0.id == candidate.id })
        }
        guard !deduplicatedWarnings.isEmpty else {
            return snapshot
        }

        return ScanSnapshot(
            capturedAt: snapshot.capturedAt,
            interfaceName: snapshot.interfaceName,
            capabilities: snapshot.capabilities,
            observations: snapshot.observations,
            warnings: snapshot.warnings + deduplicatedWarnings,
            recommendations: snapshot.recommendations,
            merlinEvidence: snapshot.merlinEvidence,
            sameLANFingerprints: snapshot.sameLANFingerprints,
            supportedExports: snapshot.supportedExports
        )
    }

    private static func sanitizedInterfaceName(_ interfaceName: String?) -> String? {
        guard let interfaceName = interfaceName?.trimmingCharacters(in: .whitespacesAndNewlines), !interfaceName.isEmpty else {
            return nil
        }
        return interfaceName
    }

    private static func permissionDeniedEvidence(for observations: [NetworkObservation]) -> [String] {
        observations.compactMap { observation in
            let deniedFields = observation.missingFields
                .filter { $0.reason == .permissionDenied }
                .map(\.field.rawValue)
                .sorted()

            guard !deniedFields.isEmpty else {
                return nil
            }

            return "\(observation.id):\(deniedFields.joined(separator: ","))"
        }
    }

    private static func isFullyRedactedObservation(_ observation: NetworkObservation) -> Bool {
        let protectedFields: Set<WiFiFieldName> = [
            .ssid,
            .bssid,
            .band,
            .primaryChannel,
            .channelWidth,
            .countryCode,
            .security
        ]
        let missingProtectedFields = Set(observation.missingFields.map(\.field))
        let missingIdentityAndMetadata =
            observation.ssid == nil &&
            observation.bssid == nil &&
            observation.rssi == nil &&
            observation.noise == nil &&
            observation.snr == nil &&
            observation.band == nil &&
            observation.primaryChannel == nil &&
            observation.channelWidth == nil &&
            observation.countryCode == nil &&
            observation.security == nil

        return missingIdentityAndMetadata && protectedFields.isSubset(of: missingProtectedFields)
    }

    private static func interfaceSelectionWarning(for rawInterfaceName: String?) -> AnalyzerWarning? {
        guard let rawInterfaceName else {
            return nil
        }

        let sanitizedName = rawInterfaceName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard sanitizedName.isEmpty else {
            return nil
        }

        return AnalyzerWarning(
            id: "interface-empty-ignored",
            severity: .info,
            category: .capability,
            summary: "An empty interface override was ignored.",
            detail: "The `--interface` value was blank, so scanning used the default Wi-Fi interface selected by the active backend."
        )
    }
}
