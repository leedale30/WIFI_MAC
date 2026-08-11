import SwiftUI
import UniformTypeIdentifiers
import WiFiAnalysis
import WiFiDomain

public struct WiFiGUIRootView: View {
    private let snapshot: ScanSnapshot?
    private let history: [ScanSnapshot]
    private let capabilityReport: CapabilityReport?
    private let title: String
    private let onRunFirstScan: (() -> Void)?

    @State private var selectedSection: WiFiGUISection
    @State private var selectedObservationID: String?
    @State private var showsInspector: Bool
    @State private var isExporting: Bool
    @State private var exportDocument: WiFiGUIExportDocument
    @State private var exportFilename: String
    @State private var exportContentType: UTType
    @State private var exportErrorMessage: String?

    public init(
        snapshot: ScanSnapshot? = nil,
        history: [ScanSnapshot] = [],
        capabilityReport: CapabilityReport? = nil,
        title: String = "Wi-Fi Analyzer",
        onRunFirstScan: (() -> Void)? = nil
    ) {
        self.snapshot = snapshot
        self.history = history
        self.capabilityReport = capabilityReport
        self.title = title
        self.onRunFirstScan = onRunFirstScan
        _selectedSection = State(initialValue: .dashboard)
        _selectedObservationID = State(initialValue: snapshot?.observations.max { lhs, rhs in
            (lhs.rssi ?? Int.min) < (rhs.rssi ?? Int.min)
        }?.id)
        _showsInspector = State(initialValue: true)
        _isExporting = State(initialValue: false)
        _exportDocument = State(
            initialValue: WiFiGUIExportDocument(
                payload: WiFiGUIExportPayload(format: .text, filename: "wifi-analysis.txt", text: "")
            )
        )
        _exportFilename = State(initialValue: "wifi-analysis.txt")
        _exportContentType = State(initialValue: .plainText)
        _exportErrorMessage = State(initialValue: nil)
    }

    public var body: some View {
        let context = WiFiGUIContext(
            snapshot: snapshot,
            history: history,
            capabilityReport: capabilityReport
        )

        Group {
            if let emptyState = context.emptyState {
                firstLaunchView(emptyState: emptyState, capabilities: context.effectiveCapabilities)
            } else {
                loadedView(context: context)
            }
        }
        .toolbar {
            ToolbarItemGroup {
                if onRunFirstScan != nil {
                    Button(snapshot == nil ? "Run First Scan" : "Run Scan") {
                        onRunFirstScan?()
                    }
                    .buttonStyle(.borderedProminent)
                }

                Button(WiFiGUIExportFormat.json.title) {
                    beginExport(format: .json, context: context)
                }
                .disabled(context.report == nil)

                Button(WiFiGUIExportFormat.text.title) {
                    beginExport(format: .text, context: context)
                }
                .disabled(context.report == nil)

                Button(showsInspector ? "Hide Inspector" : "Show Inspector") {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        showsInspector.toggle()
                    }
                }
                .disabled(context.report == nil)
            }
        }
        .fileExporter(
            isPresented: $isExporting,
            document: exportDocument,
            contentType: exportContentType,
            defaultFilename: exportFilename
        ) { result in
            if case .failure(let error) = result {
                exportErrorMessage = error.localizedDescription
            }
        }
        .alert(
            "Export Failed",
            isPresented: Binding(
                get: { exportErrorMessage != nil },
                set: { isPresented in
                    if !isPresented {
                        exportErrorMessage = nil
                    }
                }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(exportErrorMessage ?? "The export could not be created.")
        }
    }
}

private extension WiFiGUIRootView {
    func loadedView(context: WiFiGUIContext) -> some View {
        NavigationSplitView {
            List(WiFiGUISection.allCases, selection: $selectedSection) { section in
                Label(section.title, systemImage: section.systemImage)
                    .tag(section)
            }
            .navigationTitle(title)
            .navigationSplitViewColumnWidth(min: 220, ideal: 240, max: 280)
        } detail: {
            HSplitView {
                sectionView(context: context)
                    .frame(minWidth: 760, maxWidth: .infinity, maxHeight: .infinity)

                if showsInspector {
                    inspectorView(context: context)
                        .frame(minWidth: 280, idealWidth: 320, maxWidth: 360, maxHeight: .infinity)
                }
            }
        }
        .onAppear {
            if selectedObservationID == nil {
                selectedObservationID = context.sortedObservations.first?.id
            }
        }
        .onChange(of: context.sortedObservations.map(\.id)) { _ in
            if selectedObservationID == nil {
                selectedObservationID = context.sortedObservations.first?.id
            }
        }
    }

    func firstLaunchView(
        emptyState: WiFiGUIEmptyState,
        capabilities: CapabilityReport?
    ) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                placeholderPanel(
                    title: emptyState.title,
                    message: emptyState.message,
                    systemImage: emptyState.kind == .capabilityUnavailable ? "wifi.exclamationmark" : "wifi.slash"
                )

                if let onRunFirstScan {
                    Button("Run First Scan") {
                        onRunFirstScan()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                }

                GroupBox("Why The App Is Empty") {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(emptyState.details, id: \.self) { detail in
                            Label(detail, systemImage: "info.circle")
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                if let capabilities {
                    GroupBox("Detected Capabilities") {
                        VStack(alignment: .leading, spacing: 12) {
                            capabilityRow(
                                name: capabilities.airport.name,
                                state: capabilities.airport.state,
                                detail: capabilities.airport.detail,
                                path: capabilities.airport.path
                            )
                            capabilityRow(
                                name: capabilities.coreWLAN.name,
                                state: capabilities.coreWLAN.state,
                                detail: capabilities.coreWLAN.detail,
                                path: capabilities.coreWLAN.path
                            )

                            ForEach(capabilities.diagnostics, id: \.name) { capability in
                                capabilityRow(
                                    name: capability.name,
                                    state: capability.state,
                                    detail: capability.detail,
                                    path: capability.path
                                )
                            }

                            LabeledContent("Preferred backend") {
                                Text(capabilities.recommendedBackend?.rawValue ?? "None")
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .navigationTitle(title)
    }

    @ViewBuilder
    func sectionView(context: WiFiGUIContext) -> some View {
        switch selectedSection {
        case .dashboard:
            dashboardView(context: context)
        case .networks:
            networksView(context: context)
        case .channels:
            channelsView(context: context)
        case .history:
            historyView(context: context)
        }
    }

    func dashboardView(context: WiFiGUIContext) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if let report = context.report, let analysis = context.analysis {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 180), spacing: 16)], spacing: 16) {
                        metricCard(title: "Observed Networks", value: "\(report.summary.networkCount)", detail: report.summary.interfaceName ?? "Interface unknown", systemImage: "wifi")
                        metricCard(title: "Strongest RSSI", value: valueText(report.summary.strongestRSSI, suffix: " dBm"), detail: "Best visible signal", systemImage: "dot.radiowaves.left.and.right")
                        metricCard(title: "Confidence", value: percentText(report.summary.confidence), detail: report.summary.confidenceLevel.rawValue.capitalized, systemImage: "checkmark.shield")
                        metricCard(title: "Stability", value: percentText(report.summary.stabilityScore), detail: "Repeated-scan consistency", systemImage: "waveform.path")
                        metricCard(title: "Region", value: analysis.regionResolution.inferredCountryCode ?? "Unknown", detail: analysis.regionResolution.notes.first ?? "No region notes", systemImage: "globe")
                        metricCard(title: "Top Channel", value: analysis.recommendations.first?.channel.map(String.init) ?? "n/a", detail: analysis.recommendations.first?.band?.rawValue ?? "No recommendation", systemImage: "point.topleft.down.curvedto.point.bottomright.up")
                    }

                    GroupBox("Top Findings") {
                        VStack(alignment: .leading, spacing: 12) {
                            if let recommendation = analysis.recommendations.first {
                                Label(recommendation.title, systemImage: "star.fill")
                                    .font(.headline)
                                ForEach(recommendation.reasons, id: \.self) { reason in
                                    Text(reason)
                                        .foregroundStyle(.secondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            } else {
                                Text("No ranked recommendation is available for the current snapshot.")
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    GroupBox("Warnings & Evidence") {
                        VStack(alignment: .leading, spacing: 12) {
                            if analysis.warnings.isEmpty {
                                Text("No warnings are active for this snapshot.")
                                    .foregroundStyle(.secondary)
                            } else {
                                ForEach(Array(analysis.warnings.prefix(5)), id: \.id) { warning in
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(warning.summary)
                                            .font(.headline)
                                        Text(warning.detail)
                                            .foregroundStyle(.secondary)
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                }
                            }

                            if !analysis.merlinEvidence.isEmpty {
                                Divider()
                                ForEach(analysis.merlinEvidence, id: \.summary) { evidence in
                                    Label(
                                        "\(merlinLabel(for: evidence.kind)): \(evidence.summary) (\(percentText(evidence.confidence)))",
                                        systemImage: "router"
                                    )
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    GroupBox("Scope Limits") {
                        VStack(alignment: .leading, spacing: 10) {
                            ForEach(context.scopeLimitations, id: \.self) { limitation in
                                Label(limitation, systemImage: "exclamationmark.triangle")
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    func networksView(context: WiFiGUIContext) -> some View {
        Table(context.sortedObservations, selection: $selectedObservationID) {
            TableColumn("Network") { observation in
                VStack(alignment: .leading, spacing: 2) {
                    Text(observation.ssid ?? "Hidden network")
                        .lineLimit(1)
                    Text(observation.bssid ?? observation.id)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .accessibilityElement(children: .combine)
            }

            TableColumn("Band") { observation in
                Text(observation.band?.rawValue ?? "Unknown")
            }

            TableColumn("Channel") { observation in
                Text(observation.primaryChannel.map(String.init) ?? "n/a")
            }

            TableColumn("RSSI") { observation in
                Text(valueText(observation.rssi, suffix: " dBm"))
            }

            TableColumn("SNR") { observation in
                Text(valueText(context.metricsByObservationID[observation.id]?.derivedSNR ?? observation.snr, suffix: " dB"))
            }

            TableColumn("Source") { observation in
                Text(observation.source.backend.rawValue)
            }
        }
        .tableStyle(.bordered(alternatesRowBackgrounds: true))
        .navigationTitle("Networks")
    }

    func channelsView(context: WiFiGUIContext) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if let assessments = context.analysis?.channelAssessments {
                    ForEach(Dictionary(grouping: assessments, by: \.band).keys.sorted { $0.rawValue < $1.rawValue }, id: \.rawValue) { band in
                        GroupBox(band.rawValue) {
                            VStack(alignment: .leading, spacing: 10) {
                                ForEach(assessments.filter { $0.band == band }.prefix(6), id: \.channel) { assessment in
                                    VStack(alignment: .leading, spacing: 4) {
                                        HStack {
                                            Text("Channel \(assessment.channel)")
                                                .font(.headline)
                                            Spacer()
                                            Text(String(format: "%.1f", assessment.score))
                                                .monospacedDigit()
                                        }
                                        Text("Width: \(assessment.recommendedWidth.rawValue) • Interferers: \(assessment.interfererCount) • DFS: \(assessment.isDFS ? "Yes" : "No")")
                                            .font(.subheadline)
                                            .foregroundStyle(.secondary)
                                        ForEach(assessment.reasons, id: \.self) { reason in
                                            Text(reason)
                                                .font(.subheadline)
                                                .fixedSize(horizontal: false, vertical: true)
                                        }
                                    }
                                    if assessment.channel != assessments.filter({ $0.band == band }).prefix(6).last?.channel {
                                        Divider()
                                    }
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    func historyView(context: WiFiGUIContext) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if context.comparisons.isEmpty {
                    placeholderPanel(
                        title: "No Comparison History",
                        message: "Pass earlier snapshots into the shared GUI root view to compare confidence, stability, and recommendation changes over time.",
                        systemImage: "clock.badge.exclamationmark"
                    )
                } else {
                    ForEach(context.comparisons) { comparison in
                        GroupBox {
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Text(comparison.capturedAt.formatted(date: .abbreviated, time: .shortened))
                                        .font(.headline)
                                    Spacer()
                                    if comparison.recommendationChanged {
                                        Text("Recommendation Changed")
                                            .font(.caption)
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 4)
                                            .background(.orange.opacity(0.15), in: Capsule())
                                    } else {
                                        Text("Recommendation Stable")
                                            .font(.caption)
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 4)
                                            .background(.green.opacity(0.15), in: Capsule())
                                    }
                                }

                                Text(comparison.summary)
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)

                                HStack {
                                    comparisonDelta(title: "Networks", value: comparison.networkDelta)
                                    comparisonDelta(title: "Confidence", value: Int((comparison.confidenceDelta * 100).rounded()))
                                    comparisonDelta(title: "Stability", value: Int((comparison.stabilityDelta * 100).rounded()))
                                }

                                Divider()
                                LabeledContent("Previous top recommendation") {
                                    Text(comparison.previousRecommendation)
                                }
                                LabeledContent("Current top recommendation") {
                                    Text(comparison.currentRecommendation)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    func inspectorView(context: WiFiGUIContext) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Inspector")
                    .font(.title3)
                    .fontWeight(.semibold)

                if let observation = context.sortedObservations.first(where: { $0.id == selectedObservationID }) {
                    networkInspector(observation: observation, context: context)
                } else if let report = context.report, let analysis = context.analysis {
                    GroupBox("Current Snapshot") {
                        VStack(alignment: .leading, spacing: 8) {
                            LabeledContent("Captured") {
                                Text(report.summary.capturedAt.formatted(date: .abbreviated, time: .shortened))
                            }
                            LabeledContent("Warnings") {
                                Text("\(analysis.warnings.count)")
                            }
                            LabeledContent("Top recommendation") {
                                Text(analysis.recommendations.first?.title ?? "No recommendation")
                                    .multilineTextAlignment(.trailing)
                            }
                            if let firstNote = analysis.regionResolution.notes.first {
                                Text(firstNote)
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(.background)
    }

    func networkInspector(
        observation: NetworkObservation,
        context: WiFiGUIContext
    ) -> some View {
        let metrics = context.metricsByObservationID[observation.id]
        let relatedWarnings = (context.analysis?.warnings ?? []).filter { warning in
            if let channel = observation.primaryChannel, warning.affectedChannels.contains(channel) {
                return true
            }

            let identifiers = [observation.id, observation.ssid, observation.bssid].compactMap { $0?.lowercased() }
            let evidence = warning.evidence.joined(separator: " ").lowercased()
            return identifiers.contains(where: { evidence.contains($0) })
        }
        let relatedRecommendations = (context.analysis?.recommendations ?? []).filter {
            $0.band == observation.band
        }

        return VStack(alignment: .leading, spacing: 16) {
            GroupBox("Selected Network") {
                VStack(alignment: .leading, spacing: 8) {
                    Text(observation.ssid ?? "Hidden network")
                        .font(.headline)
                    Text(observation.bssid ?? observation.id)
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    LabeledContent("Band") { Text(observation.band?.rawValue ?? "Unknown") }
                    LabeledContent("Channel") { Text(observation.primaryChannel.map(String.init) ?? "n/a") }
                    LabeledContent("Width") { Text(observation.channelWidth?.rawValue ?? "Unknown") }
                    LabeledContent("Security") { Text(observation.security ?? "Unknown") }
                    LabeledContent("Source") { Text(observation.source.backend.rawValue) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            GroupBox("Metrics") {
                VStack(alignment: .leading, spacing: 8) {
                    LabeledContent("RSSI") { Text(valueText(observation.rssi, suffix: " dBm")) }
                    LabeledContent("Noise") { Text(valueText(observation.noise, suffix: " dBm")) }
                    LabeledContent("SNR") { Text(valueText(metrics?.derivedSNR ?? observation.snr, suffix: " dB")) }
                    LabeledContent("Overlap pressure") { Text(metrics.map { String(format: "%.2f", $0.overlapPressure) } ?? "n/a") }
                    LabeledContent("Composite score") { Text(metrics.map { String(format: "%.2f", $0.compositeScore) } ?? "n/a") }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            if !relatedWarnings.isEmpty {
                GroupBox("Related Warnings") {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(relatedWarnings, id: \.id) { warning in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(warning.summary)
                                    .font(.headline)
                                Text(warning.detail)
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }

            if !relatedRecommendations.isEmpty {
                GroupBox("Recommendation Context") {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(Array(relatedRecommendations.prefix(3)), id: \.title) { recommendation in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(recommendation.title)
                                    .font(.headline)
                                ForEach(recommendation.reasons, id: \.self) { reason in
                                    Text(reason)
                                        .foregroundStyle(.secondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }

            if !observation.missingFields.isEmpty {
                GroupBox("Missing Fields") {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(observation.missingFields, id: \.field.rawValue) { field in
                            Text("\(field.field.rawValue): \(field.detail)")
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    @ViewBuilder
    func capabilityRow(
        name: String,
        state: CapabilityState,
        detail: String,
        path: String?
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(name)
                    .font(.headline)
                Spacer()
                Text(state.rawValue.capitalized)
                    .font(.caption)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(capabilityColor(for: state).opacity(0.15), in: Capsule())
            }

            Text(detail)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if let path {
                Text(path)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
        }
    }

    @ViewBuilder
    func placeholderPanel(
        title: String,
        message: String,
        systemImage: String
    ) -> some View {
        VStack(spacing: 10) {
            Image(systemName: systemImage)
                .font(.system(size: 30))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text(title)
                .font(.title3)
                .fontWeight(.semibold)
            Text(message)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
        .padding(24)
        .background(.quaternary.opacity(0.3), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    func metricCard(
        title: String,
        value: String,
        detail: String,
        systemImage: String
    ) -> some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 8) {
                Label(title, systemImage: systemImage)
                    .font(.headline)
                Text(value)
                    .font(.title2)
                    .monospacedDigit()
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 4)
        }
    }

    @ViewBuilder
    func comparisonDelta(title: String, value: Int) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value == 0 ? "0" : "\(value > 0 ? "+" : "")\(value)")
                .font(.headline)
                .foregroundStyle(value > 0 ? .green : (value < 0 ? .orange : .primary))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    func beginExport(format: WiFiGUIExportFormat, context: WiFiGUIContext) {
        do {
            let payload = try context.exportPayload(format: format)
            exportDocument = WiFiGUIExportDocument(payload: payload)
            exportFilename = payload.filename
            exportContentType = payload.format.contentType
            isExporting = true
        } catch {
            exportErrorMessage = error.localizedDescription
        }
    }

    func percentText(_ value: Double) -> String {
        "\(Int((value * 100).rounded()))%"
    }

    func valueText(_ value: Int?, suffix: String = "") -> String {
        guard let value else {
            return "n/a"
        }
        return "\(value)\(suffix)"
    }

    func capabilityColor(for state: CapabilityState) -> Color {
        switch state {
        case .available:
            return .green
        case .optional:
            return .orange
        case .unavailable:
            return .red
        }
    }

    func merlinLabel(for kind: MerlinEvidenceKind) -> String {
        switch kind {
        case .confirmedMerlin:
            return "Confirmed Merlin"
        case .vendorHint:
            return "ASUS vendor hint"
        case .topologyHint:
            return "Topology hint"
        }
    }
}
