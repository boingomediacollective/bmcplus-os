// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "USBMaker",
    platforms: [.macOS(.v13)],
    targets: [
        .target(name: "CDeviceOpen", linkerSettings: [.linkedFramework("Security")]),
        .target(name: "USBMakerCore", dependencies: ["CDeviceOpen"]),
        .target(name: "USBMakerUI", dependencies: ["USBMakerCore"]),
        .executableTarget(name: "BMCUSBMaker", dependencies: ["USBMakerUI"]),
        // Developer tools, never shipped in the app.
        .executableTarget(name: "usbmaker-selftest", dependencies: ["USBMakerCore"]),
        .executableTarget(name: "usbmaker-snapshots", dependencies: ["USBMakerUI"]),
        .testTarget(name: "USBMakerCoreTests", dependencies: ["USBMakerCore"]),
    ]
)
