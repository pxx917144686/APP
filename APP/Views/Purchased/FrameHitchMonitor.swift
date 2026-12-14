#if DEBUG
import QuartzCore
import UIKit

final class FrameHitchMonitor {
    static let shared = FrameHitchMonitor()

    private var link: CADisplayLink?
    private var frames = 0
    private var hitches = 0
    private var worst: CFTimeInterval = 0
    private var lastTimestamp: CFTimeInterval = 0
    private var label = ""
    private var expectedInterval: CFTimeInterval = 1.0 / 60.0
    private var generation = 0
    private var startTime: CFTimeInterval = 0
    private let warmupWindow: CFTimeInterval = 1.0

    private init() {}

    func start(label: String, duration: TimeInterval = 8) {
        link?.invalidate()
        link = nil
        generation &+= 1
        let currentGeneration = generation
        self.label = label
        frames = 0
        hitches = 0
        worst = 0
        lastTimestamp = 0
        startTime = 0

        let link = CADisplayLink(target: self, selector: #selector(tick))
        if #available(iOS 15.0, *) {
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        }
        link.add(to: .main, forMode: .common)
        self.link = link

        DispatchQueue.main.asyncAfter(deadline: .now() + duration) { [weak self] in
            guard let self, self.generation == currentGeneration else { return }
            self.stop()
        }
    }

    @objc private func tick(_ link: CADisplayLink) {
        if startTime == 0 { startTime = link.timestamp }
        // 跳过首 1 秒的视图构建预热窗口，只统计稳定交互期
        let pastWarmup = link.timestamp - startTime >= warmupWindow
        let interval = link.targetTimestamp - link.timestamp
        if interval > 0 {
            expectedInterval = interval
        }

        if pastWarmup, lastTimestamp > 0 {
            let delta = link.timestamp - lastTimestamp
            if delta > expectedInterval * 1.5 {
                hitches += 1
                worst = max(worst, delta)
            }
        }
        lastTimestamp = link.timestamp
        if pastWarmup { frames += 1 }
    }

    private func stop() {
        link?.invalidate()
        link = nil

        print(String(
            format: "HITCH_REPORT variant=%@ frames=%d hitches=%d worst=%.1fms hz=%.0f",
            label,
            frames,
            hitches,
            worst * 1000,
            expectedInterval > 0 ? 1.0 / expectedInterval : 0
        ))
        fflush(stdout)
    }
}
#endif
