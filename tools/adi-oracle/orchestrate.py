#!/usr/bin/env python3
"""宿主侧 Apple ADI 供应编排：网络部分（Mac 直连 Apple）+ 容器调用由 bash 串接。
用法:
  orchestrate.py lookup            拉取 URLBag，打印 midStartProvisioning/midFinishProvisioning
  orchestrate.py start <url>       POST 空请求拿 spim → adi-state/spim.b64
  orchestrate.py finish <url>      用 adi-state/session.json 的 cpim 换 rinfo/ptm/tk → adi-state/finish.json
"""
import sys, json, plistlib, urllib.request, pathlib, datetime

STATE = pathlib.Path(__file__).parent / "adi-state"
UA = "akd/1.0 CFNetwork/1404.0.5 Darwin/22.3.0"
LOOKUP = "https://gsa.apple.com/grandslam/GsService2/lookup"
DEVICE = json.loads((pathlib.Path(__file__).parent / "oracle-libs" / "device.json").read_text())
import os as _os
CI_OVERRIDE = _os.environ.get("ADI_CLIENT_INFO")
if CI_OVERRIDE: DEVICE["clientInfo"] = CI_OVERRIDE

def base_headers():
    h = {
        "User-Agent": UA,
        "Content-Type": "application/x-www-form-urlencoded",
        "Connection": "keep-alive",
        "X-Mme-Device-Id": DEVICE["UUID"],
        "X-MMe-Client-Info": DEVICE["clientInfo"],
        "X-Apple-I-MD-LU": DEVICE["localUUID"],
        "X-Apple-Client-App-Name": "Setup",
        "X-Apple-I-Client-Time": datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
    }
    return h

def http_post(url, body):
    req = urllib.request.Request(url, data=body.encode(), method="POST")
    for k, v in base_headers().items():
        req.add_header(k, v)
    req.add_header("Content-Type", "text/x-xml-plist")
    try:
        with urllib.request.urlopen(req, timeout=60) as resp:
            return resp.read().decode()
    except urllib.error.HTTPError as e:
        return e.read().decode()

def empty_plist():
    return ("<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"
            "<!DOCTYPE plist PUBLIC \"-//Apple//DTD PLIST 1.0//EN\" \"http://www.apple.com/DTDs/PropertyList-1.0.dtd\">\n"
            "<plist version=\"1.0\">\n<dict>\n\t<key>Header</key>\n\t<dict/>\n"
            "\t<key>Request</key>\n\t<dict/>\n</dict>\n</plist>\n")

def finish_plist(cpim):
    return ("<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"
            "<!DOCTYPE plist PUBLIC \"-//Apple//DTD PLIST 1.0//EN\" \"http://www.apple.com/DTDs/PropertyList-1.0.dtd\">\n"
            "<plist version=\"1.0\">\n<dict>\n\t<key>Header</key>\n\t<dict/>\n"
            "\t<key>Request</key>\n\t<dict>\n\t\t<key>cpim</key>\n"
            f"\t\t<string>{cpim}</string>\n\t</dict>\n</dict>\n</plist>\n")

cmd = sys.argv[1] if len(sys.argv) > 1 else ""

if cmd == "lookup":
    try:
        with urllib.request.urlopen(urllib.request.Request(LOOKUP, headers=base_headers()), timeout=60) as resp:
            body = resp.read()
    except urllib.error.HTTPError as e:
        body = e.read()
    plist = plistlib.loads(body)
    urls = plist.get("urls", {})
    print("midStartProvisioning =", urls.get("midStartProvisioning"))
    print("midFinishProvisioning =", urls.get("midFinishProvisioning"))

elif cmd == "start":
    url = sys.argv[2]
    resp = http_post(url, empty_plist())
    plist = plistlib.loads(resp.encode())
    spim = plist["Response"]["spim"]
    STATE.mkdir(exist_ok=True)
    (STATE / "spim.b64").write_text(spim)
    print(f"spim 已保存（{len(spim)} 字符 base64）")

elif cmd == "finish":
    url = sys.argv[2]
    session = json.loads((STATE / "session.json").read_text())
    resp_body = http_post(url, finish_plist(session["cpim"]))
    plist = plistlib.loads(resp_body.encode())
    response = plist["Response"]
    if "X-Apple-I-MD-RINFO" not in response:
        print("finish 响应键:", list(response.keys()))
        print("原始体:", resp_body[:1500])
        sys.exit(1)
    out = {"rinfo": str(response["X-Apple-I-MD-RINFO"]),
           "ptm": response["ptm"], "tk": response["tk"],
           "session": session["session"]}
    (STATE / "finish.json").write_text(json.dumps(out))
    print(f"rinfo={out['rinfo']} ptm={len(out['ptm'])} tk={len(out['tk'])} → finish.json 已保存")

else:
    print(__doc__)
    sys.exit(2)
