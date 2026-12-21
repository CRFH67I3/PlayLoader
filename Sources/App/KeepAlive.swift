import AVFoundation
import UIKit

@MainActor
final class KeepAlive {
    static let shared = KeepAlive()

    private var engine = AVAudioEngine()
    private var player = AVAudioPlayerNode()
    private var running = false
    private var healthCheck: Timer?
    private var backgroundTask: UIBackgroundTaskIdentifier = .invalid

    private init() {
        NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.recover() }
        }
        NotificationCenter.default.addObserver(
            forName: AVAudioSession.mediaServicesWereResetNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.running else { return }
                self.startEngine()
            }
        }
    }

    static var backgroundAudioAllowed: Bool {
        (Bundle.main.object(forInfoDictionaryKey: "UIBackgroundModes") as? [String])?.contains("audio") == true
    }

    var isPlaying: Bool {
        running && engine.isRunning && player.isPlaying
    }

    func start() {
        guard !running else { return }
        running = true
        beginBackgroundTask()
        startEngine()
        let timer = Timer(timeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.recover() }
        }
        RunLoop.main.add(timer, forMode: .common)
        healthCheck = timer
    }

    func stop() {
        guard running else { return }
        running = false
        healthCheck?.invalidate()
        healthCheck = nil
        player.stop()
        engine.stop()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        endBackgroundTask()
    }

    private func startEngine() {
        do {
            engine.stop()
            player.stop()
            engine = AVAudioEngine()
            player = AVAudioPlayerNode()

            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, options: .mixWithOthers)
            try session.setActive(true)

            engine.attach(player)
            let format = engine.mainMixerNode.outputFormat(forBus: 0)
            engine.connect(player, to: engine.mainMixerNode, format: format)
            if let silence = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(format.sampleRate)) {
                silence.frameLength = silence.frameCapacity
                player.scheduleBuffer(silence, at: nil, options: .loops)
            }
            try engine.start()
            player.play()
        } catch {
            Log.add("keep alive failed: \(Log.describe(error))", .app)
        }
    }

    private func recover() {
        guard running, !engine.isRunning || !player.isPlaying else { return }
        do {
            try AVAudioSession.sharedInstance().setActive(true)
            if !engine.isRunning { try engine.start() }
            player.play()
        } catch {
            Log.add("keep alive failed: \(Log.describe(error))", .app)
        }
    }

    private func beginBackgroundTask() {
        endBackgroundTask()
        backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "PlayLoader") { [weak self] in
            Task { @MainActor in self?.endBackgroundTask() }
        }
    }

    private func endBackgroundTask() {
        guard backgroundTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTask)
        backgroundTask = .invalid
    }
}
