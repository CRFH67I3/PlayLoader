// swift-tools-version: 5.9

import PackageDescription
import AppleProductTypes

let package = Package(
    name: "PlayLoader",
    platforms: [
        .iOS("17.4")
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
        .package(url: "https://github.com/alolaxd/swift-rsd", revision: "5939e229ce165e2a3b3a95e9d75faccc08167dcb"),
        .package(url: "https://github.com/weichsel/ZIPFoundation", exact: "0.9.20"),
        .package(url: "https://github.com/PlayLoader/PlayProxy", revision: "12db66bd3b79fc29fa6eaa98d62cda5b9244fdf0"),
        .package(url: "https://github.com/alolaxd/StosSign", revision: "043886f33430ed2e071bdcd418f4cf3fe953d338"),
        .package(url: "https://github.com/apple/swift-asn1.git", exact: "1.6.0"),
        .package(url: "https://github.com/alolaxd/swift-sock", revision: "3adec58c79295a5fbb4156a0bc91cd017aa84baa"),
        .package(url: "https://github.com/alolaxd/MutexBackport", revision: "cf0b39270c8b5f237c1fbd17614ee6fff5180637")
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
