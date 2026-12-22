// swift-tools-version: 5.9

import PackageDescription
import AppleProductTypes

let package = Package(
    name: "PlayLoader",
    platforms: [
        .iOS("18.0")
    ],
    products: [
        .iOSApplication(
            name: "PlayLoader",
            targets: ["PlayLoader"],
            bundleIdentifier: "com.playloader.playloader",
            displayVersion: "0.3.0",
            bundleVersion: "1",
            appIcon: .asset("AppIcon"),
            accentColor: .presetColor(.teal),
            supportedDeviceFamilies: [
                .pad,
                .phone
            ],
            supportedInterfaceOrientations: [
                .portrait,
                .landscapeRight,
                .landscapeLeft,
                .portraitUpsideDown(.when(deviceFamilies: [.pad]))
            ],
            capabilities: [
                .localNetwork(
                    purposeString: "PlayLoader pairs with your devices and installs apps over the local network.",
                    bonjourServiceTypes: ["_remotepairing-pairable-host._tcp", "_remotepairing._tcp"]
                ),
                .incomingNetworkConnections(),
                .outgoingNetworkConnections()
            ],
            additionalInfoPlistContentFilePath: "AdditionalInfo.plist"
        )
    ],
    dependencies: [
        .package(url: "https://github.com/IntelRyzenYT/swift-rsd", exact: "0.1.2"),
        .package(url: "https://github.com/weichsel/ZIPFoundation", exact: "0.9.20"),
        .package(url: "https://github.com/PlayLoader/PlayProxy", revision: "d9ed1e40551d1aed6fcf96032707bd6e7b9735db"),
        .package(url: "https://github.com/stossy11/StosSign", exact: "0.0.7")
    ],
    targets: [
        .executableTarget(
            name: "PlayLoader",
            dependencies: [
                .product(name: "RSD", package: "swift-rsd"),
                .product(name: "ZIPFoundation", package: "ZIPFoundation"),
                .product(name: "PlayProxy", package: "PlayProxy"),
                .product(name: "StosSign", package: "StosSign"),
                .product(name: "StosSign_Anisette", package: "StosSign"),
                .product(name: "StosSign_CodeSign", package: "StosSign")
            ],
            path: "Sources"
        )
    ]
)
