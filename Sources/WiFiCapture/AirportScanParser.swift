import Foundation
import WiFiDomain

public enum AirportScanParserError: Error, LocalizedError {
    case missingHeader

    public var errorDescription: String? {
        switch self {
        case .missingHeader:
            return "airport scan output does not contain the expected table header."
        }
    }
}

public struct AirportScanParser {
    public init() {}

    public func parse(
        scanOutput: String,
        interfaceName: String?,
        capabilities: CapabilityReport,
        capturedAt: Date = Date()
    ) throws -> ScanSnapshot {
        let lines = scanOutput
            .components(separatedBy: .newlines)
            .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

        guard let headerIndex = lines.firstIndex(where: Self.isHeaderLine(_:)) else {
            throw AirportScanParserError.missingHeader
        }

        let headerLine = lines[headerIndex]
        let columns = try ColumnOffsets(headerLine: headerLine)
        let dataLines = lines.suffix(from: headerIndex + 1)
        var observations: [NetworkObservation] = []
        var warnings: [AnalyzerWarning] = []

        for (index, line) in dataLines.enumerated() {
            let observation = parseRow(
                line: line,
                rowIndex: index,
                columns: columns
            )
            observations.append(observation)
        }

        if observations.contains(where: { !$0.missingFields.isEmpty }) {
            warnings.append(
                AnalyzerWarning(
                    id: "airport-missing-fields",
                    severity: .warning,
                    category: .permissions,
                    summary: "Some airport fields were missing or redacted.",
                    detail: "The airport backend returned incomplete fields for one or more observations, so the snapshot preserves nil values instead of fabricating data."
                )
            )
        }

        return ScanSnapshot(
            capturedAt: capturedAt,
            interfaceName: interfaceName,
            capabilities: capabilities,
            observations: observations,
            warnings: warnings,
            supportedExports: [
                ExportContract(format: "json", includesProvenance: true, includesWarnings: true),
                ExportContract(format: "text", includesProvenance: true, includesWarnings: true)
            ]
        )
    }

    private func parseRow(
        line: String,
        rowIndex: Int,
        columns: ColumnOffsets
    ) -> NetworkObservation {
        let ssidText = columns.slice(column: .ssid, from: line)
        let bssidText = columns.slice(column: .bssid, from: line)
        let rssiText = columns.slice(column: .rssi, from: line)
        let channelText = columns.slice(column: .channel, from: line)
        let htText = columns.slice(column: .ht, from: line)
        let countryCodeText = columns.slice(column: .countryCode, from: line)
        let securityText = columns.slice(column: .security, from: line)

        let ssid = ssidText.normalizedAirportValue
        let bssid = bssidText.normalizedAirportValue
        let rssi = Int(rssiText)
        let primaryChannel = Self.parsePrimaryChannel(channelText)
        let band = WiFiBand.from(channel: primaryChannel)

        var missingFields: [MissingField] = []
        if ssid == nil {
            missingFields.append(
                MissingField(
                    field: .ssid,
                    reason: .redacted,
                    detail: "airport did not expose an SSID value for this network."
                )
            )
        }
        if bssid == nil {
            missingFields.append(
                MissingField(
                    field: .bssid,
                    reason: .redacted,
                    detail: "airport did not expose a BSSID value for this network."
                )
            )
        }
        missingFields.append(
            MissingField(
                field: .noise,
                reason: .notReported,
                detail: "airport scans do not expose per-network noise measurements."
            )
        )
        missingFields.append(
            MissingField(
                field: .channelWidth,
                reason: .notReported,
                detail: "airport scan output does not report channel width per network."
            )
        )
        if primaryChannel == nil {
            missingFields.append(
                MissingField(
                    field: .primaryChannel,
                    reason: .notReported,
                    detail: "airport scan output did not contain a parseable primary channel."
                )
            )
        }
        if band == nil || band == .unknown {
            missingFields.append(
                MissingField(
                    field: .band,
                    reason: .notReported,
                    detail: "Band could not be derived from the reported channel. Low-numbered 6 GHz channels remain ambiguous when airport does not expose width or frequency data."
                )
            )
        }
        if securityText.normalizedAirportValue == nil {
            missingFields.append(
                MissingField(
                    field: .security,
                    reason: .notReported,
                    detail: "airport did not report the security summary for this network."
                )
            )
        }
        missingFields.append(
            MissingField(
                field: .snr,
                reason: .notReported,
                detail: "SNR cannot be derived without a noise measurement."
            )
        )

        let source = SourceProvenance(
            backend: .airport,
            detail: "Parsed from private airport scan output."
        )

        return NetworkObservation(
            id: bssid ?? "airport-\(rowIndex)",
            ssid: ssid,
            bssid: bssid,
            rssi: rssi,
            noise: nil,
            snr: nil,
            band: band,
            primaryChannel: primaryChannel,
            channelWidth: nil,
            countryCode: countryCodeText.normalizedAirportValue,
            security: securityText.normalizedAirportValue,
            isHTEnabled: Self.parseHT(htText),
            source: source,
            missingFields: missingFields
        )
    }

    private static func isHeaderLine(_ line: String) -> Bool {
        line.contains("BSSID") && line.contains("RSSI") && line.contains("CHANNEL")
    }

    private static func parsePrimaryChannel(_ text: String) -> Int? {
        let prefix = text.prefix(while: \.isNumber)
        guard !prefix.isEmpty else {
            return nil
        }
        return Int(prefix)
    }

    private static func parseHT(_ text: String) -> Bool? {
        switch text.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() {
        case "Y":
            return true
        case "N":
            return false
        default:
            return nil
        }
    }
}

private struct ColumnOffsets {
    enum Column {
        case ssid
        case bssid
        case rssi
        case channel
        case ht
        case countryCode
        case security
    }

    let bssid: Int
    let rssi: Int
    let channel: Int
    let ht: Int
    let countryCode: Int
    let security: Int

    init(headerLine: String) throws {
        guard
            let bssid = headerLine.range(of: "BSSID")?.lowerBound.utf16Offset(in: headerLine),
            let rssi = headerLine.range(of: "RSSI")?.lowerBound.utf16Offset(in: headerLine),
            let channel = headerLine.range(of: "CHANNEL")?.lowerBound.utf16Offset(in: headerLine),
            let ht = headerLine.range(of: "HT")?.lowerBound.utf16Offset(in: headerLine),
            let countryCode = headerLine.range(of: "CC")?.lowerBound.utf16Offset(in: headerLine),
            let security = headerLine.range(of: "SECURITY")?.lowerBound.utf16Offset(in: headerLine)
        else {
            throw AirportScanParserError.missingHeader
        }

        self.bssid = bssid
        self.rssi = rssi
        self.channel = channel
        self.ht = ht
        self.countryCode = countryCode
        self.security = security
    }

    func slice(column: Column, from line: String) -> String {
        let lowerBound: Int
        let upperBound: Int?

        switch column {
        case .ssid:
            lowerBound = 0
            upperBound = bssid
        case .bssid:
            lowerBound = bssid
            upperBound = rssi
        case .rssi:
            lowerBound = rssi
            upperBound = channel
        case .channel:
            lowerBound = channel
            upperBound = ht
        case .ht:
            lowerBound = ht
            upperBound = countryCode
        case .countryCode:
            lowerBound = countryCode
            upperBound = security
        case .security:
            lowerBound = security
            upperBound = nil
        }

        let nsLine = line as NSString
        guard lowerBound < nsLine.length else {
            return ""
        }

        let end = min(upperBound ?? nsLine.length, nsLine.length)
        guard end > lowerBound else {
            return ""
        }

        let range = NSRange(location: lowerBound, length: end - lowerBound)
        return nsLine.substring(with: range).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

private extension String {
    var normalizedAirportValue: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return nil
        }

        switch trimmed {
        case "--", "(null)", "<hidden>":
            return nil
        default:
            return trimmed
        }
    }
}
