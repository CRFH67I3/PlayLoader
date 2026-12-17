// to user: PlayLoader may take a while to start, so wait for it to start in App Preview then click Run
// if you must redo this for whatever reason, click "Delete App Data and Restart"
// - astris <3
import SwiftUI

@main
struct PlayLoaderApp: App {
    init() {
        Log.add("PlayLoader \(UpdateChecker.version) (\(UpdateChecker.build)) starting", .app)
        Log.add("device \(Log.deviceModel), \(ProcessInfo.processInfo.operatingSystemVersionString)", .app)
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .tint(Theme.accent)
        }
    }
}
