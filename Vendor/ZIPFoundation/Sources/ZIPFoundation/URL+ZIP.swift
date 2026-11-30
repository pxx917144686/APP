









import Foundation

extension URL {

    
    
    public static var rootFS: URL { URL(fileURLWithPath: "/") }

    static func temporaryReplacementDirectoryURL(for archive: Archive) -> URL {
        #if swift(>=5.0) || os(macOS) || os(iOS) || os(tvOS) || os(visionOS) || os(watchOS)
        if archive.url.isFileURL,
           let tempDir = try? FileManager().url(for: .itemReplacementDirectory, in: .userDomainMask,
                                                appropriateFor: archive.url, create: true) {
            return tempDir
        }
        #endif

        return URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(
            ProcessInfo.processInfo.globallyUniqueString)
    }

    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    func isContained(in directoryURL: URL, resolvedTo directoryComponents: [String]) -> Bool {
        let path = self.path
        let directoryPath = directoryURL.path
        
        
        
        
        let directoryPrefix = directoryPath.unicodeScalars.last == "/" ? directoryPath : directoryPath + "/"
        
        let components: [String]?
        if path.unicodeScalars.starts(with: directoryPrefix.unicodeScalars) {
            let suffix = path.unicodeScalars.dropFirst(directoryPrefix.unicodeScalars.count)
            components = URL.resolvedPathComponents(ofPath: "./" + String(suffix), relativeTo: directoryComponents,
                                                    missingComponentsAreDirectories: true)
        } else {
            components = URL.resolvedPathComponents(ofPath: path)
        }
        guard let components = components else { return false }

        return URL.pathComponents(components, startWith: directoryComponents)
    }

    
    
    
    
    
    
    
    static func isSymlinkDestination(_ destinationPath: String, ofSymlinkIn directoryURL: URL,
                                     containedIn parentDirectoryURL: URL) -> Bool {
        guard let parentComponents = URL.resolvedPathComponents(ofPath: parentDirectoryURL.path,
                                                                missingComponentsAreDirectories: true)
        else { return false }
        
        
        guard parentComponents.isEmpty == false else { return true }
        
        guard destinationPath.isEmpty == false else { return false }
        guard let directoryComponents = URL.resolvedPathComponents(ofPath: directoryURL.path,
                                                                   missingComponentsAreDirectories: true),
              let components = URL.resolvedPathComponents(ofPath: destinationPath, relativeTo: directoryComponents)
        else { return false }

        return URL.pathComponents(components, startWith: parentComponents)
    }

    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    static func resolvedPathComponents(ofPath path: String, relativeTo baseComponents: [String] = [],
                                       missingComponentsAreDirectories: Bool = false) -> [String]? {
        func components(of path: String) -> [String] {
            return path.unicodeScalars.split(separator: "/").map(String.init).filter { $0 != "." }
        }

        let fileManager = FileManager()
        let maximumSymlinkCount = 64
        var symlinkCount = 0
        
        var missingComponentCount = 0
        var resolved = URL.isAbsolutePath(path) ? [] : baseComponents
        var pending = Array(components(of: path).reversed())
        while let component = pending.popLast() {
            if component == ".." {
                if missingComponentCount > 0 {
                    guard missingComponentsAreDirectories else { return nil }

                    missingComponentCount -= 1
                }
                _ = resolved.popLast()
                continue
            }
            let candidatePath = "/" + (resolved + [component]).joined(separator: "/")
            guard missingComponentCount == 0,
                  let isSymbolicLink = URL.isSymbolicLink(atPath: candidatePath, fileManager: fileManager) else {
                
                if missingComponentsAreDirectories, URL.pathComponents(resolved, startWith: baseComponents) == false {
                    return nil
                }

                missingComponentCount += 1
                resolved.append(component)
                continue
            }
            guard isSymbolicLink else {
                resolved.append(component)
                continue
            }

            symlinkCount += 1
            guard symlinkCount <= maximumSymlinkCount,
                  let destination = try? fileManager.destinationOfSymbolicLink(atPath: candidatePath)
            else { return nil }

            if URL.isAbsolutePath(destination) { resolved.removeAll() }
            pending.append(contentsOf: components(of: destination).reversed())
        }
        return resolved
    }

    
    
    
    
    
    
    static func isAbsolutePath(_ path: String) -> Bool {
#if os(Windows)
        return (path as NSString).isAbsolutePath
#else
        return path.utf8.first == UInt8(ascii: "/")
#endif
    }

    
    static func pathComponents(_ components: [String], startWith prefix: [String]) -> Bool {
        guard components.count >= prefix.count else { return false }
        for index in prefix.indices {
            if components[index].unicodeScalars.elementsEqual(prefix[index].unicodeScalars) { continue }
#if canImport(Darwin)
            let candidatePath = "/" + components[...index].joined(separator: "/")
            let directoryPath = "/" + prefix[...index].joined(separator: "/")
            var candidate = stat()
            var directory = stat()
            
            guard lstat(candidatePath, &candidate) == 0, lstat(directoryPath, &directory) == 0,
                  (candidate.st_mode & S_IFMT) == S_IFDIR, (directory.st_mode & S_IFMT) == S_IFDIR,
                  candidate.st_dev == directory.st_dev, candidate.st_ino == directory.st_ino else { return false }
#else
            return false
#endif
        }
        return true
    }

    
    
    
    private static func isSymbolicLink(atPath path: String, fileManager: FileManager) -> Bool? {
#if os(macOS) || os(iOS) || os(tvOS) || os(visionOS) || os(watchOS) || os(Linux)
        var fileStat = stat()
        guard lstat(fileManager.fileSystemRepresentation(withPath: path), &fileStat) == 0 else { return nil }

        return (fileStat.st_mode & S_IFMT) == S_IFLNK
#else
        guard let attributes = try? fileManager.attributesOfItem(atPath: path) else { return nil }

        return attributes[.type] as? FileAttributeType == .typeSymbolicLink
#endif
    }
}
