// based on the installation_proxy client in https://github.com/jkcoxson/idevice
import Foundation
import RSDCore
import RSDShared

actor InstallationProxyClient: RemoteService {
    static let serviceName = "com.apple.mobile.installation_proxy.shim.remote"

    private let channel: PlistChannel

    init(stream: any ByteStream) async throws {
        channel = PlistChannel(stream: stream)
        try await channel.checkIn()
    }

    nonisolated func close() {
        channel.stream.close()
    }

    func install(packagePath: String, progress: (Int) -> Void) async throws {
        try await channel.send([
            "Command": "Install",
            "ClientOptions": ["PackageType": "Developer"],
            "PackagePath": packagePath
        ])

        while true {
            let response = try await channel.receive()
            if let description = response["ErrorDescription"] as? String {
                throw PlistChannelError.device(description)
            }
            if let percent = response["PercentComplete"] as? Int {
                progress(percent)
            }
            if response["Status"] as? String == "Complete" {
                return
            }
        }
    }
}
