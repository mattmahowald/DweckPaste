// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "DweckPaste",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "PasteCore"),
        .executableTarget(name: "DweckPaste", dependencies: ["PasteCore"]),
        .executableTarget(name: "PasteCheck", dependencies: ["PasteCore"]),
    ]
)
