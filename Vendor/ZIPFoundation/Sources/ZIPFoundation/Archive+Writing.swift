









import Foundation
#if canImport(Android)
import Android
#endif

extension Archive {
    enum ModifyOperation: Int {
        case remove = -1
        case add = 1
    }

    typealias EndOfCentralDirectoryStructure = (EndOfCentralDirectoryRecord, ZIP64EndOfCentralDirectory?)

    
    
    
    
    
    
    
    
    
    
    
    public func addEntry(with path: String, relativeTo baseURL: URL,
                         compressionMethod: CompressionMethod = .none,
                         bufferSize: Int = defaultWriteChunkSize, progress: Progress? = nil) throws {
        let fileURL = baseURL.appendingPathComponent(path)

        try self.addEntry(with: path, fileURL: fileURL, compressionMethod: compressionMethod,
                          bufferSize: bufferSize, progress: progress)
    }

    
    
    
    
    
    
    
    
    
    
    public func addEntry(with path: String, fileURL: URL, compressionMethod: CompressionMethod = .none,
                         bufferSize: Int = defaultWriteChunkSize, progress: Progress? = nil) throws {
        let fileManager = FileManager()
        guard fileManager.itemExists(at: fileURL) else {
            throw CocoaError(.fileReadNoSuchFile, userInfo: [NSFilePathErrorKey: fileURL.path])
        }
        let type = try FileManager.typeForItem(at: fileURL)
        
        guard type == .symlink || fileManager.isReadableFile(atPath: fileURL.path) else {
            throw CocoaError(.fileReadNoPermission, userInfo: [NSFilePathErrorKey: fileURL.path])
        }
        let modDate = try FileManager.fileModificationDateTimeForItem(at: fileURL)
        let uncompressedSize = type == .directory ? 0 : try FileManager.fileSizeForItem(at: fileURL)
        let permissions = try FileManager.permissionsForItem(at: fileURL)
        var provider: Provider
        switch type {
        case .file:
            let entryFileSystemRepresentation = fileManager.fileSystemRepresentation(withPath: fileURL.path)
            guard let entryFile: FILEPointer = fopen(entryFileSystemRepresentation, "rb") else {
                throw POSIXError(errno, path: url.path)
            }
            defer { fclose(entryFile) }
            provider = { _, _ in return try Data.readChunk(of: bufferSize, from: entryFile) }
            try self.addEntry(with: path, type: type, uncompressedSize: uncompressedSize,
                              modificationDate: modDate, permissions: permissions,
                              compressionMethod: compressionMethod, bufferSize: bufferSize,
                              progress: progress, provider: provider)
        case .directory:
            provider = { _, _ in return Data() }
            try self.addEntry(with: path.hasSuffix("/") ? path : path + "/",
                              type: type, uncompressedSize: uncompressedSize,
                              modificationDate: modDate, permissions: permissions,
                              compressionMethod: compressionMethod, bufferSize: bufferSize,
                              progress: progress, provider: provider)
        case .symlink:
            provider = { _, _ -> Data in
                let linkDestination = try fileManager.destinationOfSymbolicLink(atPath: fileURL.path)
                let linkFileSystemRepresentation = fileManager.fileSystemRepresentation(withPath: linkDestination)
                let linkLength = Int(strlen(linkFileSystemRepresentation))
                let linkBuffer = UnsafeBufferPointer(start: linkFileSystemRepresentation, count: linkLength)
                return Data(buffer: linkBuffer)
            }
            try self.addEntry(with: path, type: type, uncompressedSize: uncompressedSize,
                              modificationDate: modDate, permissions: permissions,
                              compressionMethod: compressionMethod, bufferSize: bufferSize,
                              progress: progress, provider: provider)
        }
    }

    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public func addEntry(with path: String, type: Entry.EntryType, uncompressedSize: Int64,
                         modificationDate: Date = Date(), permissions: UInt16? = nil,
                         compressionMethod: CompressionMethod = .none, bufferSize: Int = defaultWriteChunkSize,
                         progress: Progress? = nil, provider: Provider) throws {
        guard self.accessMode != .read else { throw ArchiveError.unwritableArchive }
        
        
        let linkData = type == .symlink ? try Self.readLinkDestination(size: uncompressedSize, from: provider) : nil
        let uncompressedSize = linkData.map { Int64($0.count) } ?? uncompressedSize
        
        let compressionMethod = type == .file ? compressionMethod : .none
        progress?.totalUnitCount = type == .directory ? defaultDirectoryUnitCount : uncompressedSize
        let (eocdRecord, zip64EOCD) = (self.endOfCentralDirectoryRecord, self.zip64EndOfCentralDirectory)
        guard self.offsetToStartOfCentralDirectory <= Int64.max else {
            throw ArchiveError.invalidCentralDirectoryOffset
        }
        var startOfCD = Int64(self.offsetToStartOfCentralDirectory)
        let existingSize = self.sizeOfCentralDirectory
        let existingData = try self.readCentralDirectoryData(at: startOfCD, size: existingSize)
        fseeko(self.archiveFile, zip_off_t(startOfCD), SEEK_SET)
        let fileHeaderStart = Int64(ftello(self.archiveFile))
        guard fileHeaderStart >= 0 else { throw ArchiveError.unwritableArchive }

        let modDateTime = modificationDate.fileModificationDateTime
        defer { fflush(self.archiveFile) }
        do {
            
            var localFileHeader = try self.writeLocalFileHeader(path: path, compressionMethod: compressionMethod,
                                                                size: (UInt64(uncompressedSize), 0), checksum: 0,
                                                                modificationDateTime: modDateTime)
            
            let (written, checksum) = try self.writeEntry(uncompressedSize: uncompressedSize, type: type,
                                                          compressionMethod: compressionMethod, bufferSize: bufferSize,
                                                          progress: progress) { position, size in
                return try linkData ?? provider(position, size)
            }
            startOfCD = Int64(ftello(self.archiveFile))
            guard startOfCD >= 0 else { throw ArchiveError.unwritableArchive }

            
            fseeko(self.archiveFile, zip_off_t(fileHeaderStart), SEEK_SET)
            localFileHeader = try self.writeLocalFileHeader(path: path, compressionMethod: compressionMethod,
                                                            size: (UInt64(uncompressedSize), UInt64(written)),
                                                            checksum: checksum, modificationDateTime: modDateTime)
            
            fseeko(self.archiveFile, zip_off_t(startOfCD), SEEK_SET)
            _ = try Data.writeLargeChunk(existingData, size: existingSize, bufferSize: bufferSize, to: archiveFile)
            let permissions = permissions ?? (type == .directory ? defaultDirectoryPermissions : defaultFilePermissions)
            let externalAttributes = FileManager.externalFileAttributesForEntry(of: type, permissions: permissions)
            let centralDir = try self.writeCentralDirectoryStructure(localFileHeader: localFileHeader,
                                                                     relativeOffset: UInt64(fileHeaderStart),
                                                                     externalFileAttributes: externalAttributes)
            
            let startOfEOCD = Int64(ftello(self.archiveFile))
            guard startOfEOCD >= 0 else { throw ArchiveError.unwritableArchive }

            let eocd = try
                self.writeEndOfCentralDirectory(centralDirectoryStructure: centralDir,
                                                startOfCentralDirectory: UInt64(startOfCD),
                                                startOfEndOfCentralDirectory: UInt64(startOfEOCD), operation: .add)
            (self.endOfCentralDirectoryRecord, self.zip64EndOfCentralDirectory) = eocd
        } catch ArchiveError.cancelledOperation {
            try rollback(UInt64(fileHeaderStart), (existingData, existingSize), bufferSize, eocdRecord, zip64EOCD)
            throw ArchiveError.cancelledOperation
        }
    }

    
    
    
    
    
    
    
    public func remove(_ entry: Entry, bufferSize: Int = defaultReadChunkSize, progress: Progress? = nil) throws {
        guard self.accessMode != .read else { throw ArchiveError.unwritableArchive }
        let (tempArchive, tempDir) = try self.makeTempArchive()
        defer { tempDir.map { try? FileManager().removeItem(at: $0) } }
        progress?.totalUnitCount = self.totalUnitCountForRemoving(entry)
        var centralDirectoryData = Data()
        for currentEntry in self where currentEntry != entry {
            let cds = currentEntry.centralDirectoryStructure
            let entryStart = cds.effectiveRelativeOffsetOfLocalHeader
            guard entryStart <= Int64.max else { throw ArchiveError.invalidLocalHeaderDataOffset }
            
            
            
            let updatedOffset = Int64(ftello(tempArchive.archiveFile))
            guard updatedOffset >= 0 else { throw ArchiveError.unwritableArchive }
            fseeko(self.archiveFile, zip_off_t(entryStart), SEEK_SET)
            let provider: Provider = { (_, chunkSize) -> Data in
                return try Data.readChunk(of: chunkSize, from: self.archiveFile)
            }
            let consumer: Consumer = {
                if progress?.isCancelled == true { throw ArchiveError.cancelledOperation }
                _ = try Data.write(chunk: $0, to: tempArchive.archiveFile)
                progress?.completedUnitCount += Int64($0.count)
            }
            guard currentEntry.localSize <= Int64.max else { throw ArchiveError.invalidLocalHeaderSize }
            _ = try Data.consumePart(of: Int64(currentEntry.localSize), chunkSize: bufferSize,
                                     provider: provider, consumer: consumer)
            let updatedCentralDirectory = try updateOffsetInCentralDirectory(centralDirectoryStructure: cds,
                                                                             updatedOffset: UInt64(updatedOffset))
            centralDirectoryData.append(updatedCentralDirectory.data)
        }
        let startOfCentralDirectory = Int64(ftello(tempArchive.archiveFile))
        guard startOfCentralDirectory >= 0 else { throw ArchiveError.unwritableArchive }

        _ = try Data.write(chunk: centralDirectoryData, to: tempArchive.archiveFile)
        let startOfEndOfCentralDirectory = Int64(ftello(tempArchive.archiveFile))
        guard startOfEndOfCentralDirectory >= 0 else { throw ArchiveError.unwritableArchive }

        tempArchive.endOfCentralDirectoryRecord = self.endOfCentralDirectoryRecord
        tempArchive.zip64EndOfCentralDirectory = self.zip64EndOfCentralDirectory
        let ecodStructure = try
            tempArchive.writeEndOfCentralDirectory(centralDirectoryStructure: entry.centralDirectoryStructure,
                                                   startOfCentralDirectory: UInt64(startOfCentralDirectory),
                                                   startOfEndOfCentralDirectory: UInt64(startOfEndOfCentralDirectory),
                                                   operation: .remove)
        (tempArchive.endOfCentralDirectoryRecord, tempArchive.zip64EndOfCentralDirectory) = ecodStructure
        (self.endOfCentralDirectoryRecord, self.zip64EndOfCentralDirectory) = ecodStructure
        fflush(tempArchive.archiveFile)
        try self.replaceCurrentArchive(with: tempArchive)
    }

    func replaceCurrentArchive(with archive: Archive) throws {
        if self.isMemoryArchive {
            #if swift(>=5.0) && (os(macOS) || os(iOS) || os(tvOS) || os(visionOS) || os(watchOS) || os(Linux))
            guard let data = archive.data else {
                throw ArchiveError.unwritableArchive
            }

            let config = try Archive.makeBackingConfiguration(for: data, mode: .update)
            self.archiveFile = config.file
            self.memoryFile = config.memoryFile
            self.endOfCentralDirectoryRecord = config.endOfCentralDirectoryRecord
            self.zip64EndOfCentralDirectory = config.zip64EndOfCentralDirectory
            #endif
        } else {
            let fileManager = FileManager()
            #if os(macOS) || os(iOS) || os(tvOS) || os(visionOS) || os(watchOS)
            do {
                _ = try fileManager.replaceItemAt(self.url, withItemAt: archive.url)
            } catch {
                _ = try fileManager.removeItem(at: self.url)
                _ = try fileManager.moveItem(at: archive.url, to: self.url)
            }
            #else
            _ = try fileManager.removeItem(at: self.url)
            _ = try fileManager.moveItem(at: archive.url, to: self.url)
            #endif
            let fileSystemRepresentation = fileManager.fileSystemRepresentation(withPath: self.url.path)
            guard let file = fopen(fileSystemRepresentation, "rb+") else { throw ArchiveError.unreadableArchive }

            self.archiveFile = file
        }
    }
}



private extension Archive {

    static func readLinkDestination(size: Int64, from provider: Provider) throws -> Data {
        guard size >= 0, let count = Int(exactly: size) else { throw ArchiveError.invalidEntrySize }
        return try provider(0, count)
    }

    
    
    
    
    
    func readCentralDirectoryData(at offset: Int64, size: UInt64) throws -> Data {
        fseeko(self.archiveFile, 0, SEEK_END)
        let archiveLength = Int64(ftello(self.archiveFile))
        guard archiveLength >= offset, size <= UInt64(archiveLength - offset) else {
            throw ArchiveError.invalidCentralDirectorySize
        }
        fseeko(self.archiveFile, zip_off_t(offset), SEEK_SET)
        let data = try Data.readChunk(of: Int(size), from: self.archiveFile)
        guard data.count == Int(size) else { throw ArchiveError.invalidCentralDirectorySize }

        return data
    }

    func updateOffsetInCentralDirectory(centralDirectoryStructure: CentralDirectoryStructure,
                                        updatedOffset: UInt64) throws -> CentralDirectoryStructure {
        let updatedStructure = CentralDirectoryStructure(centralDirectoryStructure: centralDirectoryStructure,
                                                         updatedOffset: updatedOffset)
        
        guard let updatedStructure = updatedStructure else { throw ArchiveError.invalidCentralDirectorySize }
        return updatedStructure
    }

    func rollback(_ localFileHeaderStart: UInt64, _ existingCentralDirectory: (data: Data, size: UInt64),
                  _ bufferSize: Int, _ endOfCentralDirRecord: EndOfCentralDirectoryRecord,
                  _ zip64EndOfCentralDirectory: ZIP64EndOfCentralDirectory?) throws {
        fflush(self.archiveFile)
        ftruncate(fileno(self.archiveFile), zip_off_t(localFileHeaderStart))
        fseeko(self.archiveFile, zip_off_t(localFileHeaderStart), SEEK_SET)
        _ = try Data.writeLargeChunk(existingCentralDirectory.data, size: existingCentralDirectory.size,
                                     bufferSize: bufferSize, to: archiveFile)
        if let zip64EOCD = zip64EndOfCentralDirectory {
            _ = try Data.write(chunk: zip64EOCD.data, to: self.archiveFile)
        }
        _ = try Data.write(chunk: endOfCentralDirRecord.data, to: self.archiveFile)
    }

    func makeTempArchive() throws -> (Archive, URL?) {
        var archive: Archive
        var url: URL?
        if self.isMemoryArchive {
            #if swift(>=5.0) && (os(macOS) || os(iOS) || os(tvOS) || os(visionOS) || os(watchOS) || os(Linux))
            archive = try Archive(data: Data(), accessMode: .create,
                                  pathEncoding: self.pathEncoding)
            #else
            fatalError("Memory archives are unsupported.")
            #endif
        } else {
            let manager = FileManager()
            let tempDir = URL.temporaryReplacementDirectoryURL(for: self)
            let uniqueString = ProcessInfo.processInfo.globallyUniqueString
            let tempArchiveURL = tempDir.appendingPathComponent(uniqueString)
            try manager.createParentDirectoryStructure(for: tempArchiveURL)
            let tempArchive = try Archive(url: tempArchiveURL, accessMode: .create)
            archive = tempArchive
            url = tempDir
        }
        return (archive, url)
    }
}
