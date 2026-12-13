# sinf_inspect.py — SC_Info 授权检查 / 对比 / 重写

iOS 从 App Store 下载的 IPA，加密授权放在 `Payload/<App>.app/SC_Info/*.sinf`。
这个工具用来把授权拆开看、两份授权做 diff、以及改写新格式的前缀 UUID。

只依赖 Python 3.9+ 标准库，不改动 IPA 的其它内容。

```
python3 sinf_inspect.py inspect   <sinf|ipa> [--all] [--json]
python3 sinf_inspect.py scan      <ipa>
python3 sinf_inspect.py diff      <a.sinf|a.ipa> <b.sinf|b.ipa>
python3 sinf_inspect.py rewrite   <in.sinf> --uuid <uuid> [-o out.sinf]
python3 sinf_inspect.py patch-ipa <in.ipa>  --uuid <uuid> [-o out.ipa]
```

## 两种授权格式

### 1. legacy-atom（老格式，iOS 18 及更早构建常见）

```
[BE32 总长] "sinf"
  frma = "game"
  schm = 00000000 "itun" 00000000
  schi
    user  4B     账号/许可选择子
    crdt  4B
    asdt  4B
    key   4B
    iviv  16B
    righ  4B tag + 4B value 平铺（veID/plat/aver/tran/sing/song/tool/medi/mode…）
    name  256B
    priv  440/448B   加密后的应用工作密钥
  sign  128B         RSA 签名（Apple FairPlay CA 签发）
```

每个二进制（主 App、appex、framework）各有一份自己的 sinf。

### 2. new-cms（新格式，iOS 26+）

```
[BE32 总长] "UUID" <16B UUID> <PKCS#7 SignedData>
```

PKCS#7 的签名内容是：

```
SET
  SEQ { INT 12, INT 1, OCT(32) }        # 32B 包裹数据（疑似 wrapped key）
  SEQ { INT 1, INT 1, OCT(294..)        # 内层 DER
        SEQ { "game", 0xFFFFFFFFFFFFFFFF, "",
              SET { 23 项 SEQ{INT tag, OCT4 value}, OCT(16) },
        }
      }
```

要点：

- **UUID 在 PKCS#7 之外**，Apple 的签名不覆盖它。所以 `rewrite` / `patch-ipa`
  改 UUID 不会破坏 PKCS#7 验签，长度也不变。
- rights 字段和老格式能对上号，例如：

  | new-cms | legacy |
  |---|---|
  | `#5 = 01010100` | `aver = 01010100` |
  | `#6 = E7432342` | `crdt` 同类字段 |
  | `#7 = 10F9F246` | `tran` 同类字段 |
  | `#8 = "P611"` | `tool = "P611"` |
  | 尾部 `OCT(16)` | 对应 `iviv` 一类字段 |
  | `OCT(32)` | 疑似包裹后的工作密钥 |

- 包内通常**只有主 App 一份 sinf**，其余靠 `SC_Info/Manifest.plist` 的
  `SinfReplicationPaths` 复制（安装时由系统做）。

## 典型用法

### 看一份授权

```
$ python3 sinf_inspect.py inspect Google.sinf
文件      Google.sinf
大小      754 B
格式      new-cms（UUID + PKCS#7）
UUID      47851E19-7782-45A7-8F9E-1AFF4648FB65
CMS       pkcs7-signedData，730 B
  signer  Apple FairPlay Certification Authority
  digest  sha1
签名内容
  wrapped32 4F359FDA876A1E5380E442C65C975C9E33A5488F460EB69973C6571D88E648BD
  game      game
  rights    23 项
    #5   01010100
    ...
  trailer   AADACBCCF4957572EB6D58C7D325355A
```

`--json` 输出机器可读版本。

### 扫一个 IPA

```
$ python3 sinf_inspect.py scan com.google.GoogleMobile_450.3.ipa
IPA       com.google.GoogleMobile_450.3.ipa
sinf 数量 1
  cms         754 B  Payload/Google.app/SC_Info/Google.sinf   UUID=47851E19-…
```

### 对比两份授权（判断通用 vs 个性化）

```
$ python3 sinf_inspect.py diff generic.sinf personalized.sinf
...
字段对比
  ~ uuid             A=47851E19…
                      B=9A3B…（另一台设备/账号）
CMS 字节对比
  A sha256 19bbeb50…
  B sha256 19bbeb50…
  → CMS 完全一致

结论
  只有前缀 UUID 不同，CMS 完全一致 → 可用 rewrite 直接替换 UUID
```

结论有两种：

- **只有 UUID 不同** → 个性化只是前缀选择器，可以改写 UUID 后重试；
- **CMS 内容也不同** → 个性化在签名内容里（32B 包裹数据 / rights），改前缀无效。

### 改写 UUID

```
# 单文件
python3 sinf_inspect.py rewrite Google.sinf --uuid 00000000-0000-0000-0000-000000000000

# 整个 IPA（只动 new-cms 的 sinf，其余条目原样流式复制）
python3 sinf_inspect.py patch-ipa in.ipa --uuid <uuid> -o out.ipa
```

`patch-ipa` 保留每个 zip 条目的压缩方式和时间戳，390MB 的包大约几十秒。

## 已知边界

- 不做解密、不生成/伪造 Apple 签名；`rewrite` 只改签名范围之外的前缀。
- new-cms 的 `OCT(32)` / rights 语义仍是推断（对照 legacy 字段得出），
  需要一份“同账号个性化样本”做 diff 才能定论。
- 老格式 `priv` 的 440/448 字节差异、`righ` 末尾 0 填充都做了兼容。
