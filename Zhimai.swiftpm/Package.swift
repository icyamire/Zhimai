// swift-tools-version: 5.9
import PackageDescription
import AppleProductTypes

let package = Package(
    name: "Zhimai",
    platforms: [.iOS("18.0")],
    products: [
        .iOSApplication(
            name: "知脉",
            targets: ["AppModule"],
            bundleIdentifier: "app.zhimai.personal.graphpad",
            displayVersion: "3.0",
            bundleVersion: "3",
            appIcon: .placeholder(icon: .openBook),
            accentColor: .presetColor(.indigo),
            supportedDeviceFamilies: [.pad],
            supportedInterfaceOrientations: [
                .portrait, .landscapeRight, .landscapeLeft,
                .portraitUpsideDown(.when(deviceFamilies: [.pad]))
            ],
            capabilities: [
                .outgoingNetworkConnections(),
                .incomingNetworkConnections()
            ]
        )
    ],
    targets: [.executableTarget(name: "AppModule", path: ".")],
    swiftLanguageVersions: [.v5]
)
