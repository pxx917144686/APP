import Foundation

enum FairPlayDecryptor {
    static var candidateGroups: [String] {
        AppGroupDiagnostics.candidateGroups()
    }

    static func containerURL() -> URL? {
        firstWritableGroup()
    }

    private static func firstWritableGroup() -> URL? {
        let manager = FileManager.default
        for group in candidateGroups {
            guard let url = manager.containerURL(forSecurityApplicationGroupIdentifier: group) else { continue }
            let probe = url.appendingPathComponent(".fp-probe-\(UUID().uuidString)", isDirectory: true)
            guard (try? manager.createDirectory(at: probe, withIntermediateDirectories: true)) != nil else { continue }
            try? manager.removeItem(at: probe)
            return url
        }
        return nil
    }

    static var isAvailable: Bool { containerURL() != nil }

    enum DecryptError: LocalizedError {
        case noAppGroup
        case badArchive(String)
        case noPayload
        case notDecryptable(String)
        case noEntitlement
        case zipFailed(String)
        case workDirFailed(String)
        case notEnoughSpace(Int64, Int64)
        case cancelled
        case crashGuarded(Int32)
        case incomplete(String)

        var errorDescription: String? {
            switch self {
            case .noAppGroup:
                return "dc_err_no_appgroup".localized
            case .badArchive(let detail):
                return "dc_err_unzip".localized + " (\(detail))"
            case .noPayload:
                return "dc_err_no_binary".localized
            case .noEntitlement:
                return "dc_err_no_entitlement".localized
            case .notDecryptable(let detail):
                let base = "dc_err_not_decryptable".localized
                return detail.isEmpty ? base : base + "\n" + detail
            case .zipFailed(let detail):
                return "dc_err_copy".localized(detail)
            case .workDirFailed(let detail):
                return "dc_err_workdir".localized + "\n" + detail
            case .cancelled:
                return "dc_err_cancelled".localized
            case .crashGuarded(let sig):
                return "dc_err_crash_guard".localized(String(sig))
            case .incomplete(let detail):
                return "dc_err_crash_guard".localized(detail)
            case .notEnoughSpace(let free, let needed):
                let f = ByteCountFormatter.string(fromByteCount: free, countStyle: .file)
                let n = ByteCountFormatter.string(fromByteCount: needed, countStyle: .file)
                return "dc_err_space".localized(f, n)
            }
        }
    }

    struct Outcome {
        let decrypted: Int
        let plain: Int
        let failed: Int
        let outputURL: URL
        let elapsed: TimeInterval
    }

    private static func guarded<T>(
        _ emit: @Sendable (DecryptEvent) -> Void,
        _ body: @escaping () throws -> T
    ) throws -> T {
        do {
            return try CrashGuard.run(body)
        } catch let error as CrashGuardError {
            emit(.line(error.message, .failure))
            switch error {
            case .signal(let sig):
                throw DecryptError.crashGuarded(sig)
            case .incomplete:
                throw DecryptError.incomplete(error.message)
            }
        } catch {
            throw error
        }
    }

    static func decrypt(
        ipaURL: URL,
        cancelToken: DecryptCancelToken? = nil,
        context: DecryptContext? = nil,
        onEvent: (@Sendable (DecryptEvent) -> Void)? = nil
    ) throws -> Outcome {
        guard let groupRoot = containerURL() else { throw DecryptError.noAppGroup }

        Self.failureDetails.removeAll()
        let logHandle = makeDecryptLogHandle()
        defer { try? logHandle?.close() }
        let emit: @Sendable (DecryptEvent) -> Void = { event in
            appendDecryptLog(logHandle, event)
            onEvent?(event)
        }

        let manager = FileManager.default
        let started = Date()
        let stem = ipaURL.deletingPathExtension().lastPathComponent
        let removedStale = purgeWorkDirectories(in: groupRoot)
        if removedStale > 0 {
            emit(.line("purged \(removedStale) stale work dir(s)", .warning))
        }
        let workRoot = groupRoot.appendingPathComponent("fpwork-\(UUID().uuidString)", isDirectory: true)
        defer { try? manager.removeItem(at: workRoot) }
        do {
            try manager.createDirectory(at: workRoot, withIntermediateDirectories: true)
        } catch {
            emit(.line("create work dir failed: \(error.localizedDescription)", .failure))
            throw DecryptError.workDirFailed(error.localizedDescription)
        }

        let sourceSize = (try? manager.attributesOfItem(atPath: ipaURL.path)[.size] as? Int64) ?? 0

        if let capacity = try? groupRoot.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
            .volumeAvailableCapacityForImportantUsage {
            let needed = sourceSize * 4
            if capacity < needed {
                emit(.line("not enough space: \(capacity) < \(needed)", .failure))
                throw DecryptError.notEnoughSpace(capacity, needed)
            }
        }

        let canExec = fp_exec_memory_available() == 1
        emit(.line("exec-memory (dynamic-codesigning): \(canExec ? "yes" : "NO")", canExec ? .info : .warning))
        guard canExec else {
            emit(.line("abort: 当前签名缺少 dynamic-codesigning，内核不会解密任何页面", .failure))
            throw DecryptError.noEntitlement
        }

        let documents = manager.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let outDir = documents.appendingPathComponent("Decrypted", isDirectory: true)
        try? manager.createDirectory(at: outDir, withIntermediateDirectories: true)

        let identity = DecryptIdentityResolver.resolve(ipaURL: ipaURL, context: context)
        emit(.line("identity  \(identity.bundleIdentifier)  \(identity.versionLabel)", .detail))
        if !identity.licenseDigest.isEmpty {
            emit(.line("license   \(identity.licenseDigest)", .detail))
        }
        if !identity.accountKey.isEmpty {
            emit(.line("account   \(identity.accountLabel ?? identity.accountKey)", .detail))
        }

        if let existing = DecryptReuse.existingOutput(for: identity, in: outDir) {
            emit(.line("already decrypted  \(existing.url.lastPathComponent)", .success))
            emit(.phase("DONE"))
            return Outcome(
                decrypted: max(1, existing.artifact.decryptedCount + existing.artifact.reusedCount),
                plain: 0,
                failed: existing.artifact.failedCount,
                outputURL: existing.url,
                elapsed: Date().timeIntervalSince(started)
            )
        }

        emit(.phase("EXTRACT"))
        emit(.line("root    \(groupRoot.path)  [app-group]", .info))
        let groupReport = AppGroupDiagnostics.inspect()
        emit(.line("app-group: \(groupReport.facts.replacingOccurrences(of: "\n", with: " | "))", groupReport.isUsable ? .detail : .warning))
        emit(.line("source  \(ipaURL.lastPathComponent)  \(formatBytes(sourceSize))", .info))

        let errBuf = UnsafeMutablePointer<CChar>.allocate(capacity: 1024)
        errBuf.initialize(repeating: 0, count: 1024)
        defer {
            errBuf.deinitialize(count: 1024)
            errBuf.deallocate()
        }
        let unpackStatus = try guarded(emit) {
            ipaURL.path.withCString { src in
                workRoot.path.withCString { dst in
                    fp_zip_unpack(src, dst, errBuf, 1024)
                }
            }
        }
        guard unpackStatus == 0 else {
            let detail = String(cString: errBuf)
            emit(.line("unpack failed: \(detail)", .failure))
            throw DecryptError.badArchive(detail)
        }

        if cancelToken?.isCancelled == true {
            emit(.line("cancelled", .warning))
            throw DecryptError.cancelled
        }

        let payloadRoot = workRoot.appendingPathComponent("Payload", isDirectory: true)
        let entries = (try? manager.contentsOfDirectory(atPath: payloadRoot.path)) ?? []
        guard let bundleName = entries.first(where: { $0.hasSuffix(".app") }) else {
            emit(.line("no Payload/*.app", .failure))
            throw DecryptError.noPayload
        }
        let appDir = payloadRoot.appendingPathComponent(bundleName, isDirectory: true)
        emit(.line("payload  \(bundleName)", .info))

        let reusePlan = DecryptReuse.plan(for: ipaURL, decryptedDir: outDir, identity: identity)
        var reusedCount = 0
        if let plan = reusePlan {
            emit(.line("base    \(plan.baseName)  \(plan.summary)", .info))
            reusedCount = DecryptReuse.applyReuse(plan: plan, workRoot: workRoot)
            emit(.line("reused \(reusedCount) decrypted Mach-O", .info))
        }

        emit(.phase("SINF"))
        let sinf = replicateSinf(appDir: appDir)
        if !sinf.hasManifest {
            emit(.line("SC_Info/Manifest.plist missing; not an App Store package or already repackaged", .warning))
        } else if !sinf.hasSource {
            emit(.line("SC_Info present but primary SINF missing; FairPlay ticket unavailable", .warning))
        } else {
            emit(.line("SINF replicated to \(sinf.replicated) path(s)", .info))
        }

        let licenseScan = SinfInspector.scan(appDir: appDir)
        if licenseScan.total > 0 {
            emit(.line("license  \(licenseScan.summary)", .detail))
            if licenseScan.isGenericOnly {
                let detail = "包内是 new-cms 通用授权（UUID + PKCS#7），没有绑定账号/设备；"
                    + "fairplayd 只接受个性化授权，本机解密必然 EPERM。"
                    + "请到「设置 → 下载 → 设备序列号」填入后重新下载；"
                    + "或改用旧版本 / 已个性化的 IPA。"
                emit(.line("通用授权，跳过解密（不是代码问题）", .failure))
                emit(.line("  → \(detail)", .warning))
                throw DecryptError.notDecryptable(detail)
            }
        }

        let totalBytesPtr = UnsafeMutablePointer<Int64>.allocate(capacity: 1)
        totalBytesPtr.initialize(repeating: 0, count: 1)
        defer {
            totalBytesPtr.deinitialize(count: 1)
            totalBytesPtr.deallocate()
        }
        let total = try guarded(emit) {
            Int(appDir.path.withCString { fp_count_targets($0, totalBytesPtr) })
        }
        let totalBytes = totalBytesPtr.pointee
        emit(.phase("DECRYPT"))
        emit(.total(total))
        emit(.totalBytes(totalBytes))
        emit(.line("\(total) Mach-O found  \(formatBytes(totalBytes))", .info))

        let failedPtr = UnsafeMutablePointer<Int32>.allocate(capacity: 1)
        failedPtr.initialize(repeating: 0, count: 1)
        let skippedPtr = UnsafeMutablePointer<Int32>.allocate(capacity: 1)
        skippedPtr.initialize(repeating: 0, count: 1)
        defer {
            failedPtr.deinitialize(count: 1)
            failedPtr.deallocate()
            skippedPtr.deinitialize(count: 1)
            skippedPtr.deallocate()
        }
        let box = EventBox(emit, cancelToken: cancelToken)
        box.onFailureDetail = { detail in
            if Self.failureDetails.count < 8, !Self.failureDetails.contains(detail) {
                Self.failureDetails.append(detail)
            }
        }

        let decrypted = try guarded(emit) {
            withExtendedLifetime(box) { () -> Int32 in
                appDir.path.withCString { dir in
                    fp_decrypt_tree(
                        dir,
                        { ctx, rel, status, size in
                            guard let ctx, let rel else { return }
                            let box = Unmanaged<EventBox>.fromOpaque(ctx).takeUnretainedValue()
                            box.handler?(.entry(String(cString: rel), status, Int64(size)))
                        },
                        { ctx, line in
                            guard let ctx, let line else { return }
                            let box = Unmanaged<EventBox>.fromOpaque(ctx).takeUnretainedValue()
                            let text = String(cString: line)
                            if text.contains("mremap="), text.contains("pages=") {
                                box.onFailureDetail?(text)
                            }
                            box.handler?(.line(text, .detail))
                        },
                        { ctx in
                            guard let ctx else { return false }
                            let box = Unmanaged<EventBox>.fromOpaque(ctx).takeUnretainedValue()
                            return box.cancelToken?.isCancelled ?? false
                        },
                        Unmanaged.passUnretained(box).toOpaque(),
                        failedPtr,
                        skippedPtr,
                        errBuf,
                        1024
                    )
                }
            }
        }
        let failedCount = failedPtr.pointee
        let skippedCount = skippedPtr.pointee

        if decrypted == 0 && failedCount == 0 && reusedCount == 0 {
            emit(.phase("DONE"))
            emit(.line(skippedCount == 0 ? "no Mach-O binaries found in package" : "package is not encrypted, copied as-is", .warning))
            let copyURL = outDir.appendingPathComponent(ipaURL.lastPathComponent)
            try? manager.removeItem(at: copyURL)
            do {
                try manager.copyItem(at: ipaURL, to: copyURL)
            } catch {
                emit(.line("copy failed: \(error.localizedDescription)", .failure))
                throw DecryptError.zipFailed(error.localizedDescription)
            }
            return Outcome(
                decrypted: 0,
                plain: Int(skippedCount),
                failed: 0,
                outputURL: copyURL,
                elapsed: Date().timeIntervalSince(started)
            )
        }

        if decrypted == -2 {
            emit(.line("cancelled", .warning))
            throw DecryptError.cancelled
        }

        guard decrypted >= 0 else {
            let detail = String(cString: errBuf)
            emit(.line("walk failed: \(detail)", .failure))
            throw DecryptError.badArchive(detail.isEmpty ? "traversal failed" : detail)
        }

        guard decrypted > 0 || reusedCount > 0 else {
            let attempts = Self.failureDetails
            Self.failureDetails.removeAll()
            let raw = attempts.first ?? ""
            let detail = Self.humanReason(for: raw)
            emit(.line("main binary rejected by FairPlay", .failure))
            for line in attempts { emit(.line("  \(line)", .failure)) }
            if !detail.isEmpty { emit(.line("  → \(detail)", .warning)) }
            throw DecryptError.notDecryptable(detail)
        }
        Self.failureDetails.removeAll()

        try verifyMainExecutable(appDir: appDir, emit: emit)

        emit(.phase("PACK"))
        let suffix = failedCount > 0 ? "-PARTIAL" : "-decrypted"
        let outURL = outDir.appendingPathComponent("\(stem)\(suffix).ipa")
        let tempURL = outDir.appendingPathComponent("\(stem)\(suffix)-\(UUID().uuidString).ipa.tmp")
        try? manager.removeItem(at: tempURL)

        var packed = false
        if let plan = reusePlan {
            let reusable = DecryptReuse.packableReuse(plan: plan, workRoot: workRoot)
            if !reusable.isEmpty {
                do {
                    try IncrementalPackager.pack(
                        workRoot: workRoot,
                        baseIPA: plan.base,
                        unchanged: reusable,
                        output: tempURL
                    ) { _ in }
                    guard IncrementalPackager.verify(tempURL) else {
                        throw IncrementalPackager.PackError.ioFailure
                    }
                    packed = true
                    emit(.line("incremental pack reused \(reusable.count) entrie(s)", .info))
                } catch {
                    emit(.line("incremental pack failed: \(error.localizedDescription)", .warning))
                    try? manager.removeItem(at: tempURL)
                }
            }
        }

        if !packed {
            let packStatus = try guarded(emit) {
                workRoot.path.withCString { src in
                    tempURL.path.withCString { dst in
                        fp_zip_pack(src, dst, errBuf, 1024)
                    }
                }
            }
            guard packStatus == 0 else {
                let detail = String(cString: errBuf)
                try? manager.removeItem(at: tempURL)
                emit(.line("pack failed: \(detail)", .failure))
                throw DecryptError.zipFailed(detail)
            }
        }
        try? manager.removeItem(at: outURL)
        do {
            try manager.moveItem(at: tempURL, to: outURL)
        } catch {
            try? manager.removeItem(at: tempURL)
            throw DecryptError.zipFailed(error.localizedDescription)
        }

        if suffix == "-decrypted" {
            let artifact = DecryptReuse.record(
                identity: identity,
                ipaURL: ipaURL,
                outputURL: outURL,
                entryCount: total,
                decryptedCount: Int(decrypted),
                reusedCount: reusedCount,
                failedCount: Int(failedCount),
                decryptedDir: outDir
            )
            emit(.line("index   \(artifact.versionLabel)  \(artifact.licenseDigest.isEmpty ? "-" : artifact.licenseDigest)  \(artifact.accountLabel ?? "-")", .detail))
        }

        let size = (try? manager.attributesOfItem(atPath: outURL.path)[.size] as? Int64) ?? 0
        emit(.line("wrote \(outURL.lastPathComponent)  \(formatBytes(size))", .success))
        emit(.phase("DONE"))

        return Outcome(
            decrypted: Int(decrypted) + reusedCount,
            plain: max(0, Int(skippedCount) - reusedCount),
            failed: Int(failedCount),
            outputURL: outURL,
            elapsed: Date().timeIntervalSince(started)
        )
    }

    private final class EventBox {
        let handler: (@Sendable (DecryptEvent) -> Void)?
        let cancelToken: DecryptCancelToken?
        var onFailureDetail: (@Sendable (String) -> Void)?

        init(_ handler: (@Sendable (DecryptEvent) -> Void)?,
             cancelToken: DecryptCancelToken?) {
            self.handler = handler
            self.cancelToken = cancelToken
        }
    }

    nonisolated(unsafe) private static var failureDetails: [String] = []

    private static func verifyMainExecutable(
        appDir: URL,
        emit: @Sendable (DecryptEvent) -> Void
    ) throws {
        let infoURL = appDir.appendingPathComponent("Info.plist")
        guard let info = NSDictionary(contentsOf: infoURL),
              let name = info["CFBundleExecutable"] as? String,
              !name.isEmpty else { return }
        let binary = appDir.appendingPathComponent(name)
        guard FileManager.default.fileExists(atPath: binary.path) else { return }

        let slices = MachOScanner.scan(fileURL: binary)
        guard !slices.isEmpty else { return }
        guard slices.isEncryptedOnModernArchitectures else {
            emit(.line("main binary plain  \(name)", .success))
            return
        }
        let detail = "主二进制 \(name) 的 arm64 切片仍处于加密状态（cryptid≠0），无法签名安装"
        emit(.line(detail, .failure))
        throw DecryptError.notDecryptable(detail)
    }

    private static func humanReason(for raw: String) -> String {
        let hasEntitlement = fp_exec_memory_available() == 1
        guard !raw.isEmpty else {
            return hasEntitlement ? "" : "dc_reason_entitlement".localized
        }
        let lower = raw.lowercased()
        if !hasEntitlement {
            return "dc_reason_entitlement".localized
        }
        if lower.contains("errno 1 ") || lower.contains("operation not permitted") {
            return "dc_reason_ticket".localized
        }
        if lower.contains("errno 12 ") || lower.contains("cannot allocate memory") {
            return "dc_reason_enomem".localized
        }
        if lower.contains("mremap=0") && lower.contains("pages=0/") {
            return "dc_reason_pages".localized
        }
        if lower.contains("changed=0") {
            return "dc_reason_unchanged".localized
        }
        if lower.contains("unsupported magic") || lower.contains("parse failed") {
            return "dc_reason_parse".localized
        }
        return ""
    }

    private static func formatBytes(_ value: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        formatter.allowedUnits = [.useMB, .useKB, .useGB]
        return formatter.string(fromByteCount: value)
    }

    private static func makeDecryptLogHandle() -> FileHandle? {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let folder = documents.appendingPathComponent("Decrypted", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("last-decrypt.log")
        FileManager.default.createFile(atPath: url.path, contents: nil)
        return try? FileHandle(forWritingTo: url)
    }

    private static func appendDecryptLog(_ handle: FileHandle?, _ event: DecryptEvent) {
        guard let handle else { return }
        let line: String
        switch event {
        case .phase(let value):
            line = "== \(value)"
        case .line(let text, _):
            line = text
        case .entry(let relativePath, let status, let size):
            line = "[\(status)] \(relativePath)  \(size) bytes"
        case .total(let value):
            line = "targets: \(value)"
        case .totalBytes(let value):
            line = "bytes: \(value)"
        }
        guard let data = (line + "\n").data(using: .utf8) else { return }
        try? handle.write(contentsOf: data)
    }

    @discardableResult
    private static func purgeWorkDirectories(in root: URL) -> Int {
        let manager = FileManager.default
        guard let entries = try? manager.contentsOfDirectory(
            at: root,
            includingPropertiesForKeys: [.isDirectoryKey, .contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else { return 0 }

        let cutoff = Date().addingTimeInterval(-3600)
        var removed = 0
        for entry in entries where entry.lastPathComponent.hasPrefix("fpwork-") {
            let modified = (try? entry.resourceValues(forKeys: [.contentModificationDateKey]))?
                .contentModificationDate
            if let modified, modified > cutoff { continue }
            if (try? manager.removeItem(at: entry)) != nil {
                removed += 1
            }
        }
        return removed
    }

    struct SinfStatus {
        let hasManifest: Bool
        let hasSource: Bool
        let replicated: Int
    }

    private static func replicateSinf(appDir: URL) -> SinfStatus {
        let manager = FileManager.default
        let manifestURL = appDir.appendingPathComponent("SC_Info/Manifest.plist")
        guard let data = try? Data(contentsOf: manifestURL),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil),
              let manifest = plist as? [String: Any] else {
            return SinfStatus(hasManifest: false, hasSource: false, replicated: 0)
        }

        let sources = manifest["SinfPaths"] as? [String] ?? []
        guard let first = sources.first else {
            return SinfStatus(hasManifest: true, hasSource: false, replicated: 0)
        }
        let sourceURL = appDir.appendingPathComponent(first)
        guard manager.fileExists(atPath: sourceURL.path) else {
            return SinfStatus(hasManifest: true, hasSource: false, replicated: 0)
        }

        let targets = manifest["SinfReplicationPaths"] as? [String] ?? []
        var copied = 0
        for relative in targets {
            let destination = appDir.appendingPathComponent(relative)
            guard !manager.fileExists(atPath: destination.path) else { continue }
            try? manager.createDirectory(
                at: destination.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            if (try? manager.copyItem(at: sourceURL, to: destination)) != nil {
                copied += 1
            }
        }
        return SinfStatus(hasManifest: true, hasSource: true, replicated: copied)
    }
}
