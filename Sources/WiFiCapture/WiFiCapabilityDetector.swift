import Foundation
import WiFiDomain

public protocol PathChecking {
    func isExecutableFile(atPath path: String) -> Bool
}

extension FileManager: PathChecking {}

public struct WiFiCapabilityDetector {
    public static let airportPath = "/System/Library/PrivateFrameworks/Apple80211.framework/Versions/Current/Resources/airport"
    public static let optionalDiagnosticTools: [(name: String, path: String)] = [
        ("system_profiler", "/usr/sbin/system_profiler"),
        ("networksetup", "/usr/sbin/networksetup"),
        ("wdutil", "/usr/bin/wdutil")
    ]

    private let pathChecker: PathChecking

    public init(pathChecker: PathChecking = FileManager.default) {
        self.pathChecker = pathChecker
    }

    public func detect() -> CapabilityReport {
        let airportAvailable = pathChecker.isExecutableFile(atPath: Self.airportPath)
        let airport = CapabilityDetail(
            name: "airport",
            state: airportAvailable ? .available : .unavailable,
            isPreferred: airportAvailable,
            path: Self.airportPath,
            detail: airportAvailable
                ? "Private airport binary is present and can be attempted for best-effort scanning, but macOS may still block it and it cannot target a specific interface."
                : "Private airport binary is not runnable on this host, so only the public fallback path can be considered."
        )

        let coreWLANAvailable = Self.hasCoreWLANSupport
        let coreWLAN = CapabilityDetail(
            name: "CoreWLAN",
            state: coreWLANAvailable ? .available : .unavailable,
            isPreferred: !airportAvailable && coreWLANAvailable,
            path: nil,
            detail: coreWLANAvailable
                ? "CoreWLAN framework is available for the public fallback backend and explicit interface selection."
                : "CoreWLAN framework is unavailable in this build, so no public fallback backend can scan."
        )

        let diagnostics = Self.optionalDiagnosticTools.map { tool in
            let available = pathChecker.isExecutableFile(atPath: tool.path)
            return CapabilityDetail(
                name: tool.name,
                state: available ? .available : .optional,
                isPreferred: false,
                path: tool.path,
                detail: available
                    ? "Optional diagnostics command is present for supplemental host evidence only."
                    : "Optional diagnostics command is not installed or not executable."
            )
        }

        let recommendedBackend: AcquisitionBackendKind?
        if airportAvailable {
            recommendedBackend = .airport
        } else if coreWLANAvailable {
            recommendedBackend = .coreWLAN
        } else {
            recommendedBackend = nil
        }

        return CapabilityReport(
            airport: airport,
            coreWLAN: coreWLAN,
            diagnostics: diagnostics,
            recommendedBackend: recommendedBackend
        )
    }

    private static var hasCoreWLANSupport: Bool {
        #if canImport(CoreWLAN)
        return true
        #else
        return false
        #endif
    }
}
