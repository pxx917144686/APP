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
        deactivate()
    }

    func deactivate() {
        link?.invalidate()
        link = nil
    }
}
