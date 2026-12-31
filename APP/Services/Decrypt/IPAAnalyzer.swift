import Foundation

enum IPAAnalyzer {
    enum AnalysisError: LocalizedError {
        case badArchive(String)
        case noPayload
        case crashGuarded(Int32)
        case incomplete(String)

        var errorDescription: String? {
            switch self {
            case .badArchive(let detail):
                return "dc_err_unzip".localized + " (\(detail))"
            case .noPayload:
                return "dc_err_no_binary".localized
            case .crashGuarded(let sig):
                return "dc_err_crash_guard".localized(String(sig))
            case .incomplete(let detail):
                return "dc_err_crash_guard".localized(detail)
            }
        }
    }

    static func analyze(ipaURL: URL, progress: ((String) -> Void)? = nil) throws -> IPADetails {
        let manager = FileManager.default
        let work = manager.temporaryDirectory
            .appendingPathComponent("ipadetail-\(UUID().uuidString)", isDirectory: true)
        defer { try? manager.removeItem(at: work) }
        try manager.createDirectory(at: work, withIntermediateDirectories: true)

        progress?("UNPACK")
        let errBuf = UnsafeMutablePointer<CChar>.allocate(capacity: 512)
        errBuf.initialize(repeating: 0, count: 512)
        defer {
            errBuf.deinitialize(count: 512)
            errBuf.deallocate()
        }
        let status: Int32
        do {
            status = try CrashGuard.run {
                ipaURL.path.withCString { src in
                    work.path.withCString { dst in
                        fp_zip_unpack(src, dst, errBuf, 512)
                    }
                }
            }
        } catch let error as CrashGuardError {
            switch error {
            case .signal(let sig):
                throw AnalysisError.crashGuarded(sig)
            case .incomplete:
                throw AnalysisError.incomplete(error.message)
            }
        }
        guard status == 0 else {
            throw AnalysisError.badArchive(String(cString: errBuf))
        }

        let payload = work.appendingPathComponent("Payload", isDirectory: true)
        let entries = (try? manager.contentsOfDirectory(atPath: payload.path)) ?? []
        guard let bundleName = entries.first(where: { $0.hasSuffix(".app") }) else {
            throw AnalysisError.noPayload
        }
        let appDir = payload.appendingPathComponent(bundleName, isDirectory: true)

        progress?("METADATA")
        var details = IPADetails()
        details.name = (bundleName as NSString).deletingPathExtension

        let infoURL = appDir.appendingPathComponent("Info.plist")
        var info: [String: Any] = [:]
        if let parsed = NSDictionary(contentsOf: infoURL) as? [String: Any] {
            info = parsed
            details.bundleIdentifier = info["CFBundleIdentifier"] as? String ?? ""
            details.version = info["CFBundleShortVersionString"] as? String ?? ""
            details.buildNumber = info["CFBundleVersion"] as? String ?? ""
            details.minimumOS = info["MinimumOSVersion"] as? String ?? ""
            if let families = info["UIDeviceFamily"] as? [Int] {
                details.deviceFamilies = families.map(IPADetails.familyName)
            }
            if let displayName = (info["CFBundleDisplayName"] as? String) ?? (info["CFBundleName"] as? String),
               !displayName.isEmpty {
                details.name = displayName
            }
            if let icons = info["CFBundleIcons"] as? [String: Any],
               let primary = icons["CFBundlePrimaryIcon"] as? [String: Any],
               let files = primary["CFBundleIconFiles"] as? [String],
               let last = files.last,
               let path = iconFile(named: last, in: appDir),
               let data = manager.contents(atPath: path),
               data.count <= IPADetails.iconByteLimit {
                details.iconPNG = data
            }
        }

        progress?("SIGNING")
        let profileURL = appDir.appendingPathComponent("embedded.mobileprovision")
        if let data = try? Data(contentsOf: profileURL),
           let profile = IPADetails.ProvisioningProfile.parse(data) {
            details.teamIdentifier = profile.teamIdentifier
            details.profileName = profile.name
            details.profileExpiry = profile.expiry
            details.provisionedDevices = profile.deviceCount
            details.entitlements = profile.entitlements
        }

        details.hasSCInfo = manager.fileExists(
            atPath: appDir.appendingPathComponent("SC_Info").path
        )

        progress?("SCAN")
        details.components = scanTree(appDir: appDir, details: &details)

        progress?("BINARY")
        if let executable = info["CFBundleExecutable"] as? String, !executable.isEmpty {
            let inspection = MachOInspector.inspect(url: appDir.appendingPathComponent(executable))
            details.architectures = inspection.architectures
            details.linkedLibraries = inspection.libraries
            if details.minimumOS.isEmpty, let minOS = inspection.minimumOS {
                details.minimumOS = minOS
            }
        }

        details.scannedFiles = details.fileCount
        details.scanTotal = details.fileCount
        return details
    }

    private static func scanTree(appDir: URL, details: inout IPADetails) -> [IPADetails.Component] {
        let manager = FileManager.default
        guard let enumerator = manager.enumerator(
            at: appDir,
            includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else { return [] }

        var componentSizes: [String: Int64] = [:]
        var componentEncrypted: [String: Bool] = [:]

        for case let url as URL in enumerator {
            let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
            guard values?.isRegularFile == true else { continue }

            let size = Int64(values?.fileSize ?? 0)
            details.totalSize += size
            details.fileCount += 1

            let relative = url.path.replacingOccurrences(of: appDir.path + "/", with: "")
            guard let key = IPADetails.componentKey(for: relative) else { continue }
            componentSizes[key, default: 0] += size

            guard let handle = try? FileHandle(forReadingFrom: url),
                  let head = try? handle.read(upToCount: 4) else { continue }
            try? handle.close()
            guard head.count == 4, MachOBinary.looksLikeMachO(head) else { continue }

            details.binaryCount += 1
            if MachOScanner.scan(fileURL: url).isEncryptedOnModernArchitectures {
                details.encryptedCount += 1
                componentEncrypted[key] = true
            }
        }

        var components: [IPADetails.Component] = []
        for (path, size) in componentSizes.sorted(by: { $0.value > $1.value }) {
            components.append(IPADetails.Component(
                path: path,
                kind: IPADetails.componentKind(for: path),
                size: size,
                isEncrypted: componentEncrypted[path] ?? false
            ))
        }
        return components
    }

    private static func iconFile(named base: String, in appDir: URL) -> String? {
        let manager = FileManager.default
        for suffix in ["@3x.png", "@2x.png", ".png"] {
            let candidate = appDir.appendingPathComponent(base + suffix)
            if manager.fileExists(atPath: candidate.path) { return candidate.path }
        }
        return nil
    }
}
