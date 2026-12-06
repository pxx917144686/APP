import Foundation


func printUsage() {
    print("""
    ADIOracle — Apple ADI 语料录制/对照工具

    子命令:
      info     --lib <path>              探测库与符号可用性（无副作用，双平台可用）
      record   --lib <path> --seed <n>   录制语料 → stdout JSON（容器内运行）
               --out <file>
      provision --lib <path> --seed <n>  Apple 供应往返 + 已供应态 OTP 语料（容器内运行）
               --dsid -2
      provision-start --lib <path> --spim-file <f>   用宿主传来的真 spim 启动供应（容器内）
                      --state-dir <dir> --out session.json
      provision-finish --lib <path> --finish-file <f> 用宿主传来的 ptm/tk 完成供应 + OTP 语料（容器内）
                      --state-dir <dir> --out corpus.json
      compare   <a.json> <b.json>        逐条对照两份语料（M2/M3 验收）
    """)
}

let arguments = CommandLine.arguments
guard arguments.count >= 2 else {
    printUsage()
    exit(2)
}

func argValue(_ name: String) -> String? {
    if let i = arguments.firstIndex(of: name), arguments.count > i + 1 {
        return arguments[i + 1]
    }
    return nil
}

switch arguments[1] {
case "info":
    guard let libPath = argValue("--lib") else {
        fputs("缺少 --lib\n", stderr); exit(2)
    }
    guard let lib = ADILibrary(path: libPath) else { exit(1) }
    print("库: \(libPath)")
    for (symbol, ok) in lib.loadedSymbols.sorted(by: { $0.key < $1.key }) {
        print("\(ok ? "✅" : "❌") \(symbol)")
    }

case "record":
    guard let libPath = argValue("--lib"),
          let seedText = argValue("--seed"), let seed = UInt64(seedText) else {
        fputs("缺少 --lib 或 --seed\n", stderr); exit(2)
    }
    guard let lib = ADILibrary(path: libPath) else { exit(1) }
    do {
        let provisioningDir = argValue("--provisioning-dir") ?? NSTemporaryDirectory() + "/adi-kit-oracle"
        try FileManager.default.createDirectory(atPath: provisioningDir, withIntermediateDirectories: true)
        _ = lib.setProvisioningPath(provisioningDir)
        let androidID = argValue("--android-id") ?? "adikit-oracle"
        _ = lib.setAndroidID(androidID)
        _ = lib.loadLibrary(at: libPath)
        let dsId = UInt(argValue("--dsid") ?? "") ?? 1_234_567_890

        var entries: [CorpusEntry] = []
        var input = SeededInput(seed: seed)

        print("→ ADIGetLoginCode"); fflush(stdout)
        let (codeRC, provisioned) = lib.isMachineProvisioned(dsId: dsId)
        print("← ADIGetLoginCode rc=\(codeRC) (\(ADIErrorName.name(codeRC)))"); fflush(stdout)
        entries.append(CorpusEntry(
            function: "ADIGetLoginCode", seed: seed,
            inputs: ["dsid": String(dsId)],
            outputs: [:],
            errorCode: codeRC, errorName: ADIErrorName.name(codeRC), recordedAt: Date()
        ))

        print("→ ADIOTPRequest"); fflush(stdout)
        let (otpRC, mid, otp) = lib.otpRequest(dsId: dsId)
        print("← ADIOTPRequest rc=\(otpRC) (\(ADIErrorName.name(otpRC))) mid=\(mid.count)B otp=\(otp.count)B"); fflush(stdout)
        entries.append(CorpusEntry(
            function: "ADIOTPRequest", seed: seed,
            inputs: ["dsid": String(dsId)],
            outputs: ["mid": mid.hex, "otp": otp.hex],
            errorCode: otpRC, errorName: ADIErrorName.name(otpRC), recordedAt: Date()
        ))

        print("→ ADIProvisioningStart"); fflush(stdout)
        let spim = input.bytes(64)
        let (startRC, cpim, session) = lib.provisioningStart(dsId: dsId, spim: spim)
        print("← ADIProvisioningStart rc=\(startRC) (\(ADIErrorName.name(startRC))) cpim=\(cpim.count)B session=\(session)"); fflush(stdout)
        entries.append(CorpusEntry(
            function: "ADIProvisioningStart", seed: seed,
            inputs: ["dsid": String(dsId), "spim": spim.hex],
            outputs: ["cpim": cpim.hex, "session": String(session)],
            errorCode: startRC, errorName: ADIErrorName.name(startRC), recordedAt: Date()
        ))

        #if canImport(Glibc)
        let platform = "linux-arm64"
        #else
        let platform = "darwin"
        #endif
        let corpus = Corpus(
            libraryPath: libPath,
            platform: platform,
            recordedAt: Date(),
            entries: entries
        )
        let data = try corpus.encoded()
        if let out = argValue("--out") {
            try data.write(to: URL(fileURLWithPath: out))
            print("语料已写入 \(out)（\(entries.count) 条，provisioned=\(provisioned)）")
        } else {
            print(String(decoding: data, as: UTF8.self))
        }
    } catch {
        fputs("录制失败: \(error)\n", stderr)
        exit(1)
    }

case "provision":
    guard let libPath = argValue("--lib"),
          let seedText = argValue("--seed"), let seed = UInt64(seedText) else {
        fputs("缺少 --lib 或 --seed\n", stderr); exit(2)
    }
    guard let lib = ADILibrary(path: libPath) else { exit(1) }
    do {
        let stateDir = argValue("--state-dir") ?? "/work/adi-state"
        try FileManager.default.createDirectory(atPath: stateDir, withIntermediateDirectories: true)
        _ = lib.setProvisioningPath(stateDir)
        let androidID = argValue("--android-id") ?? "adikit-oracle"
        _ = lib.setAndroidID(androidID)
        _ = lib.loadLibrary(at: libPath)
        let dsId: UInt = (argValue("--dsid") == "-2" || argValue("--dsid") == nil) ? UInt.max - 1 : (UInt(argValue("--dsid") ?? "") ?? 1_234_567_890)

        let flow = ProvisionFlow(dsId: dsId)
        let corpus = try await flow.run(lib: lib, seed: seed, out: argValue("--out"))
        print("供应流程完成，语料 \(corpus.entries.count) 条")
    } catch {
        fputs("供应失败: \(error)\n", stderr)
        exit(1)
    }

case "provision-start":
    guard let libPath = argValue("--lib"),
          let spimFile = argValue("--spim-file") else {
        fputs("缺少 --lib 或 --spim-file\n", stderr); exit(2)
    }
    guard let lib = ADILibrary(path: libPath) else { exit(1) }
    do {
        let stateDir = argValue("--state-dir") ?? "/work/adi-state"
        try FileManager.default.createDirectory(atPath: stateDir, withIntermediateDirectories: true)
        _ = lib.setProvisioningPath(stateDir)
        _ = lib.setAndroidID(argValue("--android-id") ?? "adikit-oracle")
        _ = lib.loadLibrary(at: libPath)
        let dsId: UInt = (argValue("--dsid") == "-2" || argValue("--dsid") == nil) ? UInt.max - 1 : (UInt(argValue("--dsid") ?? "") ?? 1_234_567_890)

        let spimB64 = try String(contentsOfFile: spimFile, encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard let spim = Data(base64Encoded: spimB64) else {
            throw FlowError.missingKey("spim base64 解码")
        }
        print("spim=\(spim.count)B, 运行 ADIProvisioningStart..."); fflush(stdout)
        let (startRC, cpim, session) = lib.provisioningStart(dsId: dsId, spim: spim)
        print("rc=\(startRC) (\(ADIErrorName.name(startRC))) cpim=\(cpim.count)B session=\(session)"); fflush(stdout)
        guard startRC == 0, !cpim.isEmpty else {
            throw FlowError.missingKey("ProvisioningStart 未成功（rc=\(startRC)）")
        }
        let sessionJSON = """
        {"session": \(session), "cpim": "\(cpim.base64EncodedString())", "dsid": "\(dsId)"}
        """
        let sessionOut = argValue("--out") ?? "/work/adi-state/session.json"
        try sessionJSON.write(to: URL(fileURLWithPath: sessionOut), atomically: true, encoding: .utf8)
        print("session.json 已写出"); fflush(stdout)

        guard argValue("--await-finish") != nil else { return }
        let finishPath = argValue("--finish-file") ?? (stateDir + "/finish.json")
        print("轮询等待 finish.json（最长 240s）..."); fflush(stdout)
        var waited = 0
        while !FileManager.default.fileExists(atPath: finishPath), waited < 240 {
            Thread.sleep(forTimeInterval: 2); waited += 2
        }
        guard FileManager.default.fileExists(atPath: finishPath) else {
            throw FlowError.missingKey("等待 finish.json 超时")
        }
        let finishJSON = try String(contentsOfFile: finishPath, encoding: .utf8)
        guard let obj = try JSONSerialization.jsonObject(with: Data(finishJSON.utf8)) as? [String: Any],
              let ptmB64 = obj["ptm"] as? String, let tkB64 = obj["tk"] as? String,
              let ptm = Data(base64Encoded: ptmB64), let trustKey = Data(base64Encoded: tkB64) else {
            throw FlowError.missingKey("finish.json 解析")
        }
        print("ADIProvisioningEnd session=\(session)..."); fflush(stdout)
        let endRC = lib.provisioningEnd(session: session, ptm: ptm, trustKey: trustKey)
        print("rc=\(endRC) (\(ADIErrorName.name(endRC)))"); fflush(stdout)
        guard endRC == 0 else { throw FlowError.missingKey("ProvisioningEnd rc=\(endRC)") }

        print("已供应态 OTP 采样 ×3"); fflush(stdout)
        for i in 0..<3 {
            let (otpRC, mid, otp) = lib.otpRequest(dsId: dsId)
            print("OTP样本\(i + 1) rc=\(otpRC) (\(ADIErrorName.name(otpRC))) mid=\(mid.count)B otp=\(otp.count)B"); fflush(stdout)
            entries.append(CorpusEntry(
                function: "ADIOTPRequest", seed: seed + UInt64(i),
                inputs: ["dsid": String(dsId)],
                outputs: ["mid": mid.hex, "otp": otp.hex],
                errorCode: otpRC, errorName: ADIErrorName.name(otpRC), recordedAt: Date()
            ))
            if i < 2 { Thread.sleep(forTimeInterval: 1) }
        }
        let finalCorpus = Corpus(libraryPath: "patched-provisioned", platform: "linux-amd64",
                                 recordedAt: Date(), entries: entries)
        let finalData = try finalCorpus.encoded()
        let corpusOut = argValue("--out") ?? "/work/corpus-provisioned.json"
        try finalData.write(to: URL(fileURLWithPath: corpusOut))
        print("✅✅ 已供应态完整语料写入 \(corpusOut)（\(finalCorpus.entries.count) 条）"); fflush(stdout)
    } catch {
        fputs("provision-start 失败: \(error)\n", stderr)
        exit(1)
    }

case "provision-finish":
    guard let libPath = argValue("--lib"),
          let finishFile = argValue("--finish-file") else {
        fputs("缺少 --lib 或 --finish-file\n", stderr); exit(2)
    }
    guard let lib = ADILibrary(path: libPath) else { exit(1) }
    do {
        let stateDir = argValue("--state-dir") ?? "/work/adi-state"
        _ = lib.setProvisioningPath(stateDir)
        _ = lib.setAndroidID(argValue("--android-id") ?? "adikit-oracle")
        _ = lib.loadLibrary(at: libPath)
        let finishJSON = try String(contentsOfFile: finishFile, encoding: .utf8)
        guard let sessionData = finishJSON.data(using: .utf8),
              let obj = try JSONSerialization.jsonObject(with: sessionData) as? [String: Any],
              let session = obj["session"] as? UInt32,
              let rinfo = obj["rinfo"] as? String,
              let ptmB64 = obj["ptm"] as? String,
              let tkB64 = obj["tk"] as? String,
              let ptm = Data(base64Encoded: ptmB64),
              let trustKey = Data(base64Encoded: tkB64) else {
            throw FlowError.missingKey("finish.json 解析")
        }
        print("rinfo=\(rinfo), ptm=\(ptm.count)B, tk=\(trustKey.count)B, session=\(session)"); fflush(stdout)
        let endRC = lib.provisioningEnd(session: session, ptm: ptm, trustKey: trustKey)
        print("ADIProvisioningEnd rc=\(endRC) (\(ADIErrorName.name(endRC)))"); fflush(stdout)
        guard endRC == 0 else { throw FlowError.missingKey("ProvisioningEnd rc=\(endRC)") }

        let dsId: UInt = (argValue("--dsid") == "-2" || argValue("--dsid") == nil) ? UInt.max - 1 : (UInt(argValue("--dsid") ?? "") ?? 1_234_567_890)
        let seed = UInt64(argValue("--seed") ?? "42") ?? 42
        var entries: [CorpusEntry] = []
        let (codeRC, provisioned) = lib.isMachineProvisioned(dsId: dsId)
        print("供应态 rc=\(codeRC) (\(ADIErrorName.name(codeRC))) provisioned=\(provisioned)"); fflush(stdout)
        for i in 0..<3 {
            let (otpRC, mid, otp) = lib.otpRequest(dsId: dsId)
            print("OTP样本\(i + 1) rc=\(otpRC) (\(ADIErrorName.name(otpRC))) mid=\(mid.count)B otp=\(otp.count)B"); fflush(stdout)
            entries.append(CorpusEntry(
                function: "ADIOTPRequest", seed: seed + UInt64(i),
                inputs: ["dsid": String(dsId)],
                outputs: ["mid": mid.hex, "otp": otp.hex],
                errorCode: otpRC, errorName: ADIErrorName.name(otpRC), recordedAt: Date()
            ))
            if i < 2 { Thread.sleep(forTimeInterval: 1) }
        }
        let corpus = Corpus(libraryPath: "patched-provisioned", platform: "linux-amd64",
                            recordedAt: Date(), entries: entries)
        let data = try corpus.encoded()
        let out = argValue("--out") ?? "/work/corpus-provisioned.json"
        try data.write(to: URL(fileURLWithPath: out))
        print("✅ 已供应态语料写入 \(out)（\(entries.count) 条）")
    } catch {
        fputs("provision-finish 失败: \(error)\n", stderr)
        exit(1)
    }

case "compare":
    guard arguments.count >= 4,
          let a = try? Corpus.decode(from: Data(contentsOf: URL(fileURLWithPath: arguments[2]))),
          let b = try? Corpus.decode(from: Data(contentsOf: URL(fileURLWithPath: arguments[3]))) else {
        fputs("用法: compare <a.json> <b.json>\n", stderr); exit(2)
    }
    for line in Corpus.compare(a, b) {
        print(line)
    }
    if Corpus.compare(a, b).contains(where: { $0.hasPrefix("❌") || $0.hasPrefix("⚠️") }) {
        exit(1)
    }

default:
    printUsage()
    exit(2)
}

extension Data {
    var hex: String {
        map { String(format: "%02x", $0) }.joined()
    }
}
