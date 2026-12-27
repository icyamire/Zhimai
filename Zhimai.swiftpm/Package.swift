// swift-tools-version: 5.9

import PackageDescription
import AppleProductTypes

let package = Package(
    name: "Zhimai",
    platforms: [
        .iOS("18.0")
    ],
    products: [
        .iOSApplication(
            name: "Zhimai",
            targets: ["AppModule"],
            bundleIdentifier: "app.zhimai.personal.graphpad",
            displayVersion: "3.0.1",
            bundleVersion: "4",
            appIcon: .placeholder(icon: .openBook),
            accentColor: .presetColor(.indigo),
            supportedDeviceFamilies: [
                .pad
            ],
            supportedInterfaceOrientations: [
                .portrait,
                .landscapeRight,
                .landscapeLeft,
                .portraitUpsideDown(.when(deviceFamilies: [.pad]))
            ],
            capabilities: [
                .incomingNetworkConnections(),
                .outgoingNetworkConnections()
            ]
        )
    ],
    targets: [
        .executableTarget(
            name: "AppModule",
            path: "."
        )
    ]
)
