// swift-tools-version:5.10
// Brume — la radio changée en nappes, app macOS native (SwiftUI + Accelerate).
import PackageDescription

let package = Package(
    name: "Brume",
    platforms: [.macOS("12.3")],
    targets: [.executableTarget(name: "Brume", path: "Sources/Brume")]
)
