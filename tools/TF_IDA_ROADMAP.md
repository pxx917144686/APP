# TestFlightServices.framework IDA 逆向：已有成果与可继续挖掘方向

> 基线：2026-12-20 逆向记录（`tools/TF_TRAINS_REVERSE.md`）
> 目标二进制：`/Applications/TestFlight.app/Contents/Frameworks/TestFlightServices.framework/Versions/A/TestFlightServices`
> IDA 工程：`/tmp/TFService.i64`；反编译输出：`/tmp/tf_*.txt`
> 探测环境：Mac 已登录 TestFlight + 设备导出的 `tf-session.json`（`/tmp/tf_session.json`）

---

## 一、已取得的突破（基线）

| # | 成果 | 证据 |
|---|------|------|
| 1 | 历史版本真实接口：`/v2/accounts/{account}/apps/{appID}/platforms/{platform}/trains` 与 `.../trains/{version}/builds` | 反编译 `TFHallidayService` + Mac 实测 HTTP 200 |
| 2 | platformKey 枚举：`ios / appletvos / osx / xros` | `TFPlatformFromString` 反编译 |
| 3 | trains 响应结构：顶层数组，元素含 `trainVersion` + `buildCount` | `TFTrain initWithAppID:platformKey:andDataObject:` |
| 4 | build 对象完整字段（`id`、`cfBundleShortVersion`、`cfBundleVersion`、`betaExternalVersionId`、`expiration`、`fileSize`、`platform`、`whatsNew`、`variantId`、`deviceFamilyInfo`…） | `+[TFAppBuild buildFromDictionary:...]` |
| 5 | 服务根地址 `TFServerRoot()` 默认 `https://testflight.apple.com` | `_TFServerRoot` + `NSUserDefaults serverRootKey` |
| 6 | 鉴权：`X-Session-Id` / `X-Request-Id` / `X-Session-Digest`(SHA1(sessionID+requestID+dsid+salt)) + `X-Apple-AMD-M` 等设备头 | 项目 `TFAPI.signedGET` 实测可用 |
| 7 | 反编译方法论：`idat -B` + idalib Python 脚本（`/tmp/dump_*.py`）批量导出类/方法/常量 | 已沉淀可复用 |

**未充分利用的资产**：框架内还有 100+ 个 TF 类、约 50 条 `/vN/...` 端点字符串、多个数据转换器与批处理/ETag 逻辑，目前只用到了其中 2 个接口。

---

## 二、可继续挖掘方向（按优先级）

### P0 —— 直接提升现有功能（收益大、改动小、已有强证据）

#### 1. `POST /v4/appDetails` 批量详情接口
- **IDA 线索**：`-[TFHallidayService requestAppDetailsForBatch:]` → `setPath:@"/v4/appDetails"`，body `{"apps":[payloadDictionary]}`；`TFHallidayServiceBatchRequest` 的 `payloadDictionary` 字段为 `appId` + `etag`；`TFAppCatalogManager _batchifyRequests:batchSize:` 做分批。
- **价值**：目前 App 列表详情是逐个 app 请求（`allAppDetailsV3`），N 个 app = N 次请求。改成批量后 1 次请求拿一批，直接解决"App 列表加载慢"和请求被取消的问题。
- **可行性**：高。端点、body 字段名已确认，只差响应结构实测。
- **待验证**：① `payloadDictionary` 里 `etag` 是否必填/为空时行为；② 单批上限（`EnhancedAppListMaxBatchSize` 默认值）；③ 响应结构是否与单个 detail 一致；④ 是否需要 account 前缀。

#### 2. 目录 ETag 条件刷新（`If-None-Match`）
- **IDA 线索**：`-[TFHallidayService requestAppListOutlineWithPrefetchCount:lastKnownETag:]` → `GET /v4/apps?allDetailsCount=%ld` + header `If-None-Match`；`TFAppCatalogManager` 有 `_getETagSyncData`、`discardCachedETagsForNextRefresh`。
- **价值**：目录无变化时服务端返回 304，省流量、秒开；配合本地缓存实现"静默刷新"。
- **可行性**：高。标准 HTTP 语义，只需保存上次响应头里的 ETag。
- **待验证**：① ETag 来自响应头还是响应体；② 304 时客户端应保留旧数据；③ `allDetailsCount` 与 prefetch 参数的取值语义。

#### 3. `Link` 头分页（build 列表补全）
- **IDA 线索**：`-[TFHallidayService requestMoreBuildsUsingMoreBuildsURL:completionBlock:]` 解析响应头 `Link` 的 `rel="next"`，并追加 `limit` 参数。
- **价值**：当某版本下 build 很多（当前见过 40 个）时，官方走分页；确认是否存在截断，避免"数量不完整"复发。
- **可行性**：中高。需确认当前接口是否真的会分页返回。
- **待验证**：① `/trains/{version}/builds` 是否返回 `Link` 头；② 单页上限；③ 翻页请求是否要带同样的鉴权头。

#### 4. 构建兼容性 / 变体字段（过滤不可用 build）
- **IDA 线索**：`TFAppBuild` 字段 `compatible`、`deviceFamilyInfo`、`platformCompatible`、`incompatibilityReason`、`compatibilityMessage`、`variantId`、`isUniversal`、`macBuildCompatibility`；`TFBuildVariant`（`variantId`、`deviceModelName`、`osVersion`、`compressionMethod`）。
- **价值**：当前把 `appletvos` 等平台 build 也列出来（用户截图里 5.2.0 出现 3 条含 APPLETVS）。按 `platform == ios` + `compatible` 过滤，UI 只显示本机可装版本，彻底消除"5.2.0 出现 3 个"这类困惑。
- **可行性**：高。字段已在响应里。
- **待验证**：① 当前 iOS build 的 `compatible` 取值；② 是否需要按 `deviceFamilyInfo` 过滤（iPhone/iPad）；③ 变体 build 下载时是否要传 `variantId`。

---

### P1 —— 功能扩展（有明显用户价值，需少量探测）

#### 5. Xcode Cloud 构建组（`ciBuildGroups`）
- **IDA 线索**：`-[TFHallidayService requestBuildGroupsForAppID:platformKey:limit:offset:]` → `/v3/apps/{id}/platforms/{platform}/ciBuildGroups?limit=&offset=`；`TFBuildGroup` 字段 `id/name/count/ciWorkflowName/lastBuildUploadedTime`。
- **实测**：`/v3/accounts/{acc}/apps/{id}/platforms/ios/ciBuildGroups` 返回 200 `{ciBuildGroups:[], offset:""}`（Karing 为空）。
- **价值**：部分用 Xcode Cloud 构建的 App，其 build 可能只在这里；也能给出"构建组名称/工作流"更友好的分组。
- **可行性**：中高（端点通，需找有 ciBuildGroups 的 app）。
- **待验证**：哪些 app 的 `ciBuildGroups` 非空；它们与 trains 数据是否重复；分页 `offset` 语义。

#### 6. 已安装 App 检查更新（`updatableApps`）
- **IDA 线索**：`-[TFHallidayService requestCheckUpdatesForInstalledApps:]` → `POST /v4/accounts/{acc}/updatableApps`，body `{"installedApps":[...]}`。
- **价值**："已安装的 TF App 有新 build 可更新"提醒，贴合下载器定位。
- **可行性**：高（POST 体字段少）。
- **待验证**：`installedApps` 元素结构（bundleId/buildID/version）；返回结构。

#### 7. 安装状态上报（`postInstallStatus`）
- **IDA 线索**：`-[TFHallidayService postInstallStatusForAppID:buildID:bundleID:bundleType:autoUpdate:withStatus:failureReason:...]` → `POST /v1/apps/{appId}/{buildId}/install/status`，body 含 `status`、`bundleId`、`installType`、`isFromAutoUpdate`、`errorCode` 等；`TFJobQueueManager` 负责补发。
- **价值**：官方安装闭环（服务端记录安装/失败），可能影响后续更新提示与统计；也能让 App 在 TestFlight 侧状态一致。
- **可行性**：中（需构造完整 body）。
- **待验证**：状态枚举值（`SUCCESS`/`FAILURE` 等）、哪些字段必填、不上报是否有副作用。

#### 8. App 详情增强（截图 / EULA / 隐私政策 / 支持信息）
- **IDA 线索**：`/v1/apps/{id}/screenshots`（实测 200）、`/v1/apps/{id}/builds/{buildId}/eula`（实测 200）、`/v1/apps/{id}/builds/{buildId}/privacyPolicy`、`fetchCategoriesForAppID:buildID:`；build 字段 `supportEmail`、`privacyPolicyUrl`、`appStoreUrl`、`providerName`、`categories`、`releaseDate`。
- **价值**：App 详情页信息更完整（截图预览、EULA、支持邮箱、开发者站点）。
- **可行性**：高（两个端点已实测 200）。
- **待验证**：截图 URL 拼装规则（`token` → 图片地址）；本地化 `locale` 选择。

#### 9. 公共链接 / 邀请码加入测试
- **IDA 线索**：`/v1/invites/{code}/redeem`、`/v1/invites/{appId}/app`、`requestAppForPublicLinkToken:`、`postAcceptPublicLinkWithToken:`、`dismissPublicLinkWithToken:`。
- **价值**：支持在 App 内直接用公开链接加入 beta，不必跳 TestFlight。
- **可行性**：中（流程步骤多，需抓完整调用序列）。
- **待验证**：token 提取规则（`https://testflight.apple.com/join/XXXX`）；是否需要先接受条款。

#### 10. 下载暂停 / 恢复 / 取消
- **IDA 线索**：`-[TFAppInstallManager asd_pauseInstallationForBundleID:]`、`asd_resumeInstallationForBundleID:`、`asd_cancelInstallationForApp:onCancellation:`。
- **价值**：大包下载可暂停续传（目前只能取消重来）。
- **可行性**：中（取决于项目现有 `TFTransfer` 是否支持断点）。
- **待验证**：官方 pause 是 HTTP Range 续传还是重下；与现有下载器兼容性。

---

### P2 —— 锦上添花 / 研究性

#### 11. APNS 推送注册
- **线索**：`postAPNSToken:autoUpdateToken:vendorID:soundEnabled:badgeEnabled:alertEnabled:` → `/v1/devices/apns`；`TFPushTokens`。
- **价值**：新 build 到达 / 即将过期推送提醒。
- **可行性**：中（需 APNS 环境与推送证书配置）。
- **待验证**：token 上报字段；服务端是否真的下发新 build 推送。

#### 12. 登录 / 会话内部机制（解决覆盖安装后 2FA 失效）
- **线索**：`TFAuthenticationManager`、`TFAccountManager _createAuthenticateTaskWithAccount:delegate:options:`、`_performSandboxAuthenticateWithPromise:productionAccount:delegate:`、`/v1/session/close`（GET 405，应为 POST）、`/v1/tc/{id}/accept`、`/v1/tc/{id}/latest`、`/v3/ru/{id}/accept`。
- **价值**：理解 session 失效原因（覆盖安装后触发重新登录），提升登录态持久化；条款接受流程。
- **可行性**：中。
- **待验证**：session 是否绑定 keychain/设备标识；`/v1/session/close` 的调用时机；T&C 接受是否是登录前置。

#### 13. 服务端配置 / 特性开关
- **线索**：`/v2/properties/testflight`、`/v3/properties/testflight`。
- **价值**：读取服务端开关/限额（如批量上限、功能灰度）。
- **可行性**：中高（简单 GET）。
- **待验证**：返回结构；是否有与分页/批量相关的配置。

#### 14. 本地过期提醒
- **线索**：`TFAppCatalogManager addExpirationObserver:forBuild:`、`expirationNotificationCenter`。
- **价值**：build 即将过期（如剩 7 天）本地通知。
- **可行性**：高（纯本地逻辑，数据已有 `expirationISO`）。
- **待验证**：无需逆向，直接实现即可。

#### 15. 增量包 / 变体下载
- **线索**：`TFServerInstallResponse` 字段 `deltaPackage`、`fullPackage`、`sinf`、`variantId`、`cohortId`、`initialODRSize`；`TFSINF`、`TFTransfer`。
- **价值**：更新时只下差异包，省流量。
- **可行性**：中低（需服务端配合下发 delta，逻辑复杂）。
- **待验证**：install 响应是否返回 deltaPackage；下载与合成流程。

#### 16. 其他低优先项
- `POST /v1/apps/{id}/{buildId}/install/status` 失败重试队列（`TFJobQueueManager`）
- `/v1/messages/{id}/read` 消息已读（未读红点）
- `/v1/apps/{id}/asset-packs/{packId}/installStatus` 资源包（仅当目标 app 使用 background assets）
- `TFCharlesSessionURLProtocol`（框架内置调试抓包钩子，可用于本地联调）

---

## 三、建议优先级顺序

1. **P0-4 兼容性/平台过滤** —— 立刻修复截图里的"5.2.0 出现 3 个"，改动最小、收益立现。
2. **P0-1 批量详情 `/v4/appDetails`** —— 解决 App 列表加载慢（请求数从 N 降到 1/批）。
3. **P0-2 目录 ETag 条件刷新** —— 秒开 + 省流量。
4. **P0-3 Link 分页确认** —— 防止 build 数量被截断（配合已有按需加载）。
5. **P1-8 详情增强（截图/EULA）** —— 低成本丰富页面。
6. **P1-6 已安装 App 检查更新** —— 贴合"下载器"定位。
7. **P1-5 ciBuildGroups** —— 先找样本 app 验证是否非空。
8. **P1-9 公共链接加入**、**P1-7 安装状态上报**、**P1-10 暂停恢复**。
9. **P2 其余**：按兴趣/需求排期。

---

## 四、方法论沉淀（下次逆向直接复用）

1. **静态**：`idat -B` 生成 `.i64`；idalib Python 脚本按类/方法名批量反编译并提取 `CFSTR` 常量（见 `/tmp/dump_*.py`）。
   - 建议固化为 `tools/ida_dump.py`：输入类名关键词，输出方法表 + 端点字符串 + 字段 key。
2. **动态验证（关键）**：Mac 上用真机导出的 `tf-session.json` 写 Swift CLI 直接打接口（`/tmp/probe.swift` 模式），**先在 Mac 验证成功再移植 iOS**——这是本次定位 `/v2/accounts/...` 前缀问题的关键。
3. **进程内调用**：lldb 附加 + `dlopen` 容器内 dylib（`TestFlight` 沙盒可读路径）调用内部 ObjC 方法，用于确认参数/行为。
4. **兜底**：静态反编译只能给出相对路径/字段名，**真实路径前缀、必填参数、分页行为必须以实测响应为准**（本次 404 教训）。

---

## 五、P0 实测结论（2026-12-21）

### 1. 批量详情（已实测通过）
- 正确路径：`POST /v4/accounts/{account}/appDetails`（不带 account 前缀的 `/v4/appDetails` 是 404）
- body：`{"apps":[{"appId": <number>, "etag": null}]}`（appId 用数字；40 个一批返回 200，约 266KB）
- 响应：`{"data":[<与单 app detail 同结构>], "error":null}`
- 实测 20/40 个 app 一批都成功

### 2. ETag 条件刷新（已实测通过）
- `GET /v4/accounts/{account}/apps?allDetailsCount=10000` 响应头带 `Etag: "42d7..."`（带引号）
- 回传时必须**原样带引号**：`If-None-Match: "42d7..."` → **HTTP 304，0 字节**
- 去掉引号 → 200 全量（40009 字节）
- URLSession 要设 `.reloadIgnoringLocalCacheData`，否则可能被本地缓存吞掉 304

### 3. builds 分页（已实测，重要）
- `GET .../trains/{version}/builds` 默认 **limit=20**，响应头带 `X-Total-Count` 和 `Link: <...?offset=...&limit=20&sort=default>; rel="next"`
- 实测 1.2.26：total=31 → 首页 20 条 + 下一页 11 条
- **此前只读第一页，是"数量不完整"的根因之一**
- 另外 `parseTrainBuilds` 递归扫描会把嵌套的 `buildVariant.betaExternalVersionId` 当成 build（20 条被算成 40 条）→ 已改为只读 `data` 顶层数组

### 4. 平台过滤
- build 的 `platform` 字段为 `ios` / `appletvos` 等；截图里 5.2.0 出现 3 条含 APPLETVS 即因未按 `platform == ios` 过滤
- `compatible` 字段在本会话下全部为 false（不代表不可安装），**不能**用它过滤
