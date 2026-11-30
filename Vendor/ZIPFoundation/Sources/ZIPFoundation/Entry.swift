









import Foundation
#if canImport(CoreFoundation)
import CoreFoundation
#endif
#if canImport(Android)
import Android
#endif





public struct Entry: Equatable {
    
    public enum EntryType: Int {
        
        case file
        
        case directory
        
        case symlink

        init(mode: mode_t) {
            switch mode & S_IFMT {
            case S_IFDIR:
                self = .directory
            case S_IFLNK:
                self = .symlink
            default:
                self = .file
            }
        }
    }

    enum OSType: UInt {
        case msdos = 0
        case unix = 3
        case osx = 19
        case unused = 20
    }

    struct LocalFileHeader: DataSerializable {
        let localFileHeaderSignature = UInt32(localFileHeaderStructSignature)
        let versionNeededToExtract: UInt16
        let generalPurposeBitFlag: UInt16
        let compressionMethod: UInt16
        let lastModFileTime: UInt16
        let lastModFileDate: UInt16
        let crc32: UInt32
        let compressedSize: UInt32
        let uncompressedSize: UInt32
        let fileNameLength: UInt16
        let extraFieldLength: UInt16
        static let size = 30
        let fileNameData: Data
        let extraFieldData: Data
        var extraFields: [ExtensibleDataField]?
    }

    struct DataDescriptor<T: BinaryInteger>: DataSerializable {
        let data: Data
        let dataDescriptorSignature = UInt32(dataDescriptorStructSignature)
        let crc32: UInt32
        
        
        let compressedSize: T
        let uncompressedSize: T
        
        let hasSignature: Bool
        static var memoryLengthOfSize: Int { MemoryLayout<T>.size }
        
        static var size: Int { memoryLengthOfSize * 2 + 8 }
        
        var encodedSize: Int { self.hasSignature ? Self.size : Self.size - MemoryLayout<UInt32>.size }
    }

    typealias DefaultDataDescriptor = DataDescriptor<UInt32>
    typealias ZIP64DataDescriptor = DataDescriptor<UInt64>

    struct CentralDirectoryStructure: DataSerializable {
        let centralDirectorySignature = UInt32(centralDirectoryStructSignature)
        let versionMadeBy: UInt16
        let versionNeededToExtract: UInt16
        let generalPurposeBitFlag: UInt16
        let compressionMethod: UInt16
        let lastModFileTime: UInt16
        let lastModFileDate: UInt16
        let crc32: UInt32
        let compressedSize: UInt32
        let uncompressedSize: UInt32
        let fileNameLength: UInt16
        let extraFieldLength: UInt16
        let fileCommentLength: UInt16
        let diskNumberStart: UInt16
        let internalFileAttributes: UInt16
        let externalFileAttributes: UInt32
        let relativeOffsetOfLocalHeader: UInt32
        static let size = 46
        let fileNameData: Data
        let extraFieldData: Data
        let fileCommentData: Data

        var extraFields: [ExtensibleDataField]?
        var usesDataDescriptor: Bool { return (self.generalPurposeBitFlag & (1 << 3 )) != 0 }
        var usesUTF8PathEncoding: Bool { return (self.generalPurposeBitFlag & (1 << 11 )) != 0 }
        var isEncrypted: Bool { return (self.generalPurposeBitFlag & (1 << 0)) != 0 }
        var isZIP64: Bool {
            
            
            return UInt8(truncatingIfNeeded: self.versionNeededToExtract) >= 45 || zip64ExtendedInformation != nil
        }
    }
    
    
    
    
    public func path(using encoding: String.Encoding) -> String {
        return String(pathData: self.centralDirectoryStructure.fileNameData, encoding: encoding)
    }
    
    
    
    
    public var path: String {
        let encoding = self.centralDirectoryStructure.usesUTF8PathEncoding ? String.Encoding.utf8 : .codepage437
        return self.path(using: encoding)
    }
    
    
    
    public var fileAttributes: [FileAttributeKey: Any] {
        return FileManager.attributes(from: self)
    }
    
    
    
    public var checksum: CRC32 {
        
        
        let centralDirectoryStructure = self.centralDirectoryStructure
        if centralDirectoryStructure.usesDataDescriptor {
            if let descriptor = self.zip64DataDescriptor, descriptor.matchesSizes(of: centralDirectoryStructure) {
                return descriptor.crc32
            }
            if let descriptor = self.dataDescriptor, descriptor.matchesSizes(of: centralDirectoryStructure) {
                return descriptor.crc32
            }
        }
        return centralDirectoryStructure.crc32
    }
    
    public var type: EntryType {
        
        let osTypeRaw = self.centralDirectoryStructure.versionMadeBy >> 8
        let osType = OSType(rawValue: UInt(osTypeRaw)) ?? .unused
        var isDirectory = self.path.hasSuffix("/")
        switch osType {
        case .unix, .osx:
            
            let modeValue = UInt16(truncatingIfNeeded: self.centralDirectoryStructure.externalFileAttributes >> 16)
            let mode = mode_t(modeValue) & S_IFMT
            switch mode {
            case S_IFREG:
                
                
                
                return isDirectory ? .directory : .file
            case S_IFDIR:
                return .directory
            case S_IFLNK:
                return .symlink
            default:
                return isDirectory ? .directory : .file
            }
        case .msdos:
            isDirectory = isDirectory || ((centralDirectoryStructure.externalFileAttributes >> 4) == 0x01)
            fallthrough 
        default: return isDirectory ? .directory : .file
        }
    }
    
    public var isCompressed: Bool {
        self.localFileHeader.compressionMethod != CompressionMethod.none.rawValue
    }
    
    
    
    
    public var compressedSize: UInt64 {
        return self.centralDirectoryStructure.effectiveCompressedSize
    }
    
    
    
    
    public var uncompressedSize: UInt64 {
        return self.centralDirectoryStructure.effectiveUncompressedSize
    }
    
    var readSize: UInt64 {
        return self.isCompressed ? self.uncompressedSize : self.compressedSize
    }
    
    var localSize: UInt64 {
        let localFileHeader = self.localFileHeader
        var extraDataLength = Int(localFileHeader.fileNameLength)
        extraDataLength += Int(localFileHeader.extraFieldLength)
        var size = UInt64(LocalFileHeader.size + extraDataLength)
        let dataSize = self.compressedSize
        
        guard dataSize <= Int64.max else { return .max }
        size += dataSize
        
        if let zip64DataDescriptor = self.zip64DataDescriptor {
            size += UInt64(zip64DataDescriptor.encodedSize)
        } else if let dataDescriptor = self.dataDescriptor {
            size += UInt64(dataDescriptor.encodedSize)
        }
        return size
    }
    var dataOffset: UInt64 {
        var dataOffset = self.centralDirectoryStructure.effectiveRelativeOffsetOfLocalHeader
        dataOffset += UInt64(LocalFileHeader.size)
        dataOffset += UInt64(self.localFileHeader.fileNameLength)
        dataOffset += UInt64(self.localFileHeader.extraFieldLength)
        return dataOffset
    }
    let centralDirectoryStructure: CentralDirectoryStructure
    let localFileHeader: LocalFileHeader
    let dataDescriptor: DefaultDataDescriptor?
    let zip64DataDescriptor: ZIP64DataDescriptor?

    public static func == (lhs: Entry, rhs: Entry) -> Bool {
        return lhs.path == rhs.path
            && lhs.localFileHeader.crc32 == rhs.localFileHeader.crc32
            && lhs.centralDirectoryStructure.effectiveRelativeOffsetOfLocalHeader
            == rhs.centralDirectoryStructure.effectiveRelativeOffsetOfLocalHeader
    }

    init?(centralDirectoryStructure: CentralDirectoryStructure,
          localFileHeader: LocalFileHeader,
          dataDescriptor: DefaultDataDescriptor? = nil,
          zip64DataDescriptor: ZIP64DataDescriptor? = nil) {
        
        guard !centralDirectoryStructure.isEncrypted else { return nil }
        self.centralDirectoryStructure = centralDirectoryStructure
        self.localFileHeader = localFileHeader
        self.dataDescriptor = dataDescriptor
        self.zip64DataDescriptor = zip64DataDescriptor
    }
}

extension Entry.CentralDirectoryStructure {

    init(localFileHeader: Entry.LocalFileHeader, fileAttributes: UInt32, relativeOffset: UInt32,
         extraField: (length: UInt16, data: Data)) {
        self.versionMadeBy = UInt16(789)
        self.versionNeededToExtract = localFileHeader.versionNeededToExtract
        self.generalPurposeBitFlag = localFileHeader.generalPurposeBitFlag
        self.compressionMethod = localFileHeader.compressionMethod
        self.lastModFileTime = localFileHeader.lastModFileTime
        self.lastModFileDate = localFileHeader.lastModFileDate
        self.crc32 = localFileHeader.crc32
        self.compressedSize = localFileHeader.compressedSize
        self.uncompressedSize = localFileHeader.uncompressedSize
        self.fileNameLength = localFileHeader.fileNameLength
        self.extraFieldLength = extraField.length
        self.fileCommentLength = UInt16(0)
        self.diskNumberStart = UInt16(0)
        self.internalFileAttributes = UInt16(0)
        self.externalFileAttributes = fileAttributes
        self.relativeOffsetOfLocalHeader = relativeOffset
        self.fileNameData = localFileHeader.fileNameData
        self.extraFieldData = extraField.data
        self.fileCommentData = Data()
        if let zip64ExtendedInformation = Entry.ZIP64ExtendedInformation.scanForZIP64Field(in: self.extraFieldData,
                                                                                           fields: self.validFields) {
            self.extraFields = [zip64ExtendedInformation]
        }
    }

    
    
    
    
    
    init?(centralDirectoryStructure: Entry.CentralDirectoryStructure, updatedOffset: UInt64) {
        let relativeOffset = updatedOffset < maxOffsetOfLocalFileHeader ? UInt32(updatedOffset) : UInt32.max
        var versionNeededToExtract = centralDirectoryStructure.versionNeededToExtract
        var extraFieldData = centralDirectoryStructure.extraFieldData
        let existingInfo = centralDirectoryStructure.zip64ExtendedInformation
        
        
        if existingInfo != nil || relativeOffset == .max {
            
            let zip64FieldData = centralDirectoryStructure.zip64FieldData(forOffset: updatedOffset,
                                                                          usingPlaceholder: relativeOffset == .max)
            
            
            
            let needsZIP64Version = zip64FieldData != nil || centralDirectoryStructure.usesDataDescriptor
            if needsZIP64Version,
               UInt8(truncatingIfNeeded: versionNeededToExtract) < UInt8(Archive.Version.v45.rawValue) {
                versionNeededToExtract = (versionNeededToExtract & 0xff00) | Archive.Version.v45.rawValue
            }
            
            
            if existingInfo != nil {
                extraFieldData = Entry.ZIP64ExtendedInformation
                    .extraFieldData(replacingZIP64FieldIn: extraFieldData, with: zip64FieldData)
            } else if let zip64FieldData = zip64FieldData {
                extraFieldData = zip64FieldData + extraFieldData
            }
        }
        guard extraFieldData.count <= Int(UInt16.max) else { return nil }
        self.extraFieldData = extraFieldData
        
        
        self.versionNeededToExtract = versionNeededToExtract
        self.extraFieldLength = UInt16(extraFieldData.count)
        self.relativeOffsetOfLocalHeader = relativeOffset
        self.versionMadeBy = centralDirectoryStructure.versionMadeBy
        self.generalPurposeBitFlag = centralDirectoryStructure.generalPurposeBitFlag
        self.compressionMethod = centralDirectoryStructure.compressionMethod
        self.lastModFileTime = centralDirectoryStructure.lastModFileTime
        self.lastModFileDate = centralDirectoryStructure.lastModFileDate
        self.crc32 = centralDirectoryStructure.crc32
        self.compressedSize = centralDirectoryStructure.compressedSize
        self.uncompressedSize = centralDirectoryStructure.uncompressedSize
        self.fileNameLength = centralDirectoryStructure.fileNameLength
        self.fileCommentLength = centralDirectoryStructure.fileCommentLength
        self.diskNumberStart = centralDirectoryStructure.diskNumberStart
        self.internalFileAttributes = centralDirectoryStructure.internalFileAttributes
        self.externalFileAttributes = centralDirectoryStructure.externalFileAttributes
        self.fileNameData = centralDirectoryStructure.fileNameData
        self.fileCommentData = centralDirectoryStructure.fileCommentData
        if let zip64ExtendedInformation = Entry.ZIP64ExtendedInformation.scanForZIP64Field(in: self.extraFieldData,
                                                                                           fields: self.validFields) {
            self.extraFields = [zip64ExtendedInformation]
        }
    }
}

extension Entry.CentralDirectoryStructure {

    
    
    
    func zip64FieldData(forOffset offset: UInt64, usingPlaceholder: Bool) -> Data? {
        let existingInfo = self.zip64ExtendedInformation
        
        var fields = existingInfo == nil ? [] : self.validFields.filter { $0 != .relativeOffsetOfLocalHeader }
        if usingPlaceholder { fields.append(.relativeOffsetOfLocalHeader) }
        guard fields.isEmpty == false else { return nil }

        let emptyInfo = Entry.ZIP64ExtendedInformation(dataSize: 0, uncompressedSize: 0, compressedSize: 0,
                                                       relativeOffsetOfLocalHeader: 0, diskNumberStart: 0)
        return (existingInfo ?? emptyInfo).data(containing: fields, relativeOffsetOfLocalHeader: offset)
    }

    var effectiveCompressedSize: UInt64 {
        if self.isZIP64, self.compressedSize == .max,
           let compressedSize = self.zip64ExtendedInformation?.compressedSize {
            return compressedSize
        }
        return UInt64(compressedSize)
    }
    var effectiveUncompressedSize: UInt64 {
        if self.isZIP64, self.uncompressedSize == .max,
           let uncompressedSize = self.zip64ExtendedInformation?.uncompressedSize {
            return uncompressedSize
        }
        return UInt64(uncompressedSize)
    }
    var effectiveRelativeOffsetOfLocalHeader: UInt64 {
        if self.isZIP64, self.relativeOffsetOfLocalHeader == .max,
           let offset = self.zip64ExtendedInformation?.relativeOffsetOfLocalHeader {
            return offset
        }
        return UInt64(relativeOffsetOfLocalHeader)
    }
}
