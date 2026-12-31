import Foundation

enum CrashGuardError: Error {
    case signal(Int32)
    case incomplete

    var message: String {
        switch self {
        case .signal(let sig):
            return "崩溃防护：捕获信号 \(sig)，已中止当前操作"
        case .incomplete:
            return "崩溃防护：受保护的操作未返回结果"
        }
    }
}

enum CrashGuard {
    private final class ResultBox<T> {
        var value: T?
        var error: Error?
        // `value: T?` alone can't tell "work returned nil" (legal when T is Optional)
        // from "work never finished"; only hasValue means the block completed.
        var hasValue = false
    }

    static func run<T>(_ work: @escaping () throws -> T) throws -> T {
        let box = ResultBox<T>()
        let ok = CGRun({
            do {
                box.value = try work()
                box.hasValue = true
            } catch {
                box.error = error
            }
        }, nil)

        guard ok else {
            throw CrashGuardError.signal(CGRunLastCaughtSignal())
        }
        if let error = box.error {
            throw error
        }
        guard box.hasValue else {
            throw CrashGuardError.incomplete
        }
        return box.value!
    }

    #if DEBUG
    static func selfTestGuardedNullDeref() -> String {
        do {
            try run { CGSelfTestNullDeref() }
            return "自测异常：未捕获到信号"
        } catch let error as CrashGuardError {
            return error.message
        } catch {
            return "自测异常：\(error)"
        }
    }

    static func selfTestGuardedAbort() -> String {
        do {
            try run { CGSelfTestAbort() }
            return "自测异常：未捕获到信号"
        } catch let error as CrashGuardError {
            return error.message
        } catch {
            return "自测异常：\(error)"
        }
    }

    private struct RethrowProbe: Error {}

    static func runSelfTestSuiteAndWrite() {
        var lines: [String] = []
        lines.append("guarded-null: \(selfTestGuardedNullDeref())")
        lines.append("guarded-abort: \(selfTestGuardedAbort())")

        var normal = "FAIL"
        do {
            let value = try run { 21 + 21 }
            normal = (value == 42) ? "PASS" : "FAIL"
        } catch {
            normal = "unexpected-error: \(error)"
        }
        lines.append("guarded-normal: \(normal)")

        var rethrow = "FAIL"
        do {
            _ = try run { throw RethrowProbe() }
        } catch is RethrowProbe {
            rethrow = "PASS"
        } catch {
            rethrow = "wrong-error: \(error)"
        }
        lines.append("guarded-rethrow: \(rethrow)")

        let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("cg-selftest.log")
        try? lines.joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8)
        NSLog("[CGAutoSelfTest] %@", lines.joined(separator: " | "))
    }
    #endif
}
