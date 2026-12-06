import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import FoundationXML

struct ProvisionFlow {
    let dsId: UInt

    static let lookupURL = "https://gsa.apple.com/grandslam/GsService2/lookup"
    static let userAgent = "akd/1.0 CFNetwork/1404.0.5 Darwin/22.3.0"

    private func deviceHeaders() -> [String: String] {
        let devicePath = ProcessInfo.processInfo.environment["ADI_DEVICE_JSON"] ?? "/work/oracle-libs/device.json"
        var headers = [
            "X-Mme-Device-Id": "",
            "X-MMe-Client-Info": "",
            "X-Apple-I-MD-LU": ""
        ]
        if let data = FileManager.default.contents(atPath: devicePath),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            headers["X-Mme-Device-Id"] = obj["UUID"] as? String ?? ""
            headers["X-MMe-Client-Info"] = obj["clientInfo"] as? String ?? ""
            headers["X-Apple-I-MD-LU"] = obj["localUUID"] as? String ?? ""
        }
        if let override = ProcessInfo.processInfo.environment["ADI_CLIENT_INFO"] {
            headers["X-MMe-Client-Info"] = override
        }
        return headers
    }

    private func applyHeaders(_ request: inout URLRequest, clientTime: String) {
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.setValue("keep-alive", forHTTPHeaderField: "Connection")
        request.setValue("Setup", forHTTPHeaderField: "X-Apple-Client-App-Name")
        request.setValue(clientTime, forHTTPHeaderField: "X-Apple-I-Client-Time")
        for (k, v) in deviceHeaders() { request.setValue(v, forHTTPHeaderField: k) }
    }

    private func httpPOST(_ url: String, body: String, clientTime: String) async throws -> String {
        var request: URLRequest
        if let relay = Self.relayBase {
            request = URLRequest(url: URL(string: relay + "/relay")!)
            request.setValue(url, forHTTPHeaderField: "X-Relay-URL")
        } else {
            request = URLRequest(url: URL(string: url)!)
        }
        request.httpMethod = "POST"
        applyHeaders(&request, clientTime: clientTime)
        request.httpBody = Data(body.utf8)
        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, http.statusCode != 200 {
            throw FlowError.http(status: http.statusCode, body: String(decoding: data, as: UTF8.self).prefix(800).description)
        }
        return String(decoding: data, as: UTF8.self)
    }

    static var relayBase: String? {
        ProcessInfo.processInfo.environment["ADI_RELAY_BASE"]
    }

    static func plistStringValue(_ xml: String, key: String) -> String? {
        guard let keyRange = xml.range(of: "<key>\(key)</key>") else { return nil }
        guard let stringRange = xml[keyRange.upperBound...].range(of: "<string>") else { return nil }
        guard let endRange = xml[stringRange.upperBound...].range(of: "</string>") else { return nil }
        return String(xml[stringRange.upperBound..<endRange.lowerBound])
    }

    private func clientTime() -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.string(from: Date())
    }

    func run(lib: ADILibrary, seed: UInt64, out: String?) async throws -> Corpus {
        var entries: [CorpusEntry] = []

        print("→ [1/6] 拉取 URLBag（gsa lookup）"); fflush(stdout)
        let lookupTarget = Self.lookupURL
        var request: URLRequest
        if let relay = Self.relayBase {
            request = URLRequest(url: URL(string: relay + "/relay")!)
            request.setValue(lookupTarget, forHTTPHeaderField: "X-Relay-URL")
        } else {
            request = URLRequest(url: URL(string: lookupTarget)!)
        }
        applyHeaders(&request, clientTime: clientTime())
        let (lookupData, _) = try await URLSession.shared.data(for: request)
        let lookupXML = String(decoding: lookupData, as: UTF8.self)
        guard let startURL = Self.plistStringValue(lookupXML, key: "midStartProvisioning"),
              let finishURL = Self.plistStringValue(lookupXML, key: "midFinishProvisioning") else {
            throw FlowError.missingKey("midStartProvisioning/midFinishProvisioning")
        }
        print("  start=\(startURL)"); fflush(stdout)
        print("  finish=\(finishURL)"); fflush(stdout)

        print("→ [2/6] POST midStartProvisioning（空请求）"); fflush(stdout)
        let emptyPlist = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0">
        <dict>
        \t<key>Header</key>
        \t<dict/>
        \t<key>Request</key>
        \t<dict/>
        </dict>
        </plist>
        """
        let startResponse = try await httpPOST(startURL, body: emptyPlist, clientTime: clientTime())
        guard let spimB64 = Self.plistStringValue(startResponse, key: "spim") else {
            throw FlowError.http(status: 0, body: "start 响应缺少 spim，原始体：\n\(startResponse.prefix(1200))")
        }
        guard let spim = Data(base64Encoded: spimB64) else {
            throw FlowError.missingKey("spim base64 解码")
        }
        print("  spim=\(spim.count)B"); fflush(stdout)

        print("→ [3/6] ADIProvisioningStart（真 spim）"); fflush(stdout)
        let (startRC, cpim, session) = lib.provisioningStart(dsId: dsId, spim: spim)
        print("  rc=\(startRC) (\(ADIErrorName.name(startRC))) cpim=\(cpim.count)B session=\(session)"); fflush(stdout)
        entries.append(CorpusEntry(
            function: "ADIProvisioningStart", seed: seed,
            inputs: ["dsid": String(dsId), "spim": spim.hex],
            outputs: ["cpim": cpim.hex, "session": String(session)],
            errorCode: startRC, errorName: ADIErrorName.name(startRC), recordedAt: Date()
        ))
        guard startRC == 0, !cpim.isEmpty else {
            throw FlowError.missingKey("ProvisioningStart 未成功（rc=\(startRC)）")
        }

        print("→ [4/6] POST midFinishProvisioning（cpim）"); fflush(stdout)
        let cpimB64 = cpim.base64EncodedString()
        let finishPlist = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0">
        <dict>
        \t<key>Header</key>
        \t<dict/>
        \t<key>Request</key>
        \t<dict>
        \t\t<key>cpim</key>
        \t\t<string>\(cpimB64)</string>
        \t</dict>
        </dict>
        </plist>
        """
        let finishResponse = try await httpPOST(finishURL, body: finishPlist, clientTime: clientTime())
        guard let rinfo = Self.plistStringValue(finishResponse, key: "X-Apple-I-MD-RINFO"),
              let ptmB64 = Self.plistStringValue(finishResponse, key: "ptm"),
              let tkB64 = Self.plistStringValue(finishResponse, key: "tk"),
              let ptm = Data(base64Encoded: ptmB64),
              let trustKey = Data(base64Encoded: tkB64) else {
            throw FlowError.http(status: 0, body: "finish 响应缺少 RINFO/ptm/tk，原始体：\n\(finishResponse.prefix(1200))")
        }
        print("  rinfo=\(rinfo) ptm=\(ptm.count)B tk=\(trustKey.count)B"); fflush(stdout)

        print("→ [5/6] ADIProvisioningEnd"); fflush(stdout)
        let endRC = lib.provisioningEnd(session: session, ptm: ptm, trustKey: trustKey)
        print("  rc=\(endRC) (\(ADIErrorName.name(endRC)))"); fflush(stdout)
        entries.append(CorpusEntry(
            function: "ADIProvisioningEnd", seed: seed,
            inputs: ["session": String(session), "ptm": ptm.hex, "tk": trustKey.hex],
            outputs: [:],
            errorCode: endRC, errorName: ADIErrorName.name(endRC), recordedAt: Date()
        ))

        print("→ [6/6] 已供应态 OTP 采样 ×3"); fflush(stdout)
        let (codeRC, provisioned) = lib.isMachineProvisioned(dsId: dsId)
        print("  供应态 rc=\(codeRC) (\(ADIErrorName.name(codeRC))) provisioned=\(provisioned)"); fflush(stdout)
        for i in 0..<3 {
            let (otpRC, mid, otp) = lib.otpRequest(dsId: dsId)
            print("  样本\(i + 1) rc=\(otpRC) (\(ADIErrorName.name(otpRC))) mid=\(mid.count)B otp=\(otp.count)B"); fflush(stdout)
            entries.append(CorpusEntry(
                function: "ADIOTPRequest", seed: seed + UInt64(i),
                inputs: ["dsid": String(dsId)],
                outputs: ["mid": mid.hex, "otp": otp.hex],
                errorCode: otpRC, errorName: ADIErrorName.name(otpRC), recordedAt: Date()
            ))
            if i < 2 { try await Task.sleep(for: .seconds(1)) }
        }

        let corpus = Corpus(libraryPath: "patched-provisioned", platform: "linux-amd64",
                            recordedAt: Date(), entries: entries)
        let data = try corpus.encoded()
        if let out {
            try data.write(to: URL(fileURLWithPath: out))
            print("语料已写入 \(out)（\(entries.count) 条）")
        } else {
            print(String(decoding: data, as: UTF8.self))
        }
        return corpus
    }
}

enum FlowError: Error, CustomStringConvertible {
    case http(status: Int, body: String)
    case missingKey(String)

    var description: String {
        switch self {
        case .http(let status, let body): return "HTTP \(status)：\(body)"
        case .missingKey(let key): return "响应缺少键 \(key)"
        }
    }
}
