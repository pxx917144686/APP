import Foundation

#if canImport(Glibc)
import Glibc
#else
import Darwin
#endif

final class ADILibrary {
    let path: String
    private var handle: UnsafeMutableRawPointer?

    enum Symbol {
        static let loadLibraryWithPath = "kq56gsgHG6"
        static let setAndroidID = "Sph98paBcz"
        static let setProvisioningPath = "nf92ngaK92"
        static let provisioningErase = "p435tmhbla"
        static let provisioningStart = "rsegvyrt87"
        static let synchronize = "tn46gtiuhw"
        static let provisioningDestroy = "fy34trz2st"
        static let provisioningEnd = "uv5t6nhkui"
        static let getLoginCode = "aslgmuibau"
        static let dispose = "jk24uiwqrg"
        static let otpRequest = "qi864985u0"
    }


    typealias LoadLibraryWithPath = @convention(c) (UnsafePointer<CChar>?) -> CInt
    typealias SetAndroidID = @convention(c) (UnsafePointer<CChar>?, UInt32) -> CInt
    typealias SetProvisioningPath = @convention(c) (UnsafePointer<CChar>?) -> CInt
    typealias ProvisioningErase = @convention(c) (UInt) -> CInt
    typealias Synchronize = @convention(c) (UInt, UnsafePointer<UInt8>?, UInt32,
                                            UnsafeMutablePointer<UnsafeMutablePointer<UInt8>?>?, UnsafeMutablePointer<UInt32>?,
                                            UnsafeMutablePointer<UnsafeMutablePointer<UInt8>?>?, UnsafeMutablePointer<UInt32>?) -> CInt
    typealias ProvisioningDestroy = @convention(c) (UInt32) -> CInt
    typealias ProvisioningEnd = @convention(c) (UInt32, UnsafePointer<UInt8>?, UInt32,
                                                UnsafePointer<UInt8>?, UInt32) -> CInt
    typealias ProvisioningStart = @convention(c) (UInt, UnsafePointer<UInt8>?, UInt32,
                                                  UnsafeMutablePointer<UnsafeMutablePointer<UInt8>?>?, UnsafeMutablePointer<UInt32>?,
                                                  UnsafeMutablePointer<UInt32>?) -> CInt
    typealias GetLoginCode = @convention(c) (UInt) -> CInt
    typealias Dispose = @convention(c) (UnsafeMutableRawPointer?) -> CInt
    typealias OTPRequest = @convention(c) (UInt,
                                           UnsafeMutablePointer<UnsafeMutablePointer<UInt8>?>?, UnsafeMutablePointer<UInt32>?,
                                           UnsafeMutablePointer<UnsafeMutablePointer<UInt8>?>?, UnsafeMutablePointer<UInt32>?) -> CInt

    private var pLoad: LoadLibraryWithPath?
    private var pSetAndroidID: SetAndroidID?
    private var pSetPath: SetProvisioningPath?
    private var pErase: ProvisioningErase?
    private var pSync: Synchronize?
    private var pDestroy: ProvisioningDestroy?
    private var pEnd: ProvisioningEnd?
    private var pStart: ProvisioningStart?
    private var pLoginCode: GetLoginCode?
    private var pDispose: Dispose?
    private var pOTP: OTPRequest?

    private(set) var loadedSymbols: [String: Bool] = [:]

    init?(path: String) {
        self.path = path
        guard let handle = dlopen(path, RTLD_NOW | RTLD_LOCAL) else {
            fputs("dlopen 失败: \(String(cString: dlerror()))\n", stderr)
            return nil
        }
        self.handle = handle
        func typed<T>(_ name: String, as type: T.Type) -> T? {
            guard let ptr = load(name) else { return nil }
            return unsafeBitCast(ptr, to: T.self)
        }
        pLoad = typed(Symbol.loadLibraryWithPath, as: LoadLibraryWithPath.self)
        pSetAndroidID = typed(Symbol.setAndroidID, as: SetAndroidID.self)
        pSetPath = typed(Symbol.setProvisioningPath, as: SetProvisioningPath.self)
        pErase = typed(Symbol.provisioningErase, as: ProvisioningErase.self)
        pSync = typed(Symbol.synchronize, as: Synchronize.self)
        pDestroy = typed(Symbol.provisioningDestroy, as: ProvisioningDestroy.self)
        pEnd = typed(Symbol.provisioningEnd, as: ProvisioningEnd.self)
        pStart = typed(Symbol.provisioningStart, as: ProvisioningStart.self)
        pLoginCode = typed(Symbol.getLoginCode, as: GetLoginCode.self)
        pDispose = typed(Symbol.dispose, as: Dispose.self)
        pOTP = typed(Symbol.otpRequest, as: OTPRequest.self)
        loadedSymbols = [
            Symbol.loadLibraryWithPath: pLoad != nil,
            Symbol.setAndroidID: pSetAndroidID != nil,
            Symbol.setProvisioningPath: pSetPath != nil,
            Symbol.provisioningErase: pErase != nil,
            Symbol.provisioningStart: pStart != nil,
            Symbol.synchronize: pSync != nil,
            Symbol.provisioningDestroy: pDestroy != nil,
            Symbol.provisioningEnd: pEnd != nil,
            Symbol.getLoginCode: pLoginCode != nil,
            Symbol.dispose: pDispose != nil,
            Symbol.otpRequest: pOTP != nil
        ]
    }

    deinit {
        if let handle { dlclose(handle) }
    }

    private func load(_ name: String) -> UnsafeMutableRawPointer? {
        dlsym(handle, name)
    }


    func loadLibrary(at path: String) -> CInt {
        guard let pLoad else { return -999 }
        return pLoad(path)
    }

    func setAndroidID(_ id: String) -> CInt {
        guard let pSetAndroidID else { return -999 }
        return pSetAndroidID(id, UInt32(id.utf8.count))
    }

    func setProvisioningPath(_ path: String) -> CInt {
        guard let pSetPath else { return -999 }
        return pSetPath(path)
    }

    func isMachineProvisioned(dsId: UInt) -> (CInt, Bool) {
        guard let pLoginCode else { return (-999, false) }
        let rc = pLoginCode(dsId)
        return (rc, rc == 0)
    }

    func otpRequest(dsId: UInt) -> (CInt, Data, Data) {
        guard let pOTP else { return (-999, Data(), Data()) }
        var mid: UnsafeMutablePointer<UInt8>?
        var midLen: UInt32 = 0
        var otp: UnsafeMutablePointer<UInt8>?
        var otpLen: UInt32 = 0
        let rc = pOTP(dsId, &mid, &midLen, &otp, &otpLen)
        defer {
            if let mid { pDispose?(mid) }
            if let otp { pDispose?(otp) }
        }
        return (rc, buffer(mid, midLen), buffer(otp, otpLen))
    }

    func provisioningStart(dsId: UInt, spim: Data) -> (CInt, Data, UInt32) {
        guard let pStart else { return (-999, Data(), 0) }
        var cpim: UnsafeMutablePointer<UInt8>?
        var cpimLen: UInt32 = 0
        var session: UInt32 = 0
        let rc = spim.withUnsafeBytes { bytes -> CInt in
            pStart(dsId, UnsafeMutablePointer(mutating: bytes.baseAddress?.assumingMemoryBound(to: UInt8.self)),
                   UInt32(bytes.count), &cpim, &cpimLen, &session)
        }
        defer {
            if let cpim { pDispose?(cpim) }
        }
        return (rc, buffer(cpim, cpimLen), session)
    }

    func synchronize(dsId: UInt, serverMetadata: Data) -> (CInt, Data, Data) {
        guard let pSync else { return (-999, Data(), Data()) }
        var mid: UnsafeMutablePointer<UInt8>?
        var midLen: UInt32 = 0
        var srm: UnsafeMutablePointer<UInt8>?
        var srmLen: UInt32 = 0
        let rc = serverMetadata.withUnsafeBytes { bytes -> CInt in
            pSync(dsId, UnsafeMutablePointer(mutating: bytes.baseAddress?.assumingMemoryBound(to: UInt8.self)),
                  UInt32(bytes.count), &mid, &midLen, &srm, &srmLen)
        }
        defer {
            if let mid { pDispose?(mid) }
            if let srm { pDispose?(srm) }
        }
        return (rc, buffer(mid, midLen), buffer(srm, srmLen))
    }

    func provisioningEnd(session: UInt32, ptm: Data, trustKey: Data) -> CInt {
        guard let pEnd else { return -999 }
        return ptm.withUnsafeBytes { ptmBytes -> CInt in
            trustKey.withUnsafeBytes { keyBytes -> CInt in
                pEnd(session, UnsafeMutablePointer(mutating: ptmBytes.baseAddress?.assumingMemoryBound(to: UInt8.self)),
                     UInt32(ptmBytes.count), UnsafeMutablePointer(mutating: keyBytes.baseAddress?.assumingMemoryBound(to: UInt8.self)),
                     UInt32(keyBytes.count))
            }
        }
    }

    func provisioningDestroy(session: UInt32) -> CInt {
        guard let pDestroy else { return -999 }
        return pDestroy(session)
    }

    func provisioningErase(dsId: UInt, confirmDangerous: Bool) -> CInt {
        guard confirmDangerous, let pErase else { return -998 }
        return pErase(dsId)
    }


    private func buffer(_ ptr: UnsafeMutablePointer<UInt8>?, _ len: UInt32) -> Data {
        guard let ptr, len > 0 else { return Data() }
        return Data(bytes: ptr, count: Int(len))
    }
}

enum ADIErrorName {
    static func name(_ code: CInt) -> String {
        switch code {
        case 0: return "OK"
        case -45061: return "DEVICE_NOT_PROVISIONED"
        case -45063: return "PENDING_ADI_SESSION"
        case -45064: return "INVALID_SESSION"
        case -22410: return "AUTH_BLOCKED_503"
        default: return "UNKNOWN(\(code))"
        }
    }
}
