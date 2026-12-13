#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
sinf_inspect.py — 检查 / 对比 / 重写 iOS 的 SC_Info/*.sinf 授权

支持两种格式：

  1. 老格式 legacy-atom
       00000420 "sinf"  (frma/schm/schi{user,crdt,asdt,key,iviv,righ,name,priv}/sign)
     常见于 iOS 18 及更早构建的 App Store 包。

  2. 新格式 new-cms（iOS 26+）
       [BE32 len] "UUID" <16B uuid> <PKCS#7 SignedData>
     包内只有主 App 一份 sinf，框架/扩展靠 Manifest.plist 的
     SinfReplicationPaths 复制；这份授权通常是"通用授权"。

用法：
    python3 sinf_inspect.py inspect  Google.sinf
    python3 sinf_inspect.py inspect  com.google.GoogleMobile_450.3.ipa --all
    python3 sinf_inspect.py diff     a.sinf b.sinf
    python3 sinf_inspect.py diff     old.ipa new.ipa
    python3 sinf_inspect.py rewrite  in.sinf --uuid <uuid> -o out.sinf
    python3 sinf_inspect.py patch-ipa in.ipa --uuid <uuid> -o out.ipa
    python3 sinf_inspect.py scan     some.ipa
    （以上命令都支持 --json）

依赖：仅标准库（Python 3.9+）。签名验签需要系统 openssl，可选。
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import struct
import subprocess
import sys
import tempfile
import zipfile

# ----------------------------------------------------------------------------
# DER（CMS 用到的够用版本）
# ----------------------------------------------------------------------------

OID_NAMES = {
    "1.2.840.113549.1.7.2": "pkcs7-signedData",
    "1.2.840.113549.1.7.1": "pkcs7-data",
    "1.3.14.3.2.26": "sha1",
    "2.16.840.1.101.3.4.2.1": "sha256",
    "2.16.840.1.101.3.4.2.2": "sha384",
    "2.16.840.1.101.3.4.2.3": "sha512",
    "1.2.840.113549.1.1.1": "rsaEncryption",
    "2.5.4.6": "countryName",
    "2.5.4.10": "organizationName",
    "2.5.4.11": "organizationalUnitName",
    "2.5.4.3": "commonName",
}


class TLV:
    __slots__ = ("tag", "cls", "constructed", "value", "children",
                 "start", "header", "end")

    def __init__(self, tag, cls, constructed, value, start, header, end):
        self.tag = tag
        self.cls = cls
        self.constructed = constructed
        self.value = value
        self.start = start
        self.header = header
        self.end = end
        self.children: list["TLV"] = []

    def __repr__(self):
        return "TLV(tag=0x%02x, len=%d)" % (self.tag, len(self.value))


def _der_len(buf: bytes, off: int, end: int):
    if off >= end:
        raise ValueError("truncated length at %d" % off)
    first = buf[off]
    off += 1
    if first < 0x80:
        return first, off
    n = first & 0x7F
    if n == 0 or n > 8:
        raise ValueError("bad DER length at %d" % off)
    if off + n > end:
        raise ValueError("truncated DER length")
    value = int.from_bytes(buf[off:off + n], "big")
    return value, off + n


def parse_der(buf: bytes, off: int = 0, end: int | None = None) -> list[TLV]:
    if end is None:
        end = len(buf)
    out: list[TLV] = []
    while off < end:
        start = off
        b = buf[off]
        off += 1
        cls = b >> 6
        constructed = bool(b & 0x20)
        tag = b  # 保留完整 identifier octet：0x30=SEQUENCE, 0x31=SET …
        if (b & 0x1F) == 0x1F:  # 多字节 tag（本工具用不到，跳过但不破坏解析）
            while True:
                if off >= end:
                    raise ValueError("truncated high tag")
                c = buf[off]
                off += 1
                if not c & 0x80:
                    break
        length, off = _der_len(buf, off, end)
        if off + length > end:
            raise ValueError("DER value overruns buffer")
        node = TLV(tag, cls, constructed, buf[off:off + length],
                   start, off - start, off + length)
        if constructed:
            node.children = parse_der(buf, off, off + length)
        out.append(node)
        off += length
    return out


def oid_text(node: TLV) -> str:
    raw = node.value
    if not raw:
        return ""
    parts = [raw[0] // 40, raw[0] % 40]
    val = 0
    for byte in raw[1:]:
        val = (val << 7) | (byte & 0x7F)
        if not byte & 0x80:
            parts.append(val)
            val = 0
    return ".".join(str(p) for p in parts)


def oid_name(node: TLV) -> str:
    d = oid_text(node)
    return OID_NAMES.get(d, d)


# ----------------------------------------------------------------------------
# 通用
# ----------------------------------------------------------------------------

def be32(buf: bytes, off: int = 0) -> int:
    return int.from_bytes(buf[off:off + 4], "big")


def hexs(buf: bytes, limit: int = 32) -> str:
    if len(buf) <= limit:
        return buf.hex().upper()
    return buf[:limit].hex().upper() + "…（%d B）" % len(buf)


def printable(buf: bytes) -> str | None:
    if not buf or len(buf) > 64:
        return None
    if all(32 <= c < 127 for c in buf):
        return buf.decode("ascii")
    return None


def text_or_hex(buf: bytes) -> str:
    s = printable(buf)
    if s is not None:
        return '"%s"' % s
    if buf and all(32 <= c < 127 or c == 0 for c in buf):
        trimmed = buf.rstrip(b"\x00")
        if trimmed and all(32 <= c < 127 for c in trimmed):
            return '"%s"' % trimmed.decode("ascii")
    return hexs(buf)


def parse_uuid(text: str) -> bytes:
    t = text.strip()
    if t.lower().startswith("0x"):
        t = t[2:]
    t = t.replace("-", "").replace(" ", "").replace(":", "")
    if len(t) != 32:
        raise SystemExit("UUID 需要 32 个 hex 字符（可带连字符）：%r" % text)
    try:
        return bytes.fromhex(t)
    except ValueError:
        raise SystemExit("UUID 不是合法 hex：%r" % text)


def uuid_str(raw: bytes) -> str:
    h = raw.hex().upper()
    return "%s-%s-%s-%s-%s" % (h[:8], h[8:12], h[12:16], h[16:20], h[20:32])


# ----------------------------------------------------------------------------
# 老格式 sinf（atom 树）
# ----------------------------------------------------------------------------

def _boxes(buf: bytes, start: int, end: int):
    off = start
    while off + 8 <= end:
        size = be32(buf, off)
        tag = buf[off + 4:off + 8]
        if size < 8 or off + size > end:
            raise ValueError("atom %r at %d bad size %d" % (tag, off, size))
        yield tag, buf[off + 8:off + size]
        off += size
    if off != end:
        raise ValueError("atom 尾部多出 %d 字节" % (end - off))


def parse_legacy(data: bytes) -> dict:
    prefix = be32(data, 0)
    body_start = 8
    atoms = {}
    order = []
    for tag, payload in _boxes(data, body_start, len(data)):
        key = tag.decode("latin-1")
        atoms[key] = payload
        order.append(key)
    schi = {}
    schi_order = []
    if "schi" in atoms:
        for tag, payload in _boxes(atoms["schi"], 0, len(atoms["schi"])):
            k = tag.decode("latin-1")
            schi[k] = payload
            schi_order.append(k)
    righ = {}
    righ_order = []
    if "righ" in schi:
        payload = schi["righ"]
        off = 0
        ok = True
        while off < len(payload):
            rest = len(payload) - off
            if rest <= 4:
                pad = payload[off:]
                if any(pad):
                    ok = False
                break
            tag_bytes = payload[off:off + 4]
            if not any(tag_bytes):  # 尾部 0 填充
                break
            k = tag_bytes.decode("latin-1")
            if not k.isprintable():
                ok = False
                break
            v = payload[off + 4:off + 8] if rest >= 8 else b""
            righ[k] = v
            righ_order.append(k)
            off += 8
        if not ok:
            righ = {"raw": payload}
            righ_order = ["raw"]
    return {
        "format": "legacy",
        "prefix": prefix,
        "size": len(data),
        "atoms": atoms,
        "atom_order": order,
        "schi": schi,
        "schi_order": schi_order,
        "righ": righ,
        "righ_order": righ_order,
        "sha256": hashlib.sha256(data).hexdigest(),
    }


def legacy_summary(info: dict) -> dict:
    out = {
        "format": "legacy-atom",
        "size": info["size"],
        "prefix": info["prefix"],
        "atoms": {},
        "schi": {},
        "righ": {},
        "sha256": info["sha256"],
    }
    for k, v in info["atoms"].items():
        if k == "schi":
            out["atoms"][k] = "%d B（见下）" % len(v)
        elif k == "sign":
            out["atoms"][k] = "%d B signature" % len(v)
        else:
            out["atoms"][k] = text_or_hex(v)
    for k, v in info["schi"].items():
        if k in ("righ", "priv", "name"):
            out["schi"][k] = "%d B（%s）" % (len(v), hexs(v, 8))
        else:
            out["schi"][k] = hexs(v)
    for k, v in info["righ"].items():
        out["righ"][k] = text_or_hex(v)
    return out


def semantic_legacy(info: dict) -> dict:
    sem = {}
    for k, v in info["atoms"].items():
        if k in ("schi", "sign"):
            continue
        sem["sinf." + k] = v
    for k, v in info["schi"].items():
        if k in ("righ", "priv", "name"):
            continue
        sem["schi." + k] = v
    for k, v in info["righ"].items():
        sem["righ." + k] = v
    sem["schi.priv"] = info["schi"].get("priv", b"")
    sem["sign"] = info["atoms"].get("sign", b"")
    return sem


# ----------------------------------------------------------------------------
# 新格式 sinf（UUID + PKCS#7）
# ----------------------------------------------------------------------------

def parse_cms(data: bytes) -> dict:
    prefix = be32(data, 0)
    if data[4:8] != b"UUID":
        raise ValueError("新格式应以 \"UUID\" 开头")
    uuid_raw = data[8:24]
    cms = data[24:]

    top = parse_der(cms)
    if len(top) != 1 or top[0].tag != 0x30:
        raise ValueError("CMS 顶层不是 SEQUENCE")
    seq = top[0]
    if len(seq.children) < 2:
        raise ValueError("CMS SignedData 结构不完整")
    oid = seq.children[0]
    wrapper = seq.children[1]
    signed = parse_der(wrapper.value)
    if len(signed) != 1:
        raise ValueError("CMS [0] 内容异常")
    sd = signed[0]

    info = {
        "format": "cms",
        "prefix": prefix,
        "size": len(data),
        "uuid_tag": "UUID",
        "uuid": uuid_raw,
        "cms_oid": oid_name(oid),
        "cms_size": len(cms),
        "version": None,
        "content": None,          # 内层 SET
        "wrapped32": None,
        "game": None,
        "serial": None,
        "name": None,
        "rights": [],
        "trailer": None,
        "digest": None,
        "signature": None,
        "signer": None,
        "sha256": hashlib.sha256(data).hexdigest(),
        "cms_sha256": hashlib.sha256(cms).hexdigest(),
    }

    kids = sd.children
    if len(kids) >= 1 and kids[0].tag == 0x02:
        info["version"] = int.from_bytes(kids[0].value, "big")

    content_octets = None
    for node in kids:
        if node.tag == 0x30 and node.children:
            inner = node.children[0]
            if inner.tag == 0x06 and oid_name(inner) == "pkcs7-data":
                # 下一个孩子是 [0] 显式内容
                idx = node.children.index(inner)
                if idx + 1 < len(node.children):
                    holder = node.children[idx + 1]
                    der = parse_der(holder.value)
                    if der and der[0].tag == 0x04:
                        content_octets = der[0].value
        if node.tag == 0x31 and node.children:  # signerInfos
            for si in node.children:
                for child in si.children:
                    if child.tag == 0x04 and len(child.value) > 16 and info["signature"] is None:
                        info["signature"] = child.value
                    if child.tag == 0x30 and child.children and child.children[0].tag == 0x06:
                        digest = oid_name(child.children[0])
                        if digest in ("sha1", "sha256", "sha384", "sha512"):
                            info["digest"] = digest
                    # 证书在 certs SET（0x31）里：找 issuer/serial 的 CN
                    if child.tag == 0x30 and child.children and child.children[0].tag == 0x30:
                        info["signer"] = find_common_name(child)

    if content_octets is None:
        return info

    tree = parse_der(content_octets)
    if not tree or tree[0].tag != 0x31:
        raise ValueError("CMS 内容不是 SET")
    info["content"] = tree[0]

    for seq in tree[0].children:
        if seq.tag != 0x30 or not seq.children:
            continue
        first = seq.children[0]
        if first.tag == 0x02 and len(seq.children) == 3 and int.from_bytes(first.value, "big") == 12:
            if seq.children[2].tag == 0x04:
                info["wrapped32"] = seq.children[2].value
            continue
        if first.tag == 0x02 and len(seq.children) == 3 and seq.children[2].tag == 0x04:
            inner = parse_der(seq.children[2].value)
            if inner and inner[0].tag == 0x30:
                body = inner[0]
                for node in body.children:
                    if node.tag == 0x02:
                        if info["game"] is None:
                            info["game"] = node.value
                        else:
                            info["serial"] = node.value
                    elif node.tag == 0x0C:
                        info["name"] = node.value
                    elif node.tag == 0x31:
                        for item in node.children:
                            if item.tag == 0x30 and len(item.children) >= 2 \
                                    and item.children[0].tag == 0x02 \
                                    and item.children[1].tag == 0x04:
                                tag = int.from_bytes(item.children[0].value, "big")
                                info["rights"].append((tag, item.children[1].value))
                    elif node.tag == 0x04 and info["trailer"] is None:
                        info["trailer"] = node.value
    return info


def find_common_name(node: TLV) -> str | None:
    """在 X.509 Name / RDN 里找 CN 的值。"""
    if node.tag == 0x31:  # SET of AttributeTypeAndValue
        for attr in node.children:
            if attr.tag != 0x30 or len(attr.children) < 2:
                continue
            oid, value = attr.children[0], attr.children[1]
            if oid.tag == 0x06 and oid_name(oid) == "commonName":
                if value.tag == 0x0C:
                    return value.value.decode("utf-8", "replace")
                if value.tag == 0x13:
                    return value.value.decode("latin-1")
    for child in node.children:
        found = find_common_name(child)
        if found:
            return found
    return None


def cms_summary(info: dict) -> dict:
    rights = {"#%d" % t: v.hex().upper() for t, v in info["rights"]}
    out = {
        "format": "new-cms",
        "size": info["size"],
        "prefix": info["prefix"],
        "uuid": uuid_str(info["uuid"]),
        "cms": "%s，%d B" % (info["cms_oid"], info["cms_size"]),
        "cms_version": info["version"],
        "wrapped32": info["wrapped32"].hex().upper() if info["wrapped32"] else None,
        "game": printable(info["game"] or b"") if info["game"] else None,
        "serial": ("0x%016X" % int.from_bytes(info["serial"], "big")) if info["serial"] else None,
        "name": info["name"].decode("utf-8", "replace") if info["name"] is not None else None,
        "rights": rights,
        "trailer": info["trailer"].hex().upper() if info["trailer"] else None,
        "digest": info["digest"],
        "signer": info["signer"],
        "signature": ("%d B" % len(info["signature"])) if info["signature"] else None,
        "sha256": info["sha256"],
        "cms_sha256": info["cms_sha256"],
    }
    return out


def semantic_cms(info: dict) -> dict:
    sem = {
        "uuid": info["uuid"],
        "cms.oid": info["cms_oid"].encode(),
        "cms.version": str(info["version"]).encode(),
        "wrapped32": info["wrapped32"] or b"",
        "game": info["game"] or b"",
        "serial": info["serial"] or b"",
        "name": info["name"] or b"",
        "trailer": info["trailer"] or b"",
        "signature": info["signature"] or b"",
    }
    for tag, value in info["rights"]:
        sem["rights.#%d" % tag] = value
    return sem


# ----------------------------------------------------------------------------
# 载入 / 分发
# ----------------------------------------------------------------------------

def load_bytes(path: str):
    """返回 (data, label)。.ipa 时取主 App 的 SC_Info/<exe>.sinf。"""
    if path.lower().endswith(".ipa"):
        return load_from_ipa(path)
    with open(path, "rb") as fh:
        return fh.read(), os.path.basename(path)


def load_from_ipa(path: str, entry: str | None = None):
    with zipfile.ZipFile(path) as zf:
        names = zf.namelist()
        if entry:
            if entry not in names:
                raise SystemExit("IPA 里没有 %s" % entry)
            return zf.read(entry), "%s:%s" % (os.path.basename(path), entry)
        candidates = [n for n in names
                      if n.startswith("Payload/") and "/SC_Info/" in n and n.endswith(".sinf")]
        if not candidates:
            raise SystemExit("IPA 里没有 SC_Info/*.sinf：%s" % path)
        # 优先主 App（Payload/<X>.app/SC_Info/<X>.sinf）
        main = None
        for n in candidates:
            parts = n.split("/")
            if len(parts) == 4:
                app = parts[1]
                if app.endswith(".app") and parts[3] == app[:-4] + ".sinf":
                    main = n
                    break
        chosen = main or candidates[0]
        return zf.read(chosen), "%s:%s" % (os.path.basename(path), chosen)


def detect(data: bytes):
    if len(data) >= 24 and data[4:8] == b"UUID":
        return "cms", parse_cms(data)
    if len(data) >= 8 and data[4:8] == b"sinf":
        return "legacy", parse_legacy(data)
    if len(data) >= 4 and data[0:4] == b"sinf":
        # 少见：没有外层长度，直接以 sinf box 开头
        return "legacy", parse_legacy(b"\x00\x00\x00\x00" + data)
    return "unknown", None


# ----------------------------------------------------------------------------
# 命令
# ----------------------------------------------------------------------------

def print_inspect(data: bytes, label: str):
    kind, info = detect(data)
    print("文件      %s" % label)
    print("大小      %d B" % len(data))
    if kind == "unknown":
        print("格式      未知")
        print("首 32 B   %s" % data[:32].hex().upper())
        return 1
    if kind == "legacy":
        s = legacy_summary(info)
        print("格式      legacy-atom（老格式 sinf，MP4 atom 树）")
        print("前缀长度  %d（文件 %s）" % (s["prefix"], "一致" if s["prefix"] == s["size"] else "不一致"))
        print("顶层      " + ", ".join(info["atom_order"]))
        print("  " + ", ".join("%s=%s" % (k, v) for k, v in s["atoms"].items() if k not in ("schi", "sign")))
        print("  schi:")
        for k in info["schi_order"]:
            print("    %-4s %s" % (k, s["schi"][k]))
        if info["righ"]:
            print("  righ:")
            for k in info["righ_order"]:
                print("    %-4s %s" % (k, s["righ"][k]))
        print("  sign      %s" % s["atoms"].get("sign", "-"))
        print("sha256    %s" % s["sha256"])
        return 0
    s = cms_summary(info)
    print("格式      new-cms（UUID + PKCS#7）")
    print("前缀长度  %d（文件 %s）" % (s["prefix"], "一致" if s["prefix"] == s["size"] else "不一致"))
    print("UUID      %s" % s["uuid"])
    print("CMS       %s" % s["cms"])
    print("  version %s" % s["cms_version"])
    print("  signer  %s" % (s["signer"] or "（无内嵌证书，系统按序列号查根）"))
    print("  digest  %s" % (s["digest"] or "-"))
    print("  sig     %s" % (s["signature"] or "-"))
    print("签名内容")
    print("  wrapped32 %s" % (s["wrapped32"] or "-"))
    print("  game      %s" % (s["game"] or "-"))
    print("  serial    %s" % s["serial"])
    print("  name      %r" % (s["name"] or ""))
    print("  rights    %d 项" % len(info["rights"]))
    for tag, value in info["rights"]:
        print("    #%-3d %s" % (tag, value.hex().upper()))
    print("  trailer   %s" % (s["trailer"] or "-"))
    print("sha256    %s" % s["sha256"])
    print("cms sha256 %s" % s["cms_sha256"])
    return 0


def semantic_of(kind: str, info: dict) -> dict:
    return semantic_legacy(info) if kind == "legacy" else semantic_cms(info)


def cmd_inspect(args):
    results = []
    if args.all and args.path.lower().endswith(".ipa"):
        with zipfile.ZipFile(args.path) as zf:
            for name in zf.namelist():
                if name.startswith("Payload/") and "/SC_Info/" in name and name.endswith(".sinf"):
                    data = zf.read(name)
                    results.append((name, data))
    else:
        data, label = load_bytes(args.path)
        results.append((label, data))

    rc = 0
    payload = []
    for index, (label, data) in enumerate(results):
        kind, info = detect(data)
        if args.json:
            payload.append({"label": label, "kind": kind,
                            "summary": cms_summary(info) if kind == "cms"
                            else legacy_summary(info) if kind == "legacy" else None})
        else:
            if index:
                print()
            rc |= print_inspect(data, label)
    if args.json:
        print(json.dumps(payload, ensure_ascii=False, indent=2))
    return rc


def cmd_scan(args):
    ipa = args.path
    with zipfile.ZipFile(ipa) as zf:
        rows = []
        for name in zf.namelist():
            if name.startswith("Payload/") and "/SC_Info/" in name and name.endswith(".sinf"):
                data = zf.read(name)
                kind, info = detect(data)
                if kind == "cms":
                    detail = "UUID=%s" % uuid_str(info["uuid"])
                elif kind == "legacy":
                    user = info["schi"].get("user", b"").hex().upper()
                    detail = "user=%s crdt=%s priv=%dB" % (
                        user or "-",
                        info["schi"].get("crdt", b"").hex().upper() or "-",
                        len(info["schi"].get("priv", b"")),
                    )
                else:
                    detail = "未知"
                rows.append((name, len(data), kind, detail))
    print("IPA       %s" % ipa)
    print("sinf 数量 %d" % len(rows))
    for name, size, kind, detail in rows:
        print("  %-8s %6d B  %-60s %s" % (kind, size, name, detail))
    if not rows:
        print("（这个包没有任何 SC_Info/*.sinf，原始 CDN 包通常如此）")
    return 0


def cmd_diff(args):
    try:
        data_a, label_a = load_bytes(args.a)
    except SystemExit as exc:
        print("A 无法读取：%s" % exc)
        return 2
    try:
        data_b, label_b = load_bytes(args.b)
    except SystemExit as exc:
        print("B 无法读取：%s" % exc)
        return 2
    kind_a, info_a = detect(data_a)
    kind_b, info_b = detect(data_b)

    print("A  %s  [%s]  %d B" % (label_a, kind_a, len(data_a)))
    print("B  %s  [%s]  %d B" % (label_b, kind_b, len(data_b)))

    if kind_a != kind_b or kind_a == "unknown":
        print("\n格式不同，无法逐字段对比：%s vs %s" % (kind_a, kind_b))
        if kind_a == "cms":
            print("A UUID %s" % uuid_str(info_a["uuid"]))
        if kind_b == "cms":
            print("B UUID %s" % uuid_str(info_b["uuid"]))
        return 2

    sem_a = semantic_of(kind_a, info_a)
    sem_b = semantic_of(kind_b, info_b)
    keys = sorted(set(sem_a) | set(sem_b))
    diffs = 0
    print("\n字段对比")
    for key in keys:
        va = sem_a.get(key)
        vb = sem_b.get(key)
        if va == vb:
            continue
        diffs += 1
        if va is None:
            print("  + %-16s B=%s" % (key, va_text(vb)))
        elif vb is None:
            print("  - %-16s A=%s" % (key, va_text(va)))
        else:
            print("  ~ %-16s A=%s" % (key, va_text(va)))
            print("  %-19s B=%s" % ("", va_text(vb)))

    if kind_a == "cms":
        cms_a = data_a[24:]
        cms_b = data_b[24:]
        same_cms = cms_a == cms_b
        print("\nCMS 字节对比")
        print("  A sha256 %s" % hashlib.sha256(cms_a).hexdigest())
        print("  B sha256 %s" % hashlib.sha256(cms_b).hexdigest())
        if same_cms:
            print("  → CMS 完全一致")
        else:
            first = next(i for i, (x, y) in enumerate(zip(cms_a, cms_b)) if x != y) \
                if len(cms_a) == len(cms_b) else None
            if first is not None:
                print("  首个差异 @ CMS+0x%X：A=%02X B=%02X" % (first, cms_a[first], cms_b[first]))
            print("  长度 A=%d B=%d" % (len(cms_a), len(cms_b)))
        uuid_same = data_a[8:24] == data_b[8:24]
        print("\n结论")
        if uuid_same and same_cms:
            print("  两份授权完全相同")
        elif not uuid_same and same_cms:
            print("  只有前缀 UUID 不同，CMS 完全一致 → 可用 rewrite 直接替换 UUID")
        else:
            print("  CMS 内容也不同 → 个性化发生在签名内容里，改前缀无效")
    else:
        same = data_a == data_b
        print("\n整文件对比：%s" % ("一致" if same else "不同"))
        if not same and len(data_a) == len(data_b):
            first = next(i for i, (x, y) in enumerate(zip(data_a, data_b)) if x != y)
            print("  首个差异 @ 0x%X：A=%02X B=%02X" % (first, data_a[first], data_b[first]))

    if diffs == 0 and kind_a == "legacy":
        print("  （字段全部一致）")
    return 0 if diffs else 0


def va_text(v: bytes | None) -> str:
    if v is None:
        return "-"
    if not v:
        return '""'
    s = printable(v)
    if s is not None:
        return '"%s"' % s
    if len(v) > 48:
        digest = hashlib.sha256(v).hexdigest()[:16]
        return "%s…（%d B，sha256 %s…）" % (v[:16].hex().upper(), len(v), digest)
    return v.hex().upper()


def cmd_rewrite(args):
    data, label = load_bytes(args.input)
    kind, info = detect(data)
    if kind != "cms":
        raise SystemExit("只有 new-cms 格式带 UUID 前缀；%s 是 %s" % (label, kind))
    new_uuid = parse_uuid(args.uuid)
    patched = data[:8] + new_uuid + data[24:]
    if len(patched) != len(data):
        raise SystemExit("内部错误：长度改变")
    out = args.output or (os.path.splitext(args.input)[0] + "-uuid.sinf")
    with open(out, "wb") as fh:
        fh.write(patched)
    print("源        %s（UUID %s）" % (label, uuid_str(info["uuid"])))
    print("新 UUID   %s" % uuid_str(new_uuid))
    print("输出      %s（%d B，CMS 未改动）" % (out, len(patched)))
    print("提示      签名为 PKCS#7 内容签名，不覆盖前缀 UUID；改 UUID 不影响验签")
    return 0


def cmd_patch_ipa(args):
    src = args.input
    dst = args.output
    if not dst:
        root, ext = os.path.splitext(src)
        dst = root + "-uuid" + (ext or ".ipa")
    if os.path.abspath(src) == os.path.abspath(dst):
        raise SystemExit("输出不能覆盖输入")

    new_uuid = parse_uuid(args.uuid)
    patched_entries = []
    with zipfile.ZipFile(src) as zin, zipfile.ZipFile(dst, "w") as zout:
        for item in zin.infolist():
            data = None
            if item.filename.startswith("Payload/") and "/SC_Info/" in item.filename \
                    and item.filename.endswith(".sinf"):
                raw = zin.read(item.filename)
                kind, info = detect(raw)
                if kind == "cms":
                    data = raw[:8] + new_uuid + raw[24:]
                    patched_entries.append(item.filename)
                else:
                    data = raw
            elif item.is_dir():
                data = b""
            else:
                with zin.open(item) as fh:
                    data = fh.read()

            info = zipfile.ZipInfo(item.filename, date_time=item.date_time)
            info.compress_type = item.compress_type
            info.external_attr = item.external_attr
            info.internal_attr = item.internal_attr
            info.create_system = item.create_system
            info.comment = item.comment
            zout.writestr(info, data)

    print("源        %s" % src)
    print("输出      %s" % dst)
    print("UUID      %s" % uuid_str(new_uuid))
    if patched_entries:
        print("已改写    %d 个 sinf" % len(patched_entries))
        for name in patched_entries:
            print("  " + name)
    else:
        print("没有可改写的 new-cms sinf")
    return 0


# ----------------------------------------------------------------------------
# CLI
# ----------------------------------------------------------------------------

def build_parser():
    p = argparse.ArgumentParser(
        prog="sinf_inspect.py",
        description="检查 / 对比 / 重写 iOS SC_Info/*.sinf（legacy atom 与 iOS 26 CMS 两种格式）",
    )
    sub = p.add_subparsers(dest="cmd", required=True)

    pi = sub.add_parser("inspect", help="查看一份 sinf 或 IPA 的授权")
    pi.add_argument("path")
    pi.add_argument("--all", action="store_true", help="IPA 内所有 sinf 都列出来")
    pi.add_argument("--json", action="store_true")
    pi.set_defaults(func=cmd_inspect)

    ps = sub.add_parser("scan", help="列出 IPA 内所有 sinf 及格式")
    ps.add_argument("path")
    ps.set_defaults(func=cmd_scan)

    pd = sub.add_parser("diff", help="对比两份授权（sinf 或 IPA）")
    pd.add_argument("a")
    pd.add_argument("b")
    pd.set_defaults(func=cmd_diff)

    pr = sub.add_parser("rewrite", help="重写 new-cms 前缀 UUID")
    pr.add_argument("input")
    pr.add_argument("--uuid", required=True)
    pr.add_argument("-o", "--output")
    pr.set_defaults(func=cmd_rewrite)

    pp = sub.add_parser("patch-ipa", help="改写 IPA 内所有 new-cms sinf 的 UUID")
    pp.add_argument("input")
    pp.add_argument("--uuid", required=True)
    pp.add_argument("-o", "--output")
    pp.set_defaults(func=cmd_patch_ipa)

    return p


def main(argv=None):
    args = build_parser().parse_args(argv)
    return args.func(args)


if __name__ == "__main__":
    sys.exit(main())
