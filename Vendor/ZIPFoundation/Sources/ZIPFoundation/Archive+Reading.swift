









import Foundation
#if canImport(Android)
import Android
#endif

extension Archive {
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public func extract(_ entry: Entry, to url: URL, bufferSize: Int = defaultReadChunkSize,
                        skipCRC32: Bool = false,
                        symlinksValidWithin: URL? = nil,
                        progress: Progress? = nil) throws -> CRC32 {
        guard bufferSize > 0 else {
            throw ArchiveError.invalidBufferSize
        }
        let fileManager = FileManager()
        var checksum = CRC32(0)
        switch entry.type {
        case .file:
            guard fileManager.itemExists(at: url) == false else {
                throw CocoaError(.fileWriteFileExists, userInfo: [NSFilePathErrorKey: url.path])
            }
            try fileManager.createParentDirectoryStructure(for: url)
            let destinationRepresentation = fileManager.fileSystemRepresentation(withPath: url.path)
            guard let destinationFile: FILEPointer = fopen(destinationRepresentation, "wb+") else {
                throw POSIXError(errno, path: url.path)
            }
            defer { fclose(destinationFile) }
            let consumer = { _ = try Data.write(chunk: $0, to: destinationFile) }
            checksum = try self.extract(entry, bufferSize: bufferSize, skipCRC32: skipCRC32,
                                        progress: progress, consumer: consumer)
        case .directory:
            let consumer = { (_: Data) in
                try fileManager.createDirectory(at: url, withIntermediateDirectories: true, attributes: nil)
            }
            checksum = try self.extract(entry, bufferSize: bufferSize, skipCRC32: skipCRC32,
                                        progress: progress, consumer: consumer)
        case .symlink:
            guard fileManager.itemExists(at: url) == false else {
                throw CocoaError(.fileWriteFileExists, userInfo: [NSFilePathErrorKey: url.path])
            }
            let linkPath: String
            (linkPath, checksum) = try self.readSymbolicLinkDestination(of: entry, bufferSize: bufferSize,
                                                                        skipCRC32: skipCRC32, progress: progress)

            
            
            let parentURL = url.deletingLastPathComponent()
            let isContained = URL.isSymlinkDestination(linkPath, ofSymlinkIn: parentURL,
                                                       containedIn: symlinksValidWithin ?? parentURL)
            guard isContained else { throw ArchiveError.uncontainedSymlink }

            try fileManager.createParentDirectoryStructure(for: url)
            try fileManager.createSymbolicLink(atPath: url.path, withDestinationPath: linkPath)
        }
        try fileManager.transferAttributes(from: entry, toItemAtURL: url)
        return checksum
    }

    
    
    
    
    
    
    
    
    
    
    public func extract(_ entry: Entry, bufferSize: Int = defaultReadChunkSize, skipCRC32: Bool = false,
                        progress: Progress? = nil, consumer: Consumer) throws -> CRC32 {
        guard bufferSize > 0 else {
            throw ArchiveError.invalidBufferSize
        }
        var checksum = CRC32(0)
        let localFileHeader = entry.localFileHeader
        guard entry.dataOffset <= Int64.max else { throw ArchiveError.invalidLocalHeaderDataOffset }
        fseeko(self.archiveFile, zip_off_t(entry.dataOffset), SEEK_SET)
        progress?.totalUnitCount = self.totalUnitCountForReading(entry)
        switch entry.type {
        case .file, .symlink:
            guard let compressionMethod = CompressionMethod(rawValue: localFileHeader.compressionMethod) else {
                throw ArchiveError.invalidCompressionMethod
            }
            switch compressionMethod {
            case .none: checksum = try self.readUncompressed(entry: entry, bufferSize: bufferSize,
                                                             skipCRC32: skipCRC32, progress: progress, with: consumer)
            case .deflate: checksum = try self.readCompressed(entry: entry, bufferSize: bufferSize,
                                                              skipCRC32: skipCRC32, progress: progress, with: consumer)
            }
        case .directory:
            try consumer(Data())
            progress?.completedUnitCount = self.totalUnitCountForReading(entry)
        }
        return checksum
    }
}

extension Archive {

    func readSymbolicLinkDestination(of entry: Entry, bufferSize: Int, skipCRC32: Bool,
                                     progress: Progress? = nil) throws -> (String, CRC32) {
        
        
        let size = entry.readSize
        guard size <= maxSymbolicLinkDestinationSize else { throw ArchiveError.invalidEntryPath }

        
        var linkData = Data()
        let checksum = try self.extract(entry, bufferSize: bufferSize, skipCRC32: skipCRC32, progress: progress,
                                        consumer: { (data) in
            guard linkData.count + data.count <= maxSymbolicLinkDestinationSize else {
                throw ArchiveError.invalidEntryPath
            }
            linkData.append(data)
        })
        guard let linkPath = String(data: linkData, encoding: .utf8) else { throw ArchiveError.invalidEntryPath }
        
        guard linkPath.utf8.contains(0) == false else { throw ArchiveError.invalidEntryPath }

        return (linkPath, checksum)
    }
}
