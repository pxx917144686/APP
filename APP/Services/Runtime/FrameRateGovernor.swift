import QuartzCore
import UIKit

@MainActor
final class FrameRateGovernor: NSObject {
    static let shared = FrameRateGovernor()

    private var link: CADisplayLink?

    private override init() {
        super.init()
    }

    func activate() {
        guard link == nil else { return }
        let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    func deactivate() {
        link?.invalidate()
        link = nil
    }

    @objc private func tick(_ link: CADisplayLink) {}
}
