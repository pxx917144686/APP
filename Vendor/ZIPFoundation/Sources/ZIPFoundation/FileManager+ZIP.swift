









import Foundation
#if canImport(Android)
import Android
#endif

extension FileManager {

    typealias CentralDirectoryStructure = Entry.CentralDirectoryStructure

    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public func zipItem(at sourceURL: URL, to destinationURL: URL,
                        shouldKeepParent: Bool = true, compressionMethod: CompressionMethod = .none,
                        progress: Progress? = nil) throws {
        let fileManager = FileManager()
        guard fileManager.itemExists(at: sourceURL) else {
            throw CocoaError(.fileReadNoSuchFile, userInfo: [NSFilePathErrorKey: sourceURL.path])
        }
        guard !fileManager.itemExists(at: destinationURL) else {
            throw CocoaError(.fileWriteFileExists, userInfo: [NSFilePathErrorKey: destinationURL.path])
        }
        let archive = try Archive(url: destinationURL, accessMode: .create)
        let isDirectory = try FileManager.typeForItem(at: sourceURL) == .directory
        if isDirectory {
            var subPaths = try self.subpathsOfDirectory(atPath: sourceURL.path)
            
            if shouldKeepParent { subPaths.append("") }
            var totalUnitCount = Int64(0)
            if let progress = progress {
                totalUnitCount = subPaths.reduce(Int64(0), { (count, subPath) in
                    return autoreleasepool {
                        let itemURL = sourceURL.appendingPathComponent(subPath)
                        return count + archive.totalUnitCountForAddingItem(at: itemURL)
                    }
                })
                progress.totalUnitCount = totalUnitCount
            }

            
            
            let directoryPrefix = sourceURL.lastPathComponent
            for entryPath in subPaths {
                
                try autoreleasepool {
                    let finalEntryPath = shouldKeepParent ? directoryPrefix + "/" + entryPath : entryPath
                    let finalBaseURL = shouldKeepParent ? sourceURL.deletingLastPathComponent() : sourceURL
                    if let progress = progress {
                        let itemURL = sourceURL.appendingPathComponent(entryPath)
                        let entryProgress = archive.makeProgressForAddingItem(at: itemURL)
                        progress.addChild(entryProgress, withPendingUnitCount: entryProgress.totalUnitCount)
                        try archive.addEntry(with: finalEntryPath, relativeTo: finalBaseURL,
                                             compressionMethod: compressionMethod, progress: entryProgress)
                    } else {
                        try archive.addEntry(with: finalEntryPath, relativeTo: finalBaseURL,
                                             compressionMethod: compressionMethod)
                    }
                }
            }
        } else {
            progress?.totalUnitCount = archive.totalUnitCountForAddingItem(at: sourceURL)
            let baseURL = sourceURL.deletingLastPathComponent()
            try archive.addEntry(with: sourceURL.lastPathComponent, relativeTo: baseURL,
                                 compressionMethod: compressionMethod, progress: progress)
        }
    }

    
    
    
    
    
    
    
    
    
    
    
    public func unzipItem(at sourceURL: URL, to destinationURL: URL,
                          skipCRC32: Bool = false, symlinksValidWithin: URL? = nil,
                          progress: Progress? = nil, pathEncoding: String.Encoding? = nil) throws {
        let fileManager = FileManager()
        guard fileManager.itemExists(at: sourceURL) else {
            throw CocoaError(.fileReadNoSuchFile, userInfo: [NSFilePathErrorKey: sourceURL.path])
        }
        let archive = try Archive(url: sourceURL, accessMode: .read, pathEncoding: pathEncoding)
        let symlinksValidWithin = symlinksValidWithin ?? destinationURL
        if let progress = progress {
            progress.totalUnitCount = archive.reduce(0, {
                let (count, didOverflow) = $0.addingReportingOverflow(archive.totalUnitCountForReading($1))
                return didOverflow ? .max : count
            })
        }
        let destinationComponents = URL.resolvedPathComponents(ofPath: destinationURL.path,
                                                               missingComponentsAreDirectories: true)
        func extractEntry(_ entry: Entry) throws {
            let path = pathEncoding == nil ? entry.path : entry.path(using: pathEncoding!)
            let entryURL = destinationURL.appendingPathComponent(path)
            
            guard let destinationComponents = destinationComponents, path.contains(where: { $0 != "/" }),
                  entryURL.isContained(in: destinationURL, resolvedTo: destinationComponents) else {
                throw CocoaError(.fileReadInvalidFileName, userInfo: [NSFilePathErrorKey: entryURL.path])
            }
            let crc32: CRC32
            if let progress = progress {
                let entryProgress = archive.makeProgressForReading(entry)
                progress.addChild(entryProgress, withPendingUnitCount: entryProgress.totalUnitCount)
                crc32 = try archive.extract(entry, to: entryURL, skipCRC32: skipCRC32,
                                            symlinksValidWithin: symlinksValidWithin, progress: entryProgress)
            } else {
                crc32 = try archive.extract(entry, to: entryURL, skipCRC32: skipCRC32,
                                            symlinksValidWithin: symlinksValidWithin)
            }
            guard skipCRC32 || crc32 == entry.checksum else { throw Archive.ArchiveError.invalidCRC32 }
        }
        for entry in archive {
            
            try autoreleasepool { try extractEntry(entry) }
        }
    }

    

    func itemExists(at url: URL) -> Bool {
        
        
        
        
        
        
        
        
        return (try? url.checkResourceIsReachable()) == true
    }

    func createParentDirectoryStructure(for url: URL) throws {
        let parentDirectoryURL = url.deletingLastPathComponent()
        try self.createDirectory(at: parentDirectoryURL, withIntermediateDirectories: true, attributes: nil)
    }

    func transferAttributes(from entry: Entry, toItemAtURL url: URL) throws {
        let attributes = FileManager.attributes(from: entry)
        switch entry.type {
        case .directory, .file:
            try self.setAttributes(attributes, ofItemAtURL: url)
        case .symlink:
            try self.setAttributes(attributes, ofItemAtURL: url, traverseLink: false)
        }
    }

    func setAttributes(_ attributes: [FileAttributeKey: Any], ofItemAtURL url: URL, traverseLink: Bool = true) throws {
        
        
        
        
        guard traverseLink == false else {
            try self.setAttributes(attributes, ofItemAtPath: url.path)
            return
        }

#if os(macOS) || os(iOS) || os(tvOS) || os(visionOS) || os(watchOS)
        guard let posixPermissions = attributes[.posixPermissions] as? NSNumber else {
            throw Entry.EntryError.missingPermissionsAttributeError
        }

        try self.setSymlinkPermissions(posixPermissions, ofItemAtURL: url)

        guard let modificationDate = attributes[.modificationDate] as? Date else {
            throw Entry.EntryError.missingModificationDateAttributeError
        }

        try self.setSymlinkModificationDate(modificationDate, ofItemAtURL: url)
#elseif os(Linux)
        
        
        
        
        
        
        
        
        
        
        guard let modificationDate = attributes[.modificationDate] as? Date else {
            throw Entry.EntryError.missingModificationDateAttributeError
        }

        try? self.setSymlinkModificationDate(modificationDate, ofItemAtURL: url)
#else
        
        
        return
#endif
    }

#if os(macOS) || os(iOS) || os(tvOS) || os(visionOS) || os(watchOS)
    
    
    
    
    func setSymlinkPermissions(_ posixPermissions: NSNumber, ofItemAtURL url: URL) throws {
        let fileSystemRepresentation = self.fileSystemRepresentation(withPath: url.path)
        let modeT = posixPermissions.uint16Value
        guard lchmod(fileSystemRepresentation, mode_t(modeT)) == 0 else {
            throw POSIXError(errno, path: url.path)
        }
    }
#endif

#if os(macOS) || os(iOS) || os(tvOS) || os(visionOS) || os(watchOS) || os(Linux)
    func setSymlinkModificationDate(_ modificationDate: Date, ofItemAtURL url: URL) throws {
        let fileSystemRepresentation = self.fileSystemRepresentation(withPath: url.path)
        var fileStat = stat()
        guard lstat(fileSystemRepresentation, &fileStat) == 0 else {
            throw POSIXError(errno, path: url.path)
        }

        let accessDate = fileStat.lastAccessDate
        let array = [
            timeval(timeIntervalSince1970: accessDate.timeIntervalSince1970),
            timeval(timeIntervalSince1970: modificationDate.timeIntervalSince1970)
        ]
        try array.withUnsafeBufferPointer {
            guard lutimes(fileSystemRepresentation, $0.baseAddress) == 0 else {
                throw POSIXError(errno, path: url.path)
            }
        }
    }
#endif

    class func attributes(from entry: Entry) -> [FileAttributeKey: Any] {
        let centralDirectoryStructure = entry.centralDirectoryStructure
        let entryType = entry.type
        let fileTime = centralDirectoryStructure.lastModFileTime
        let fileDate = centralDirectoryStructure.lastModFileDate
        let defaultPermissions = entryType == .directory ? defaultDirectoryPermissions : defaultFilePermissions
        var attributes = [.posixPermissions: defaultPermissions] as [FileAttributeKey: Any]
        attributes[.modificationDate] = Date(dateTime: (fileDate, fileTime))
        let versionMadeBy = centralDirectoryStructure.versionMadeBy
        guard let osType = Entry.OSType(rawValue: UInt(versionMadeBy >> 8)) else { return attributes }

        let externalFileAttributes = centralDirectoryStructure.externalFileAttributes
        let permissions = self.permissions(for: externalFileAttributes, osType: osType, entryType: entryType)
        attributes[.posixPermissions] = NSNumber(value: permissions)
        return attributes
    }

    class func permissions(for externalFileAttributes: UInt32, osType: Entry.OSType,
                           entryType: Entry.EntryType) -> UInt16 {
        let defaultPermissions = entryType == .directory ? defaultDirectoryPermissions : defaultFilePermissions
        guard osType == .unix || osType == .osx else { return defaultPermissions }

        let mode = mode_t(externalFileAttributes >> 16)
        
        let isMarkedAsFile = entryType == .directory && mode & S_IFMT == S_IFREG
        let permissions = (mode & ~S_IFMT) | (isMarkedAsFile ? (mode & 0o444) >> 2 : 0)
        return permissions == 0 ? defaultPermissions : UInt16(permissions)
    }

    class func externalFileAttributesForEntry(of type: Entry.EntryType, permissions: UInt16) -> UInt32 {
        var typeInt: UInt16
        switch type {
        case .file:
            typeInt = UInt16(S_IFREG)
        case .directory:
            typeInt = UInt16(S_IFDIR)
        case .symlink:
            typeInt = UInt16(S_IFLNK)
        }
        var externalFileAttributes = UInt32(typeInt|UInt16(permissions))
        externalFileAttributes = (externalFileAttributes << 16)
        return externalFileAttributes
    }

#if os(macOS) || os(iOS) || os(tvOS) || os(visionOS) || os(watchOS) || os(Linux) || os(Android)
    class func permissionsForItem(at URL: URL) throws -> UInt16 {
        let fileManager = FileManager()
        let entryFileSystemRepresentation = fileManager.fileSystemRepresentation(withPath: URL.path)
        var fileStat = stat()
        lstat(entryFileSystemRepresentation, &fileStat)
        let permissions = fileStat.st_mode
        return UInt16(permissions)
    }

    class func fileModificationDateTimeForItem(at url: URL) throws -> Date {
        let fileManager = FileManager()
        guard fileManager.itemExists(at: url) else {
            throw CocoaError(.fileReadNoSuchFile, userInfo: [NSFilePathErrorKey: url.path])
        }
        let entryFileSystemRepresentation = fileManager.fileSystemRepresentation(withPath: url.path)
        var fileStat = stat()
        lstat(entryFileSystemRepresentation, &fileStat)
#if os(macOS) || os(iOS) || os(tvOS) || os(visionOS) || os(watchOS)
        let modTimeSpec = fileStat.st_mtimespec
#else
        let modTimeSpec = fileStat.st_mtim
#endif

        let timeStamp = TimeInterval(modTimeSpec.tv_sec) + TimeInterval(modTimeSpec.tv_nsec)/1000000000.0
        let modDate = Date(timeIntervalSince1970: timeStamp)
        return modDate
    }

    class func fileSizeForItem(at url: URL) throws -> Int64 {
        let fileManager = FileManager()
        guard fileManager.itemExists(at: url) else {
            throw CocoaError(.fileReadNoSuchFile, userInfo: [NSFilePathErrorKey: url.path])
        }

        let entryFileSystemRepresentation = fileManager.fileSystemRepresentation(withPath: url.path)
        var stats = stat()
        lstat(entryFileSystemRepresentation, &stats)
        guard stats.st_size >= 0 else { throw CocoaError(.fileReadTooLarge, userInfo: [NSFilePathErrorKey: url.path]) }

        
        return Int64(stats.st_size)
    }

    class func typeForItem(at url: URL) throws -> Entry.EntryType {
        let fileManager = FileManager()
        guard url.isFileURL, fileManager.itemExists(at: url) else {
            throw CocoaError(.fileReadNoSuchFile, userInfo: [NSFilePathErrorKey: url.path])
        }
        let entryFileSystemRepresentation = fileManager.fileSystemRepresentation(withPath: url.path)
        var fileStat = stat()
        lstat(entryFileSystemRepresentation, &fileStat)
        return Entry.EntryType(mode: mode_t(fileStat.st_mode))
    }
#elseif os(Windows)
    
    
    
    
    

    class func permissionsForItem(at URL: URL) throws -> UInt16 {
        let fileManager = FileManager()
        var isDir: ObjCBool = false
        _ = fileManager.fileExists(atPath: URL.path, isDirectory: &isDir)
        return isDir.boolValue ? defaultDirectoryPermissions : defaultFilePermissions
    }

    class func fileModificationDateTimeForItem(at url: URL) throws -> Date {
        let fileManager = FileManager()
        guard fileManager.itemExists(at: url) else {
            throw CocoaError(.fileReadNoSuchFile, userInfo: [NSFilePathErrorKey: url.path])
        }
        let attrs = try fileManager.attributesOfItem(atPath: url.path)
        return (attrs[.modificationDate] as? Date) ?? Date()
    }

    class func fileSizeForItem(at url: URL) throws -> Int64 {
        let fileManager = FileManager()
        guard fileManager.itemExists(at: url) else {
            throw CocoaError(.fileReadNoSuchFile, userInfo: [NSFilePathErrorKey: url.path])
        }
        var isDir: ObjCBool = false
        _ = fileManager.fileExists(atPath: url.path, isDirectory: &isDir)
        if isDir.boolValue { return 0 }
        let attrs = try fileManager.attributesOfItem(atPath: url.path)
        guard let size = attrs[.size] as? NSNumber else {
            throw CocoaError(.fileReadUnknown, userInfo: [NSFilePathErrorKey: url.path])
        }
        return size.int64Value
    }

    class func typeForItem(at url: URL) throws -> Entry.EntryType {
        let fileManager = FileManager()
        guard url.isFileURL, fileManager.itemExists(at: url) else {
            throw CocoaError(.fileReadNoSuchFile, userInfo: [NSFilePathErrorKey: url.path])
        }
        var isDir: ObjCBool = false
        _ = fileManager.fileExists(atPath: url.path, isDirectory: &isDir)
        return isDir.boolValue ? .directory : .file
    }
#endif
}
