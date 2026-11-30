import QuartzCore
import UIKit

enum LayerTransactionOptimizer {
    struct Report {
        var layers = 0
        var shadows = 0
        var missingShadowPath = 0
        var optimized = 0
        var masks = 0
        var cornerRadii = 0
        var rasterized = 0
    }

    private static var shadowBounds: [ObjectIdentifier: CGRect] = [:]

    static func batched(_ body: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        CATransaction.setAnimationDuration(0)
        body()
        CATransaction.commit()
    }

    @discardableResult
    static func optimize(in window: UIWindow) -> Report {
        var report = Report()
        var alive: Set<ObjectIdentifier> = []
        walk(window.layer, report: &report, alive: &alive)
        shadowBounds = shadowBounds.filter { alive.contains($0.key) }
        return report
    }

    private static func walk(_ layer: CALayer, report: inout Report, alive: inout Set<ObjectIdentifier>) {
        report.layers += 1

        if layer.cornerRadius > 0 {
            report.cornerRadii += 1
        }
        if layer.mask != nil {
            report.masks += 1
        }
        if layer.shouldRasterize {
            report.rasterized += 1
        }

        let hasShadow = layer.shadowOpacity > 0 && layer.shadowRadius > 0
        if hasShadow {
            report.shadows += 1
            if layer.shadowPath == nil {
                report.missingShadowPath += 1
            }
            if applyShadowPath(layer) {
                report.optimized += 1
            }
            alive.insert(ObjectIdentifier(layer))
        }

        for sublayer in layer.sublayers ?? [] {
            walk(sublayer, report: &report, alive: &alive)
        }
    }

    @discardableResult
    private static func applyShadowPath(_ layer: CALayer) -> Bool {
        let bounds = layer.bounds
        guard bounds.width > 1, bounds.height > 1, !layer.masksToBounds else { return false }

        let identifier = ObjectIdentifier(layer)
        if let previous = shadowBounds[identifier], previous.equalTo(bounds), layer.shadowPath != nil {
            return false
        }

        let path: CGPath
        if layer.cornerRadius > 0 {
            path = CGPath(
                roundedRect: bounds,
                cornerWidth: layer.cornerRadius,
                cornerHeight: layer.cornerRadius,
                transform: nil
            )
        } else if let shape = layer as? CAShapeLayer, let shapePath = shape.path {
            path = shapePath
        } else {
            path = CGPath(rect: bounds, transform: nil)
        }

        batched {
            layer.shadowPath = path
        }
        shadowBounds[identifier] = bounds
        return true
    }
}

@MainActor
final class AppRenderOptimizer {
    static let shared = AppRenderOptimizer()

    private var installed = false
    private var lastReport: LayerTransactionOptimizer.Report?

    func install() {
        guard !installed else { return }
        installed = true

        let center = NotificationCenter.default
        center.addObserver(
            forName: UIApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.schedule(delay: 0.4)
            }
        }
        center.addObserver(
            forName: UIApplication.willEnterForegroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.schedule(delay: 0.3)
            }
        }
        center.addObserver(
            forName: UIApplication.didEnterBackgroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.lastReport = nil
            }
        }
    }

    private func schedule(delay: TimeInterval) {
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            run()
            try? await Task.sleep(nanoseconds: 600_000_000)
            run()
        }
    }

    @discardableResult
    func run() -> LayerTransactionOptimizer.Report? {
        guard let window = keyWindow() else { return nil }
        let report = LayerTransactionOptimizer.optimize(in: window)
        lastReport = report
        return report
    }

    var reportSnapshot: LayerTransactionOptimizer.Report? { lastReport }

    private func keyWindow() -> UIWindow? {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first { $0.isKeyWindow }
    }
}
