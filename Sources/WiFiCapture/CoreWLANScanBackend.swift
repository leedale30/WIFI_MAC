import Foundation
import WiFiDomain

#if canImport(CoreWLAN)
import CoreWLAN
#endif

public struct CoreWLANObservation: Sendable, Hashable {
    public let ssid: String?
    public let bssid: String?
    public let rssi: Int?
    public let noise: Int?
    public let channel: Int?
    public let channelWidth: WiFiChannelWidth?
    public let countryCode: String?
    public let security: String?

    public init(
        ssid: String?,
        bssid: String?,
        rssi: Int?,
        noise: Int?,
        channel: Int?,
        channelWidth: WiFiChannelWidth?,
        countryCode: String?,
        security: String?
    ) {
        self.ssid = ssid
        self.bssid = bssid
        self.rssi = rssi
        self.noise = noise
        self.channel = channel
        self.channelWidth = channelWidth
        self.countryCode = countryCode
        self.security = security
    }
}

public struct CoreWLANScanResult: Sendable, Hashable {
    public let interfaceName: String?
    public let observations: [CoreWLANObservation]

    public init(interfaceName: String?, observations: [CoreWLANObservation]) {
        self.interfaceName = interfaceName
        self.observations = observations
    }
}

public protocol CoreWLANProviding {
    func scan(interfaceName: String?) throws -> CoreWLANScanResult
}

public struct CoreWLANScanBackend: ScanBackend {
    private let provider: CoreWLANProviding

    public init(provider: CoreWLANProviding = SystemCoreWLANProvider()) {
        self.provider = provider
    }

    public func scan(interfaceName: String?, capabilities: CapabilityReport) throws -> ScanSnapshot {
        let result = try provider.scan(interfaceName: interfaceName)
        let rows = result.observations
        let observations = rows.enumerated().map { index, row in
            var missingFields: [MissingField] = []

            if row.ssid == nil {
                missingFields.append(
                    MissingField(
                        field: .ssid,
                        reason: .redacted,
                        detail: "CoreWLAN did not expose the SSID for this network."
                    )
                )
            }
            if row.bssid == nil {
                missingFields.append(
                    MissingField(
                        field: .bssid,
                        reason: .redacted,
                        detail: "CoreWLAN did not expose the BSSID for this network."
                    )
                )
            }
            if row.channel == nil {
                missingFields.append(
                    MissingField(
                        field: .primaryChannel,
                        reason: .notReported,
                        detail: "CoreWLAN did not expose a primary channel."
                    )
                )
            }
            if row.channelWidth == nil {
                missingFields.append(
                    MissingField(
                        field: .channelWidth,
                        reason: .notReported,
                        detail: "CoreWLAN did not expose the channel width."
                    )
                )
            }
            if row.security == nil {
                missingFields.append(
                    MissingField(
                        field: .security,
                        reason: .notReported,
                        detail: "CoreWLAN did not expose a security summary."
                    )
                )
            }

            let snr = Self.deriveSNR(rssi: row.rssi, noise: row.noise)
            if snr == nil {
                missingFields.append(
                    MissingField(
                        field: .snr,
                        reason: .notReported,
                        detail: "SNR could not be derived because RSSI or noise was missing."
                    )
                )
            }

            return NetworkObservation(
                id: row.bssid ?? "corewlan-\(index)",
                ssid: row.ssid,
                bssid: row.bssid,
                rssi: row.rssi,
                noise: row.noise,
                snr: snr,
                band: WiFiBand.from(channel: row.channel, channelWidth: row.channelWidth),
                primaryChannel: row.channel,
                channelWidth: row.channelWidth,
                countryCode: row.countryCode,
                security: row.security,
                isHTEnabled: row.channelWidth.map { $0 != .mhz20 && $0 != .unknown },
                source: SourceProvenance(
                    backend: .coreWLAN,
                    detail: "Collected from the public CoreWLAN framework fallback path."
                ),
                missingFields: missingFields
            )
        }

        let warnings: [AnalyzerWarning] = observations.contains(where: { !$0.missingFields.isEmpty }) ? [
            AnalyzerWarning(
                id: "corewlan-missing-fields",
                severity: .warning,
                category: .permissions,
                summary: "Some CoreWLAN fields were missing or redacted.",
                detail: "The CoreWLAN fallback preserved missing values rather than synthesizing Wi-Fi fields that were not reported by macOS."
            )
        ] : []

        return ScanSnapshot(
            capturedAt: Date(),
            interfaceName: result.interfaceName,
            capabilities: capabilities,
            observations: observations,
            warnings: warnings,
            supportedExports: [
                ExportContract(format: "json", includesProvenance: true, includesWarnings: true),
                ExportContract(format: "text", includesProvenance: true, includesWarnings: true)
            ]
        )
    }

    private static func deriveSNR(rssi: Int?, noise: Int?) -> Int? {
        guard let rssi, let noise else {
            return nil
        }
        return rssi - noise
    }
}

public struct SystemCoreWLANProvider: CoreWLANProviding {
    public init() {}

    public func scan(interfaceName: String?) throws -> CoreWLANScanResult {
        #if canImport(CoreWLAN)
        let client = CWWiFiClient.shared()
        let resolvedInterface = try resolveInterface(client: client, interfaceName: interfaceName)
        let networks = try resolvedInterface.interface.scanForNetworks(withSSID: nil, includeHidden: true)
        var observations: [CoreWLANObservation] = []

        for network in networks {
            let channel = network.wlanChannel.map { Int($0.channelNumber) }
            let channelWidthRawValue = Int(network.wlanChannel?.channelWidth.rawValue ?? 0)
            let channelWidth = Self.mapChannelWidth(channelWidthRawValue)

            observations.append(
                CoreWLANObservation(
                    ssid: network.ssid,
                    bssid: network.bssid,
                    rssi: Int(network.rssiValue),
                    noise: Int(network.noiseMeasurement),
                    channel: channel,
                    channelWidth: channelWidth,
                    countryCode: network.countryCode,
                    security: nil
                )
            )
        }

        return CoreWLANScanResult(
            interfaceName: resolvedInterface.interfaceName,
            observations: observations
        )
        #else
        throw WiFiCaptureError.backendUnavailable("CoreWLAN is not available in this build.")
        #endif
    }

    #if canImport(CoreWLAN)
    private struct ResolvedInterface {
        let interfaceName: String?
        let interface: CWInterface
    }

    private func resolveInterface(client: CWWiFiClient, interfaceName: String?) throws -> ResolvedInterface {
        if let interfaceName {
            guard let interface = client.interface(withName: interfaceName) else {
                throw WiFiCaptureError.scanFailed(
                    "The requested Wi-Fi interface '\(interfaceName)' is not available for CoreWLAN scanning."
                )
            }

            return ResolvedInterface(
                interfaceName: interface.interfaceName ?? interfaceName,
                interface: interface
            )
        }

        if let firstInterface = client.interfaces()?.first {
            return ResolvedInterface(
                interfaceName: firstInterface.interfaceName,
                interface: firstInterface
            )
        }

        throw WiFiCaptureError.scanFailed("No Wi-Fi interface is available for CoreWLAN scanning.")
    }
    #endif

    private static func mapChannelWidth(_ rawValue: Int) -> WiFiChannelWidth? {
        switch rawValue {
        case 1:
            return .mhz20
        case 2:
            return .mhz40
        case 3:
            return .mhz80
        case 4:
            return .mhz160
        default:
            return nil
        }
    }
}
