# FairPlay 新格式授权（UUID + PKCS#7）实验记录

日期：2026-12-13
设备：iPhone 16 Pro Max（iPhone17,2），iOS 27.0.1（24A446），UDID `00008140-000C610434EA801C`
样本：`com.google.GoogleMobile` 450.3（Google，12 个加密 Mach-O，主二进制 241,625,888 B，cryptsize `0xC040000`）
签名：证书 `iPhone Distribution: Edward C Duran (R7KYNP3649)` + 描述文件 `R7KYNP3649.app.bamboo3965.leo5976`

---

## 1. 现象

用同一套 `mremap_encrypted` 脱壳流程：

- 老包（legacy SINF）正常；
- Google 450.3 的 12 个 Mach-O **全部** `R/cryptid1 → mremap=-1 errno=1 (EPERM)`；
- `R/cryptid2` 返回 0 且页全读回，但 `entropy 8.000→8.000`、`code-words 0→0`，是乱码（XNU 的 model 通道），不是成功。

## 2. 两种授权格式

### legacy-atom（老）

```
[BE32 len] "sinf"
  frma "game", schm "itun"
  schi
    user 4B   ← 账号/许可选择子
    crdt 4B, asdt 4B, key 4B
    iviv 16B
    righ（veID/plat/aver/tran/sing/song/tool/medi…）
    name 256B
    priv 440/448B  ← 包裹后的应用工作密钥
  sign 128B RSA
```

约 1032~1056 B。每个二进制一份；新格式包里只有主 App 一份，其余靠
`Manifest.plist → SinfReplicationPaths` 复制（安装时由系统做）。

### new-cms（新，iOS 26+ 默认下发的“通用授权”）

```
[BE32 len] "UUID" <16B UUID> <PKCS#7 SignedData>
```

- 754 B；
- PKCS#7 签名内容是 rights（`game` + 一串编号字段 + 16B trailer + 32B wrapped）；
- **16B UUID 在签名之外**，改它不影响验签；
- 实测：`wrapped32 = 4F359FDA…`，rights 23 项，Apple FairPlay CA 签名；
- 字段与 legacy 能对上：`#5=01010100`≈`aver`、`#6`≈`crdt`、`#7`≈`tran`、`#8="P611"`≈`tool`。

## 3. 探针实验（设备内直调 mremap_encrypted）

工具：App 内「FairPlay 探针」，对同一加密二进制替换 `SC_Info/<name>.sinf` 后直调
`fp_parse` + `fp_attempt`。

候选：原样、UUID=全 0、IDFV、MD5(UDID)、SHA256(UDID)[:16]、MD5(UDID+bundleID)、
描述文件 UUID、AppGroup 容器 UUID、应用容器 UUID、随机、移除 sinf、跨 App legacy 对照。

### 结果

| 目标 | R/cid1 | R/cid1+sig | RX/cid1 | R/cid2 |
|---|---|---|---|---|
| Intents appex（复制主授权） | EPERM | EPERM | EPERM | mremap=0，熵 7.995→7.995（乱码） |
| 主二进制 Google | EPERM | EPERM | EPERM | mremap=0，12304/12304 页，熵 8.000→8.000（乱码） |

- **所有 UUID 候选结果完全一致**（包括全 0、随机、删除 sinf）；
- 跨 App legacy 对照也 EPERM（老 SINF 与二进制签名绑定，属预期）；
- 结论：**16B UUID 前缀不参与内核校验**，通用 CMS 授权在 `text_crypter_create`
  阶段就被 fairplayd 拒绝。

## 4. 根因

App Store 的下载请求默认发送：

```swift
"guid": <随机 MAC>,
"serialNumber": "0"
```

没有任何设备身份 → 苹果下发 **通用授权（new-cms）**；fairplayd 只接受
**个性化授权（personalized SINF）**，因此 EPERM。

## 5. 解法：下载请求带设备身份

在下载 body/headers 中加入：

| 位置 | 字段 | 值 |
|---|---|---|
| body | `serialNumber` | 真实序列号（如 `FYKX9VWKWL`） |
| header | `X-Apple-I-SRL-NO` | 同上 |
| header | `X-Apple-Device-UDID` | 描述文件 `ProvisionedDevices`（`00008140-000C610434EA801C`） |
| header | `X-Apple-Device-Model` | `uname().machine`（`iPhone17,2`） |
| body | `guid`（可选） | 设备 Wi-Fi 地址（12 hex） |

重新下载 Google 450.3 后：

- `SC_Info/Google.sinf` 由 **754 B new-cms** 变为 **1032 B legacy-atom**；
- `user = 6BF80D9D`（与同一账号下 Loon 的授权 user 完全一致）；
- `priv = 440 B`、`sign = 128 B`；
- `Manifest.plist` 的 11 条 replication 路径全部复制成功。

## 6. 解密结果

产物 `com.google.GoogleMobile_450.3-decrypted.ipa`（236,098,450 B，7821 个文件）：

| 检查 | 结果 |
|---|---|
| Mach-O 总数 | 12 |
| `cryptid != 0` | **0** |
| 主二进制 | `cryptid 0`，code 区熵 **6.931**（原 8.0），首字节 `FF8300D1 FD7B01A9…` |
| 主二进制符号 | 29214 处 `GMS/Google/UIKit/NSObject/Swift`，可见 `googlemac_GoogleMobile_…SwiftUI…Coordinator` |
| Intents appex | 熵 **3.684**，`FF4301D1 F85F01A9…` |
| ChromeWebView | 熵 7.062（大代码段正常值） |
| zip | `unzip -t` 通过 |
| Info.plist | `com.google.GoogleMobile 450.3 (450.3.1031991735)` 完好 |

注意：清零 `cryptid` 后原始 Apple 代码签名失效，安装前需重签。

## 7. 对“大部分老包、少数新包”的策略

### 包级判定（下载后 / 脱壳前）

读 `Payload/<App>.app/SC_Info/*.sinf` 头 8 字节：

- `00 00 04 xx 'sinf'` → legacy，走现有流程，直接脱；
- `00 00 0x xx 'UUID'` → new-cms 通用授权，**不要直接脱**（必然全 EPERM）。

### 分流

```
下载完成
  ├─ legacy SINF ──────────────→ 正常脱壳
  └─ new-cms SINF
        ├─ 有设备序列号 ──→ 带设备身份重下一次 → 变成 legacy？→ 脱
        └─ 无序列号 ─────→ 提示填写序列号（设置›通用›关于本机）
                            或改下旧版本 / 外部已个性化 IPA
```

### 已实现的自动化（v2）

- **序列号自动获取**：`DeviceSerial` 依次尝试 `MobileGestalt MGCopyAnswer("SerialNumber")`、
  `sysctl hw.serialnumber`，成功后缓存；失败则用设置里手填的值。
- **下载完成自动判定**：`UnifiedDownloadManager` 在完成回调里扫 `SC_Info/*.sinf`；
  若是 `new-cms` 通用授权且能拿到序列号，删除产物、重置任务并**带设备身份自动重下一次**
  （每个请求只重试一次，不会循环）。
- **请求固定带设备身份**：`serialNumber` + `X-Apple-I-SRL-NO` + `X-Apple-Device-UDID`
  + `X-Apple-Device-Model`。
- **脱壳前快速失败**：检测到纯 `new-cms` 直接给出“需要个性化授权”的提示。

### 工程建议（历史）

1. **下载身份转正**：序列号首次填写后持久化；下载固定带 `serialNumber` +
   `X-Apple-I-SRL-NO` + `X-Apple-Device-UDID` + `X-Apple-Device-Model`。
2. **下载后校验**：`SC_Info/*.sinf` 为 new-cms 时提示“本次未个性化”，自动重下一次
   （最多一次），仍失败则给出明确指引。
3. **脱壳前快速失败**：检测到 new-cms 时直接报“通用授权，需要个性化”，
   不再跑 6×N 次尝试。
4. **老包零影响**：legacy 分支保持现状。
5. 序列号自动获取尝试（按优先级）：`MobileGestalt` → `sysctl hw.serialnumber` →
   手动输入；拿不到就明确要求手动填一次。

## 8. 复现与工具

- 授权检查/对比：`tools/sinf-inspect/sinf_inspect.py`
  ```
  python3 sinf_inspect.py scan  <ipa>
  python3 sinf_inspect.py inspect <sinf|ipa>
  python3 sinf_inspect.py diff  old.sinf new.sinf
  ```
- 设备内探针：App `设置 → 诊断 → FairPlay 探针`
- 下载身份：App `设置 → 诊断 → 下载身份（实验）`

## 附：关键日志片段

通用 CMS（失败）：

```
主授权：754 B，new-cms（UUID+PKCS#7）
主授权 UUID：47851E19-7782-45A7-8F9E-1AFF4648FB65
R/cid1：mremap=-1 errno=1 pages=0/0 entropy 8.000→0.000
R/cid2：mremap=0 pages=12304/12304 entropy 8.000→8.000 changed=1（乱码）
```

个性化 legacy（成功）：

```
主授权：1032 B，legacy-atom
user=6BF80D9D priv=440B
R/cid2：mremap=0 pages=2/2 entropy 7.995→3.684 changed=1（真明文）
```
