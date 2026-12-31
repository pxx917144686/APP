import AVFoundation

@MainActor
final class InstallKeepAlive {
    static let shared = InstallKeepAlive()

    private let engine = AVAudioEngine()
    private lazy var source = AVAudioSourceNode { _, _, frameCount, audioBufferList -> OSStatus in
        let buffers = UnsafeMutableAudioBufferListPointer(audioBufferList)
        for buffer in buffers {
            // mData may legitimately be NULL for a silent buffer; memset would trap
            // on the real-time audio thread.
            if let data = buffer.mData {
                memset(data, 0, Int(buffer.mDataByteSize))
            }
        }
        return noErr
    }

    private(set) var isActive = false
    private var holders: Set<String> = []
    private var watchdog: Task<Void, Never>?
    private var sourceAttached = false
    private static let maxDuration: TimeInterval = 3 * 60 * 60

    func start(_ holder: String = "default") {
        holders.insert(holder)
        activateIfNeeded()
    }

    func stop(_ holder: String = "default") {
        holders.remove(holder)
        guard holders.isEmpty else { return }
        deactivate()
    }

    func stopAll() {
        holders.removeAll()
        deactivate()
    }

    private func activateIfNeeded() {
        guard !isActive else { return }
        isActive = true
        let attach = !sourceAttached
        sourceAttached = true
        let engine = engine
        let source = source
        Task.detached(priority: .utility) { [weak self] in
            guard let self else { return }
            do {
                let session = AVAudioSession.sharedInstance()
                try session.setCategory(.playback, options: [.mixWithOthers])
                try session.setActive(true)
                if attach {
                    engine.attach(source)
                    engine.connect(source, to: engine.mainMixerNode, format: nil)
                }
                engine.mainMixerNode.outputVolume = 0
                try engine.start()
            } catch {
                await MainActor.run { self.abortActivation() }
            }
        }
        watchdog?.cancel()
        watchdog = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(Self.maxDuration * 1_000_000_000))
            guard !Task.isCancelled else { return }
            self?.stopAll()
        }
    }

    private func abortActivation() {
        watchdog?.cancel()
        watchdog = nil
        isActive = false
        sourceAttached = false
        let engine = engine
        Task.detached(priority: .utility) {
            engine.stop()
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }

    private func deactivate() {
        watchdog?.cancel()
        watchdog = nil
        guard isActive else { return }
        isActive = false
        let engine = engine
        Task.detached(priority: .utility) {
            engine.stop()
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }
}
