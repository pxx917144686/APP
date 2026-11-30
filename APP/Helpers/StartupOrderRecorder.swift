#if ORDERFILE_COLLECT
import Foundation
import QuartzCore

final class StartupOrderRecorder: NSObject {
    static let shared = StartupOrderRecorder()

    private var link: CADisplayLink?
    private var ticks = 0

    static func install() {
        shared.start()
    }

    private func start() {
        let link = CADisplayLink(target: self, selector: #selector(tick))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    @objc private func tick() {
        ticks += 1
        guard ticks >= 3 else { return }
        link?.invalidate()
        link = nil
        Self.flush()
    }

    private static func flush() {
        let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("coverage.profraw")

        typealias SetFilename = @convention(c) (UnsafePointer<CChar>) -> Void
        typealias WriteFile = @convention(c) () -> Int32

        let handle = UnsafeMutableRawPointer(bitPattern: -2)

        if let sym = dlsym(handle, "__llvm_profile_set_filename") {
            let setter = unsafeBitCast(sym, to: SetFilename.self)
            url.path.withCString { setter($0) }
        }

        if let sym = dlsym(handle, "__llvm_profile_write_file") {
            let writer = unsafeBitCast(sym, to: WriteFile.self)
            _ = writer()
        }
    }
}
#endif
