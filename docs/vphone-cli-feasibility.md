# 在 APP 项目里实现 vphone-cli 虚拟机 —— 可行性评估

评估对象：[Lakr233/vphone-cli](https://github.com/Lakr233/vphone-cli)（MIT，Swift，约 1.7 万 Star）
评估对象项目：本仓库 `APP`（iOS App，`SDKROOT = iphoneos`，部署目标 iOS 16/17，iPhone/iPad）
评估日期：2026-12-14

---

## 一、结论

| 方案 | 可行性 | 说明 |
| --- | --- | --- |
| **A. 在 APP（iOS 端）内直接跑 vphone 虚拟机** | ❌ **不可行（0%）** | 不是"工作量大"，而是平台层面没有这条路径：iOS 没有 Virtualization/Hypervisor 框架，vphone-vm 依赖的 Apple 私有虚拟化 entitlement 在 iOS 上无法获得。 |
| **B. 把 vphone 的"虚拟机能力"做成 macOS 伴侣程序，iPhone 端做远程控制/投屏** | ✅ **可行（推荐）** | 复用官方 `VPhone.bundle` + `vphone-cli`，手机端通过 `/v1/host/screen` WebSocket（HEVC/H.264 硬件编码）+ `input.*` RPC 实现"手机上看/操作虚拟 iPhone"。 |
| **C. 在项目里新写一个 macOS 版启动器（Launchpad 替代品）** | ✅ 可行，但分发受限 | MIT 允许复用；但运行需要用户在 macOS 恢复模式执行 `csrutil allow-research-guests enable`、并对 `vphone-vm` 做 AMFI 放行，**无法上架 Mac App Store**，只能官网/公证直发。 |
| **D. 自研 iOS 模拟器/模拟执行（类 QEMU/UTM）在 iPhone 上跑 iOS** | ❌ 不可行 | iOS 无 KVM/EL2 用户态虚拟化接口、无 JIT、App 沙盒与 jetsam 内存限制；且没有可在其上启动的 iOS 镜像与引导链。 |
| **E. 纯 UI 概念/演示（假虚拟机界面）** | ✅ 可行但无实际价值 | 仅展示，不构成虚拟机。 |

> 一句话：**"把虚拟机搬进 iOS App" 这条路线在当前 iOS 平台上不存在。** 能落地的是"Mac 上跑虚拟机 + iPhone 做远程客户端"，而不是把 vphone 集成进 `APP` 的 iOS target。

---

## 二、vphone-cli 到底是什么（已核实）

- 定位：在**物理 Apple Silicon Mac** 上用 Apple `Virtualization.framework` + PCC research VM 启动**真实 iOS 系统**，面向安全研究/逆向/调试。
- 组成四个程序：
  - `vphone-launchpad`：macOS App，负责下载固件、打补丁、恢复系统、启动 VM；
  - `vphone-cli`：无私有权限的命令行，负责固件准备、恢复、机器管理；
  - `vphone-vm`：**带 Apple 私有虚拟化 entitlement 的、真正跑 VM 的 macOS 进程**；
  - `vphoned`：编译为 **iOS** 的守护进程，安装在**虚拟机内部**（不是宿主 App）。
- 硬性宿主条件（官方文档）：
  - 物理 Apple Silicon Mac，**macOS 15+**，**不能在 macOS 虚拟机里嵌套运行**；
  - 恢复模式执行 `csrutil enable --without debug` + `csrutil allow-research-guests enable`；
  - 对 `vphone-vm` 做 AMFI 允许清单（每次重新签名后 cdhash 变化，需重新放行）；
  - 每个 VM 默认 **64 GB** 虚拟磁盘；恢复系统需要联网取签名票据。
- `vphone-vm` 携带的 entitlement（仓库原文）：

  ```xml
  com.apple.security.virtualization
  com.apple.private.virtualization
  com.apple.private.virtualization.security-research
  com.apple.vm.networking
  com.apple.security.cs.debugger
  com.apple.private.bmk.allow
  ```

- 许可：代码 MIT；但固件（IPSW）、引导 ROM（OpenAVB/OpenSEP）、PCC research VM 能力另有各自条款，商用分发需单独评估。

## 三、本项目的实际情况（已核实）

- `APP.xcodeproj`：`SDKROOT = iphoneos`，`SUPPORTED_PLATFORMS = iphoneos iphonesimulator`，`TARGETED_DEVICE_FAMILY = 1,2`，部署目标 iOS 16/17 —— **纯 iOS App，没有任何 macOS target**。
- 工程性质：类 Filza 工具箱（下载 IPA、Zsign 签名、FairPlay 解密实验、Mach-O/launch.order 处理等），253 个 Swift 文件。
- 本机实测（Xcode 27.2 SDK）：

  ```
  iOS SDK  : .../iPhoneOS27.2.sdk   → 无 Virtualization.framework，无 Hypervisor.framework
  macOS SDK: .../MacOSX27.2.sdk     → Virtualization.framework，Hypervisor.framework 齐全
  ```

  这是最直接的证据：**vphone 依赖的框架在 iOS SDK 里根本不存在**。

---

## 四、为什么 iOS 端"直接实现"不可行（逐条阻塞）

1. **框架缺失**：`Virtualization.framework` 仅随 macOS SDK 提供；iOS 上第三方 App 没有公开的 EL2 虚拟化 API，也没有 `VZVirtualMachine` 这一类宿主对象。没有 API，任何"实现"都无从谈起。
2. **私有 entitlement 不可获得**：`com.apple.private.virtualization*` 属于 Apple 平台私有权限。iOS 侧 AMFI 会按 provisioning profile 校验 entitlement，签名/侧载都无法凭空获得；绕开它等于攻破代码签名（越狱级改造），不属于 App 功能范畴。
3. **宿主前置条件在 iOS 上不存在**：`csrutil`、恢复模式、AMFI allowlist、research guest 开关都是 macOS 机制。iOS 没有对应的"研究访客"通道。
4. **进程/资源模型不匹配**：VM 需要长期驻留的宿主进程（`vphone-vm`）、64 GB 磁盘镜像、恢复期间的持续 IO 与网络票据交互；iOS App 受沙盒、后台挂起、jetsam 内存上限约束，做不到"常驻 hypervisor + 磁盘服务"。
5. **依赖链在宿主侧而非访客侧**：`VPhoneGuestComponents`、`vphoned` 都是装进**虚拟机内部**的 iOS 二进制；它们不能反过来让 iPhone 变成一个能跑 VM 的宿主。
6. **分发性与合规**：涉及 Apple 私有 entitlement、IPSW/固件恢复、PCC research VM。不仅 App Store 无法通过审核，直接分发也要求用户修改 macOS 安全设置；在 iOS 上更没有任何合法分发路径。

结论：A 方案的"可行性"不取决于投入多少人月，而是缺少平台能力，**属于不可实现类**。

---

## 五、可行路线（推荐顺序）

### 路线 1（首选）：iPhone 远程控制的"虚拟 iPhone"

架构：

```
iPhone (APP 新增"虚拟机"页)
   │  WebSocket  /v1/host/screen   ← HEVC/H.264 帧（VideoToolbox 硬解）
   │  HTTP RPC    input.tap / input.swipe / screen.screenshot
   ▼
Mac: vphone-cli vm launch <name> --api-listen 0.0.0.0:8765
   └─ vphone-vm（真实 iOS 虚拟机）
```

已核实的接口能力（`Research/vphoned_http_api.md`）：

- `GET /v1/host/screen`：WebSocket，客户端每发一条文本消息请求一帧，二进制回包为 `4B 头长度 + JSON 头 + 访问单元`；支持 `hevc`/`h264`、`fps` 1–240、`bitrate` 可调、`key` 请求关键帧、`unchanged`/`dropped` 状态；同一连接独立编码器。**这意味着手机端可以做到接近实时的低延迟投屏。**
- `input.tap`、`input.double_tap`、`input.long_press`、`input.swipe`、`input.drag`、`input.touch_sequence`：完整的触摸注入。
- `screen.screenshot` / `device.snapshot` / `/v1/events`：截图、设备状态、事件订阅。
- 鉴权：`Authorization: Bearer <token>`，WebSocket 可用 `Sec-WebSocket-Protocol: vphone-token.<token>`；token 每次启动随机（可用 `VPHONE_API_TOKEN` 固定）。
- 已有 Swift 客户端库可参考：`VPhoneExternalAccessKit` / `VPhoneAPIClient`。

实现要点（iOS 侧）：

- URLSessionWebSocketTask 建连 + 子协议带 token；
- `AVSampleBufferDisplayLayer` 或 VideoToolbox 解码 NAL（4 字节长度前缀、SPS/PPS 来自关键帧的 `record`）；
- 坐标映射：用回包里的 `sourceWidth/sourceHeight/scale` 与 `point_width/point_height` 做归一化；
- 本地网络权限已具备（`NSLocalNetworkUsageDescription` 已配置，ATS 已放开 HTTP）；
- token 存 Keychain；连接配置支持局域网/SSH 隧道。

工作量：**MVP 约 5–10 人日**（含握手、解码、触摸映射、错误处理）；做到 60fps 稳定 + 手柄/键盘映射再加 1–2 周。

限制：必须有一台常开的 Apple Silicon Mac；延迟取决于局域网质量；API 权限很大（guest root 文件读写），**只能在内网/隧道内使用**，不要暴露公网。

### 路线 2：macOS 伴侣启动器

- 复用 MIT 的 `VPhone.bundle` 与 `vphone-cli`（含 archive/恢复/机器管理），做一个带 UI 的 macOS 启动器（Launchpad 已开源，可直接用，或做定制外壳）。
- 工作量：**约 10–20 人日**做定制外壳；若只是集成现有 Launchpad，则主要是打包与更新策略。
- 关键约束：用户仍需在恢复模式开启 research guests 并放行 AMFI；**不能上 Mac App Store**，只能公证直发（与官方做法一致）。

### 路线 3：不做虚拟机，改用官方能力

- 如果目标是"验证/调试自己签的 IPA"，直接在 Mac 上跑 vphone，用手机端做远程操作（路线 1）即可，不需要把 hypervisor 搬进 App。
- 若只是想在本机跑 iOS 环境，Xcode Simulator 已足够（不需要 vphone 的完整系统）。

---

## 六、风险与合规提示

| 风险 | 说明 |
| --- | --- |
| App Store 审核 | iOS 端若仅作为远程桌面客户端，理论上可上架（类似 Screens/Jump Desktop）；但不得内置/分发受版权保护的固件或引导 ROM。 |
| 私有 entitlement | `vphone-vm` 依赖 Apple 私有权限，属于"研究用途"；商业分发需评估 Apple 条款与授权风险。 |
| 固件/ROM 版权 | IPSW 为 Apple 版权物；OpenAVB/OpenSEP 需遵循各自许可。产品化时应让用户自行提供固件，而不是打包分发。 |
| 安全 | API 等价于 guest root shell；token 明文传输，必须限制在内网，优先 `127.0.0.1` + 隧道。 |
| 主机条件 | 用户需修改 macOS 安全设置（SIP debug / AMFI），会显著提高支持成本，需要在引导流程里做检测与文档。 |
| 维护 | vphone 迭代快（bundle 版本有最低组件校验），需要跟随上游更新。 |

---

## 七、建议

1. **不要在 `APP` 的 iOS target 里尝试集成 vphone**——平台不具备该能力，投入无产出。
2. 若产品目标成立，按 **路线 1** 落地：在 APP 新增"虚拟机"入口，连接 Mac 上的 `vphone-cli --api-listen`，实现 HEVC 投屏 + 触摸注入。这是唯一"在 APP 内、且真的能操作虚拟 iPhone"的方案，成本可控、可验证。
3. Mac 侧直接使用官方 notarized Launchpad + `VPhone.bundle`，不自研虚拟机本体；需要定制时只在启动器/集成层做工作（MIT 允许）。
4. 分发策略：iOS 客户端正常签名分发；Mac 侧官网直发 + 公证；固件由用户自备。

---

## 参考

- <https://github.com/Lakr233/vphone-cli>
- <https://lakr233.github.io/vphone-cli/get-started/overview>（Requirements）
- <https://lakr233.github.io/vphone-cli/get-started/host-setup>（SIP / AMFI / 私有 entitlement）
- <https://lakr233.github.io/vphone-cli/machines/automation-api>（HTTP/WebSocket API）
- `Research/vphoned_http_api.md`（`/v1/host/screen` 帧协议、`input.*`）
