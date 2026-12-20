# TestFlight 历史版本接口逆向记录（2026-12-20）

## 验证环境
- Mac 已登录 TestFlight.app（账号 pxx917144686@163.com），client 4.4.0
- IDA Professional 9.5：`/Applications/IDA Professional 9.5.app/Contents/MacOS/idat`
- 目标：`/Applications/TestFlight.app/Contents/Frameworks/TestFlightServices.framework/Versions/A/TestFlightServices`（fat: x86_64 + arm64）
- IDA 工程：`/tmp/TFService.i64`，反编译输出 `/tmp/tf_decomp*.txt`
- SIP disabled、Developer mode enabled → lldb 可附加进程并调用 ObjC 方法

## Mac 上验证结果（关键证据）
Mac TestFlight.app 本地 sqlite 缓存了完整版本组数据：
`~/Library/Containers/com.apple.TestFlight/Data/Library/Application Support/TestFlight/TestFlight.sqlite`

Stash (appID `1596063349`, bundle `ws.stash.app`) 有 **31 个 build**，与官方 UI 截图完全一致：
- 5.2.0：3 条（含 platform=2 的 iPad 变体）
- 5.1.0：5 条
- 3.7.0：13 条
- 3.6.0：8 条

字段（ZTFAPPBUNDLEMODEL）：
- `ZSHORTVERSION` = 版本号（trainVersion）
- `ZBUNDLEVERSION` = build 号
- `ZPLATFORMRAW` = 1=ios, 2=appletvos/ipad, 3=osx, 4=xros
- `ZBUILDID` = build id
- `ZBEVID` = betaExternalVersionId

结论：官方对每个 app 确实有完整历史 build 列表，问题在 iOS 端取数方式。

## 逆向出的官方接口
从 `TFHallidayService` / `TFAppCatalogManager` 反编译：

```
/v2/accounts/{accountID}/apps/{appID}/platforms/{platformKey}/trains                    → 版本组
/v2/accounts/{accountID}/apps/{appID}/platforms/{platformKey}/trains/{train}/builds     → 某版本下 build 列表
```
注意：IDA 反编译里看到的 `/v2/apps/...` 是相对路径，实测必须带 `/v2/accounts/{accountID}/` 前缀，
否则 HTTP 404。这是最初一直失败的根因。

host = `TFServerRoot()` = `https://testflight.apple.com`

## 真机实测验证（2026-12-20 20:39，iPhone 16 Pro Max）

用设备里导出的 tf-session.json 在 Mac 上直接调接口，确认：
- `/v2/apps/{appID}/platforms/ios/trains` → HTTP 404（错误路径）
- `/v2/accounts/{accountID}/apps/{appID}/platforms/ios/trains` → HTTP 200，返回 `{"data":[{"trainVersion":"1.2.29","buildCount":3},...]}`
- builds 子接口同样带 accounts 前缀 → HTTP 200，字段 `id/cfBundleShortVersion/cfBundleVersion/whatsNew/...`

修复路径后真机日志：
```
history: trains ios -> 4 train(s)
history: train ios/1.2.29 -> 6 build(s)
history: train ios/1.2.27 -> 26 build(s)
history: train ios/1.2.26 -> 40 build(s)
history: trains total 43 version/build group(s)
```
UI 截图确认 43 个历史 build 全部列出、可下载。核心需求达成。

### platformKey（`TFPlatformFromString` 反编译实锤）
```
ios → 1
appletvos → 2
osx → 3
xros → 4
```
注意：不是 `iphone/ipad/macos`（那些是设备型号字面量，不是 platformKey）。

### trains 响应解析
`-[TFTrain initWithAppID:platformKey:andDataObject:]` 只读两个 key：
- `trainVersion`（版本号字符串）
- `buildCount`（该版本 build 数）

响应为顶层 NSArray，每个元素交给 TFTrain。

### build 对象字段（`+[TFAppBuild buildFromDictionary:...]`）
`id`, `cfBundleShortVersion`, `cfBundleVersion`, `betaExternalVersionId`,
`externalVersionId`, `expiration`, `manuallyExpiredDate`, `releaseDate`,
`lastModified`, `fileSize`, `fileSizeUncompressed`, `platform`, `platformName`,
`ios`, `osx`, `appletvos`, `xros`, `whatsNew`, `description`,
`deviceFamilyInfo`, `buildRemovalType`, `latestAvailableBuild`

### 鉴权
`TFNetworkManager` 只对 trains 请求加 `X-Apple-Jingle-Correlation-Key` header，
走 NSURLSession 共享 cookie（cookie 在 data-protection Keychain，命令行读不到）。
项目 `TFAPI.signedGET` 用的是 X-Session-Id + X-Session-Digest 那套，与 trains 接口不同——
这可能是 trains 接口在 iOS 端请求失败的潜在原因，需用现有 session 实测确认。

## iOS 端现状
`TFAPI.buildHistory()` 已按上述接口实现（优先 trains，失败回退 v3/v4 detail 递归扫描）。
UI 已按版本组展示（版本号 + N 个 Build）。
当前问题：真机上仍显示少数几个 + 重复，需按本记录校准 platform key 与鉴权。
