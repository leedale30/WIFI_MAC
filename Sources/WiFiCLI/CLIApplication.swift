import Foundation
import WiFiAnalysis
import WiFiCapture
import WiFiDomain
import WiFiReports

protocol WiFiCommandService {
    func detectCapabilities() -> CapabilityReport
    func scan(interfaceName: String?, includeSameLANFingerprints: Bool) throws -> ScanSnapshot
}

extension WiFiAcquisitionService: WiFiCommandService {}

struct CLIExecutionResult {
    let stdout: String
    let stderr: String
    let exitCode: Int32
}

private enum CLIOutputFormat: String {
    case text
    case json
}

private enum CLICommandName: String {
    case capabilities
    case scan
    case analyze
    case channelAnalysis = "channel-analysis"
    case export
    case diagnostics
    case help

    init?(argument: String) {
        switch argument {
        case "capabilities":
            self = .capabilities
        case "scan":
            self = .scan
        case "analyze":
            self = .analyze
        case "channel-analysis":
            self = .channelAnalysis
        case "export":
            self = .export
        case "diagnostics":
            self = .diagnostics
        case "help", "--help", "-h":
            self = .help
        default:
            return nil
        }
    }
}

private struct CommonOptions {
    var outputFormat: CLIOutputFormat = .text
    var interfaceName: String?
    var includeSameLANFingerprints = false
}

private struct ExportOptions {
    var common = CommonOptions()
    var reportFormat: CLIOutputFormat = .json
    var outputPath: String?
}

private enum ParsedCommand {
    case capabilities(CommonOptions)
    case scan(CommonOptions)
    case analyze(CommonOptions)
    case export(ExportOptions)
    case diagnostics(CommonOptions)
    case help
}

private enum CLIError: Error, LocalizedError {
    case unknownCommand(String)
    case missingValue(String)
    case invalidValue(flag: String, value: String, allowed: [String])
    case unexpectedArgument(String)
    case missingRequiredOption(String)
    case exportFailed(String)

    var errorDescription: String? {
        switch self {
        case .unknownCommand(let command):
            return "Unknown command '\(command)'."
        case .missingValue(let flag):
            return "Missing value for \(flag)."
        case .invalidValue(let flag, let value, let allowed):
            return "Invalid value '\(value)' for \(flag). Expected one of: \(allowed.joined(separator: ", "))."
        case .unexpectedArgument(let value):
            return "Unexpected argument '\(value)'."
        case .missingRequiredOption(let option):
            return "Missing required option \(option)."
        case .exportFailed(let detail):
            return "Export failed: \(detail)"
        }
    }
}

private struct CapabilityCommandOutput: Codable, Hashable {
    let command: String
    let capabilities: CapabilityReport
}

private struct ReportCommandOutput: Codable, Hashable {
    let command: String
    let report: WiFiAnalysisReport
}

private struct DiagnosticsCommandOutput: Codable, Hashable {
    let command: String
    let capabilities: CapabilityReport
    let report: WiFiAnalysisReport?
    let scanError: String?
    let limitations: [String]
}

private struct ExportCommandOutput: Codable, Hashable {
    let command: String
    let format: String
    let outputPath: String
    let bytesWritten: Int
}

struct WiFiCLIApplication {
    private let service: WiFiCommandService
    private let renderer: WiFiReportRenderer
    private let encoder: JSONEncoder

    init(
        service: WiFiCommandService = WiFiAcquisitionService(),
        renderer: WiFiReportRenderer = WiFiReportRenderer()
    ) {
        self.service = service
        self.renderer = renderer
        self.encoder = JSONEncoder()
        self.encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        self.encoder.dateEncodingStrategy = .iso8601
    }

    func execute(arguments: [String]) -> CLIExecutionResult {
        do {
            let command = try Self.parse(arguments: arguments)
            switch command {
            case .help:
                return CLIExecutionResult(stdout: Self.usageText, stderr: "", exitCode: 0)
            case .capabilities(let options):
                return try executeCapabilities(options: options)
            case .scan(let options):
                return try executeReportCommand(named: "scan", options: options)
            case .analyze(let options):
                return try executeReportCommand(named: "analyze", options: options)
            case .diagnostics(let options):
                return try executeDiagnostics(options: options)
            case .export(let options):
                return try executeExport(options: options)
            }
        } catch {
            let detail = (error as? LocalizedError)?.errorDescription ?? String(describing: error)
            return CLIExecutionResult(
                stdout: "",
                stderr: "\(detail)\n\n\(Self.usageText)",
                exitCode: 1
            )
        }
    }
}

private extension WiFiCLIApplication {
    func executeCapabilities(options: CommonOptions) throws -> CLIExecutionResult {
        let report = service.detectCapabilities()

        switch options.outputFormat {
        case .json:
            let payload = CapabilityCommandOutput(command: "capabilities", capabilities: report)
            return CLIExecutionResult(stdout: try encodeJSON(payload), stderr: "", exitCode: 0)
        case .text:
            return CLIExecutionResult(stdout: renderCapabilitiesText(report), stderr: "", exitCode: 0)
        }
    }

    func executeReportCommand(named commandName: String, options: CommonOptions) throws -> CLIExecutionResult {
        let snapshot = try service.scan(
            interfaceName: options.interfaceName,
            includeSameLANFingerprints: options.includeSameLANFingerprints
        )
        let report = renderer.report(for: snapshot)

        switch options.outputFormat {
        case .json:
            let payload = ReportCommandOutput(command: commandName, report: report)
            return CLIExecutionResult(stdout: try encodeJSON(payload), stderr: "", exitCode: 0)
        case .text:
            return CLIExecutionResult(stdout: renderer.renderText(report: report), stderr: "", exitCode: 0)
        }
    }

    func executeDiagnostics(options: CommonOptions) throws -> CLIExecutionResult {
        let capabilities = service.detectCapabilities()
        let limitations = Self.platformLimitations

        do {
            let snapshot = try service.scan(
                interfaceName: options.interfaceName,
                includeSameLANFingerprints: options.includeSameLANFingerprints
            )
            let report = renderer.report(for: snapshot)

            switch options.outputFormat {
            case .json:
                let payload = DiagnosticsCommandOutput(
                    command: "diagnostics",
                    capabilities: capabilities,
                    report: report,
                    scanError: nil,
                    limitations: limitations
                )
                return CLIExecutionResult(stdout: try encodeJSON(payload), stderr: "", exitCode: 0)
            case .text:
                return CLIExecutionResult(
                    stdout: renderDiagnosticsText(
                        capabilities: capabilities,
                        report: report,
                        scanError: nil,
                        limitations: limitations
                    ),
                    stderr: "",
                    exitCode: 0
                )
            }
        } catch {
            let errorText = error.localizedDescription

            switch options.outputFormat {
            case .json:
                let payload = DiagnosticsCommandOutput(
                    command: "diagnostics",
                    capabilities: capabilities,
                    report: nil,
                    scanError: errorText,
                    limitations: limitations
                )
                return CLIExecutionResult(stdout: try encodeJSON(payload), stderr: "", exitCode: 0)
            case .text:
                return CLIExecutionResult(
                    stdout: renderDiagnosticsText(
                        capabilities: capabilities,
                        report: nil,
                        scanError: errorText,
                        limitations: limitations
                    ),
                    stderr: "",
                    exitCode: 0
                )
            }
        }
    }

    func executeExport(options: ExportOptions) throws -> CLIExecutionResult {
        guard let outputPath = options.outputPath, !outputPath.isEmpty else {
            throw CLIError.missingRequiredOption("--output")
        }

        let snapshot = try service.scan(
            interfaceName: options.common.interfaceName,
            includeSameLANFingerprints: options.common.includeSameLANFingerprints
        )
        let report = renderer.report(for: snapshot)
        let contents: String

        switch options.reportFormat {
        case .json:
            contents = try renderer.renderJSON(report: report)
        case .text:
            contents = renderer.renderText(report: report)
        }

        let outputURL = URL(fileURLWithPath: outputPath)
        let data = Data(contents.utf8)

        do {
            try data.write(to: outputURL, options: .atomic)
        } catch {
            throw CLIError.exportFailed(error.localizedDescription)
        }

        switch options.common.outputFormat {
        case .json:
            let payload = ExportCommandOutput(
                command: "export",
                format: options.reportFormat.rawValue,
                outputPath: outputURL.path,
                bytesWritten: data.count
            )
            return CLIExecutionResult(stdout: try encodeJSON(payload), stderr: "", exitCode: 0)
        case .text:
            return CLIExecutionResult(
                stdout: "Exported \(options.reportFormat.rawValue) report to \(outputURL.path) (\(data.count) bytes).",
                stderr: "",
                exitCode: 0
            )
        }
    }

    func encodeJSON<T: Encodable>(_ value: T) throws -> String {
        let data = try encoder.encode(value)
        return String(decoding: data, as: UTF8.self)
    }

    func renderCapabilitiesText(_ report: CapabilityReport) -> String {
        var lines = [
            "Capabilities",
            "Recommended backend: \(report.recommendedBackend?.rawValue ?? "none")",
            "- airport: \(report.airport.state.rawValue) | \(report.airport.detail)",
            "- CoreWLAN: \(report.coreWLAN.state.rawValue) | \(report.coreWLAN.detail)"
        ]

        if report.diagnostics.isEmpty {
            lines.append("- diagnostics: none declared")
        } else {
            for tool in report.diagnostics {
                lines.append("- \(tool.name): \(tool.state.rawValue) | \(tool.detail)")
            }
        }

        return lines.joined(separator: "\n")
    }

    func renderDiagnosticsText(
        capabilities: CapabilityReport,
        report: WiFiAnalysisReport?,
        scanError: String?,
        limitations: [String]
    ) -> String {
        var lines = [
            "Diagnostics",
            "Recommended backend: \(capabilities.recommendedBackend?.rawValue ?? "none")",
            "airport: \(capabilities.airport.state.rawValue) | \(capabilities.airport.detail)",
            "CoreWLAN: \(capabilities.coreWLAN.state.rawValue) | \(capabilities.coreWLAN.detail)"
        ]

        if !capabilities.diagnostics.isEmpty {
            lines.append("Optional tools:")
            for tool in capabilities.diagnostics {
                lines.append("- \(tool.name): \(tool.state.rawValue) | \(tool.detail)")
            }
        }

        lines.append("")
        lines.append("Platform limits & scope:")
        for limitation in limitations {
            lines.append("- \(limitation)")
        }

        lines.append("")
        if let report {
            lines.append("Scan status: success")
            lines.append("Observed networks: \(report.analysis.networkCount)")
            lines.append("Confidence: \(Int((report.analysis.confidence * 100).rounded()))%")
            if let warning = report.analysis.warnings.first {
                lines.append("Top warning: \(warning.summary)")
            }
        } else if let scanError {
            lines.append("Scan status: failed")
            lines.append("Scan detail: \(scanError)")
        } else {
            lines.append("Scan status: unavailable")
        }

        return lines.joined(separator: "\n")
    }

    static func parse(arguments: [String]) throws -> ParsedCommand {
        guard let first = arguments.first else {
            return .help
        }

        guard let command = CLICommandName(argument: first) else {
            throw CLIError.unknownCommand(first)
        }

        let remaining = Array(arguments.dropFirst())
        switch command {
        case .help:
            return .help
        case .capabilities:
            return .capabilities(try parseCommonOptions(from: remaining))
        case .scan:
            return .scan(try parseCommonOptions(from: remaining))
        case .analyze, .channelAnalysis:
            return .analyze(try parseCommonOptions(from: remaining))
        case .diagnostics:
            return .diagnostics(try parseCommonOptions(from: remaining))
        case .export:
            return .export(try parseExportOptions(from: remaining))
        }
    }

    static func parseCommonOptions(from arguments: [String]) throws -> CommonOptions {
        var options = CommonOptions()
        var index = 0

        while index < arguments.count {
            let argument = arguments[index]

            switch argument {
            case "--json":
                options.outputFormat = .json
            case "--same-lan":
                options.includeSameLANFingerprints = true
            case "--interface":
                index += 1
                guard index < arguments.count else {
                    throw CLIError.missingValue("--interface")
                }
                options.interfaceName = arguments[index]
            default:
                throw CLIError.unexpectedArgument(argument)
            }

            index += 1
        }

        return options
    }

    static func parseExportOptions(from arguments: [String]) throws -> ExportOptions {
        var options = ExportOptions()
        var index = 0

        while index < arguments.count {
            let argument = arguments[index]

            switch argument {
            case "--json":
                options.common.outputFormat = .json
            case "--same-lan":
                options.common.includeSameLANFingerprints = true
            case "--interface":
                index += 1
                guard index < arguments.count else {
                    throw CLIError.missingValue("--interface")
                }
                options.common.interfaceName = arguments[index]
            case "--format":
                index += 1
                guard index < arguments.count else {
                    throw CLIError.missingValue("--format")
                }
                guard let format = CLIOutputFormat(rawValue: arguments[index]) else {
                    throw CLIError.invalidValue(
                        flag: "--format",
                        value: arguments[index],
                        allowed: [CLIOutputFormat.json.rawValue, CLIOutputFormat.text.rawValue]
                    )
                }
                options.reportFormat = format
            case "--output":
                index += 1
                guard index < arguments.count else {
                    throw CLIError.missingValue("--output")
                }
                options.outputPath = arguments[index]
            default:
                throw CLIError.unexpectedArgument(argument)
            }

            index += 1
        }

        return options
    }

    static let usageText = """
    Usage:
      WiFiCLI capabilities [--json]
      WiFiCLI scan [--json] [--interface <name>] [--same-lan]
      WiFiCLI analyze [--json] [--interface <name>] [--same-lan]
      WiFiCLI channel-analysis [--json] [--interface <name>] [--same-lan]
      WiFiCLI export --format <json|text> --output <path> [--json] [--interface <name>] [--same-lan]
      WiFiCLI diagnostics [--json] [--interface <name>] [--same-lan]
    """

    static let platformLimitations = [
        "The private `airport` backend is best-effort only: it may be present but still fail on a given macOS release, and it cannot honor `--interface`.",
        "CoreWLAN is the only backend that can target a specific interface; invalid interface overrides fail closed instead of silently falling back, and successful CoreWLAN scans report the resolved interface.",
        "Missing noise, SNR, country-code, or channel-width fields lower confidence instead of being fabricated.",
        "Same-LAN fingerprinting is unavailable in the stock build unless a custom probe implementation is injected.",
        "No explicit physical region is captured in the stock CLI, so China-oriented guidance is compatibility-only and never a legality determination.",
        "6 GHz observations may be surfaced, but ranked 6 GHz planning remains out of scope in this build."
    ]
}
