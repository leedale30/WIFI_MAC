import Foundation
import WiFiDomain

public protocol SameLANFingerprintProbing: Sendable {
    func collect(interfaceName: String?) throws -> [SameLANFingerprintEvidence]
}

public struct NoopSameLANFingerprintProbe: SameLANFingerprintProbing {
    public init() {}

    public func collect(interfaceName: String?) throws -> [SameLANFingerprintEvidence] {
        throw WiFiCaptureError.backendUnavailable(
            "Same-LAN fingerprint probing is not implemented in this build. Inject a custom probe if you need router-side LAN fingerprints."
        )
    }
}
