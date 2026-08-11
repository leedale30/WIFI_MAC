import SwiftUI
import WiFiCapture
import WiFiDomain
import WiFiGUI

@main
struct WiFiGUIApp: App {
    @StateObject private var model = WiFiGUIHostModel()

    var body: some Scene {
        WindowGroup("Wi-Fi Analyzer") {
            WiFiGUIHostView(model: model)
        }
        .defaultSize(width: 1280, height: 840)
    }
}

private struct WiFiGUIHostView: View {
    @ObservedObject var model: WiFiGUIHostModel

    var body: some View {
        WiFiGUIRootView(
            snapshot: model.snapshot,
            history: model.history,
            capabilityReport: model.capabilityReport,
            title: "Wi-Fi Analyzer",
            onRunFirstScan: model.runScan
        )
        .overlay(alignment: .bottomTrailing) {
            if model.isScanning {
                ProgressView("Scanning...")
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(.regularMaterial, in: Capsule())
                    .padding(18)
            }
        }
        .alert(
            "Scan Failed",
            isPresented: Binding(
                get: { model.scanErrorMessage != nil },
                set: { isPresented in
                    if !isPresented {
                        model.scanErrorMessage = nil
                    }
                }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.scanErrorMessage ?? "The scan could not be completed.")
        }
    }
}

@MainActor
private final class WiFiGUIHostModel: ObservableObject {
    @Published private(set) var snapshot: ScanSnapshot?
    @Published private(set) var history: [ScanSnapshot] = []
    @Published private(set) var capabilityReport: CapabilityReport?
    @Published private(set) var isScanning = false
    @Published var scanErrorMessage: String?

    init() {
        capabilityReport = WiFiCapabilityDetector().detect()
    }

    func runScan() {
        guard !isScanning else {
            return
        }

        isScanning = true
        scanErrorMessage = nil
        capabilityReport = WiFiCapabilityDetector().detect()

        Task {
            do {
                let snapshot = try await Task.detached(priority: .userInitiated) {
                    try WiFiAcquisitionService().scan()
                }.value

                if let existingSnapshot = self.snapshot {
                    self.history.insert(existingSnapshot, at: 0)
                }

                self.snapshot = snapshot
                self.capabilityReport = snapshot.capabilities
            } catch {
                self.capabilityReport = WiFiCapabilityDetector().detect()
                self.scanErrorMessage = error.localizedDescription
            }

            self.isScanning = false
        }
    }
}
