



































#if os(Windows)

import Foundation
import WinSDK

typealias mode_t = UInt16




let S_IFMT: mode_t = 0o170000
let S_IFREG: mode_t = 0o100000
let S_IFDIR: mode_t = 0o040000
let S_IFLNK: mode_t = 0o120000




typealias suseconds_t = Int32



func timegm(_ time: UnsafeMutablePointer<tm>) -> time_t {
    return _mkgmtime(time)
}








func fseeko(_ stream: UnsafeMutablePointer<FILE>, _ offset: Int64, _ whence: Int32) -> Int32 {
    return _fseeki64(stream, offset, whence)
}





func ftello(_ stream: UnsafeMutablePointer<FILE>) -> Int64 {
    return _ftelli64(stream)
}




func ftruncate(_ descriptor: Int32, _ length: Int64) -> Int32 {
    return _chsize_s(descriptor, length) == 0 ? 0 : -1
}

#endif









#if os(Windows)
typealias zip_off_t = Int64
#else
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#elseif canImport(Android)
import Android
#else
#error("Unsupported platform: ZIPFoundation needs a C library that exposes off_t.")
#endif
typealias zip_off_t = off_t
#endif




#if !canImport(ObjectiveC)
func autoreleasepool<Result>(invoking body: () throws -> Result) rethrows -> Result {
    return try body()
}
#endif

