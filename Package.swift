// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "WIFI_MAC",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .library(name: "WiFiDomain", targets: ["WiFiDomain"]),
        .library(name: "WiFiCapture", targets: ["WiFiCapture"]),
        .library(name: "WiFiAnalysis", targets: ["WiFiAnalysis"]),
        .library(name: "WiFiReports", targets: ["WiFiReports"]),
        .library(name: "WiFiGUI", targets: ["WiFiGUI"]),
        .executable(name: "WiFiCLI", targets: ["WiFiCLI"]),
        .executable(name: "WiFiGUIApp", targets: ["WiFiGUIApp"])
    ],
    targets: [
        .target(
            name: "WiFiDomain"
        ),
        .target(
            name: "WiFiCapture",
            dependencies: ["WiFiDomain"]
        ),
        .target(
            name: "WiFiAnalysis",
            dependencies: ["WiFiDomain"]
        ),
        .target(
            name: "WiFiReports",
            dependencies: ["WiFiDomain", "WiFiAnalysis"]
        ),
        .target(
            name: "WiFiGUI",
            dependencies: ["WiFiDomain", "WiFiAnalysis", "WiFiReports"]
        ),
        .executableTarget(
            name: "WiFiCLI",
            dependencies: ["WiFiCapture", "WiFiAnalysis", "WiFiReports"]
        ),
        .executableTarget(
            name: "WiFiGUIApp",
            dependencies: ["WiFiCapture", "WiFiDomain", "WiFiGUI"]
        ),
        .testTarget(
            name: "WiFiDomainTests",
            dependencies: ["WiFiDomain"]
        ),
        .testTarget(
            name: "WiFiCaptureTests",
            dependencies: ["WiFiCapture", "WiFiDomain"]
        ),
        .testTarget(
            name: "WiFiAnalysisTests",
            dependencies: ["WiFiAnalysis", "WiFiDomain"]
        ),
        .testTarget(
            name: "WiFiCLITests",
            dependencies: ["WiFiCLI", "WiFiDomain"]
        ),
        .testTarget(
            name: "WiFiReportsTests",
            dependencies: ["WiFiReports", "WiFiDomain"]
        ),
        .testTarget(
            name: "WiFiGUITests",
            dependencies: ["WiFiGUI", "WiFiDomain", "WiFiAnalysis", "WiFiReports"]
        )
    ]
)
