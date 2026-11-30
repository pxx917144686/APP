






import Foundation
import Zsign

public enum Zsign {
	
	
	
	static public func certificateDER(p12Data: Data, password: String) -> Data? {
		certificateDERWithError(p12Data: p12Data, password: password).data
	}

	static public func certificateDERWithError(p12Data: Data, password: String) -> (data: Data?, error: String) {
		let data: Data? = p12Data.withUnsafeBytes { raw in
			guard let base = raw.baseAddress else { return nil }
			return p12_certificate_der_data(base, raw.count, password)
		}
		if let data { return (data, "") }
		let message = String(cString: p12_last_error())
		return (nil, message.isEmpty ? "unknown" : message)
	}

	static public func checkSigned(appExecutable: String) -> Bool {
		CheckIfSigned(appExecutable)
	}
	
	
	
	
	
	
	static public func injectDyLib(appExecutable: String, with path: String, weak: Bool = true) -> Bool {
		InjectDyLib(appExecutable, path, weak)
	}
	
	
	
	
	
	static public func removeDylibs(appExecutable: String, using dylibs: [String]) -> Bool  {
		UninstallDylibs(appExecutable, dylibs)
	}
	
	
	
	static public func listDylibs(appExecutable: String) -> [String] {
		ListDylibs(appExecutable)
	}
	
	
	
	
	
	
	static public func changeDylibPath(appExecutable: String, for old: String, with new: String) -> Bool {
		ChangeDylibPath(appExecutable, old, new)
	}
	
	static public func setSkipSignPaths(_ paths: [String]) {
		SetSkipSignPaths(paths)
	}
	
	
	
	
	
	
	
	
	
	
	
	
	
	static public func sign(
		appPath: String = "",
		provisionPath: String = "",
		p12Path: String = "",
		p12Password: String = "",
		entitlementsPath: String = "",
		customIdentifier: String = "",
		customName: String = "",
		customVersion: String = "",
		adhoc: Bool = false,
		removeProvision: Bool = false,
		completion: ((Bool, Error?) -> Void)? = nil
	) -> Bool {
		if zsign(
			appPath,
			provisionPath,
			p12Path,
			p12Password,
			entitlementsPath,
			customIdentifier,
			customName,
			customVersion,
			adhoc,
			removeProvision,
			completion.map { callback in
				{ success, error in
					callback(success, error)
				}
			}
		) != 0 {
			return false
		}
		return true
	}
	
	
	
	
	
	
	static public func checkRevokage(
		provisionPath: String = "",
		p12Path: String = "",
		p12Password: String = "",
		completionHandler: @escaping (Int32, Date?, String?) -> Void
	) {
		checkCert(
			provisionPath,
			p12Path,
			p12Password
		) { status, expirationDate, error in
			completionHandler(status, expirationDate, error)
		}
	}
}
