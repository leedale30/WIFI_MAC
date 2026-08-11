import Foundation
import WiFiDomain

public enum WiFiCaptureError: Error, LocalizedError {
    case commandFailed(String)
    case backendUnavailable(String)
    case scanFailed(String)

    public var errorDescription: String? {
        switch self {
        case .commandFailed(let message):
            return message
        case .backendUnavailable(let message):
            return message
        case .scanFailed(let message):
            return message
        }
    }
}

public protocol ScanBackend {
    func scan(interfaceName: String?, capabilities: CapabilityReport) throws -> ScanSnapshot
}

public struct AirportScanBackend: ScanBackend {
    private let airportPath: String
    private let runner: CommandRunning
    private let parser: AirportScanParser

    public init(
        airportPath: String = WiFiCapabilityDetector.airportPath,
        runner: CommandRunning = ProcessCommandRunner(),
        parser: AirportScanParser = AirportScanParser()
    ) {
        self.airportPath = airportPath
        self.runner = runner
        self.parser = parser
    }

    public func scan(interfaceName: String?, capabilities: CapabilityReport) throws -> ScanSnapshot {
        if let interfaceName, !interfaceName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            throw WiFiCaptureError.backendUnavailable(
                "The private airport backend does not support explicit interface selection for '\(interfaceName)'. Use CoreWLAN when an interface override is required."
            )
        }

        let result = try runner.run(executable: airportPath, arguments: ["-s"])
        guard result.exitCode == 0 else {
            let detail = result.stderr.isEmpty ? result.stdout : result.stderr
            throw WiFiCaptureError.commandFailed("airport scan failed: \(detail.trimmingCharacters(in: .whitespacesAndNewlines))")
        }

        return try parser.parse(
            scanOutput: result.stdout,
            interfaceName: interfaceName,
            capabilities: capabilities
        )
    }
}
