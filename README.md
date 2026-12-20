## 大白话：Unlicense 许可证——你用、改、卖，换命名，你开心就好！

##### ”社区的核心精神“
```js
——如果每份公开的代码都要附加一堆条条框框，劝退很多人主动分享。

——“代码能用、能被改进” 比 “内容归属” 重要得多。
```
🔴 <font color="red">遵循 [Unlicense 许可证](https://unlicense.org/#unlicensed-free-software)</font>

🟢 <font color="green">遵循 [早期黑客文化](https://en.wikipedia.org/wiki/Hacker_culture) 是"无限制"的</font>

🔵 <font color="blue">[早期 UNIX](https://en.wikipedia.org/wiki/History_of_Unix) 是"无限制"的</font>


# 工作流
```js

name: Build IPA

on:
  push:
    branches: [ "main" ]
  workflow_dispatch:

concurrency:
  group: build-${{ github.ref }}
  cancel-in-progress: true

jobs:
  build:
    runs-on: macos-15-intel
    timeout-minutes: 60
    permissions:
      contents: read
    steps:
     - uses: actions/checkout@v7

     - name: Run downloader regression (12 scenarios)
       run: |
         cd tools/download-harness
         ./run.sh

     - name: Compile
       run: make

     - name: Upload artifact
       uses: actions/upload-artifact@v7
       with:
        name: APP
        path: APP.ipa
        if-no-files-found: error
```

# make文件
```js
BASEDIR = $(shell pwd)

ifeq ($(CI),)
    RESOLVE_FLAGS = -disableAutomaticPackageResolution
endif

all: ipa

ipa:
	@python3 tools/check_package_refs.py
	@/bin/zsh -o pipefail -c 'xcodebuild -quiet -project APP.xcodeproj -scheme APP -configuration Release -sdk iphoneos -destination "generic/platform=iOS" -derivedDataPath build $(RESOLVE_FLAGS) CODE_SIGNING_ALLOWED=NO OTHER_SWIFT_FLAGS="\$$(inherited) -disable-sandbox" 2>&1 | tee /tmp/app_build.log'
	@echo "BUILD SUCCEEDED"
	mkdir -p build/Payload
	rsync -a --delete build/Build/Products/Release-iphoneos/APP.app/ build/Payload/APP.app/
	cd build && rm -f APP.ipa.tmp && zip -qry APP.ipa.tmp Payload && mv APP.ipa.tmp APP.ipa
	mv build/APP.ipa ./

l10n:
	@python3 tools/l10n_audit.py
	@python3 tools/gen_widget_strings.py --check

order:
	@python3 tools/gen_order_file.py --binary build/Build/Products/Release-iphoneos/APP.app/APP --out APP/launch.order

clean:
	xcodebuild -quiet -project APP.xcodeproj -scheme APP -configuration Release -sdk iphoneos -destination "generic/platform=iOS" -derivedDataPath build $(RESOLVE_FLAGS) CODE_SIGNING_ALLOWED=NO clean
	rm -f APP.ipa

.PHONY: all ipa l10n order clean
```

![Preview](./X/14.png)
![Preview](./X/13.png)

# 本地编译 APP.ipa 方法
## 终端: cd APP这文件夹
## 终端: make

# LiveContainer 分发（发给测试者）
```js
make                      # 先产出 APP.ipa（未签名）
make lc                   # 产出 APP-LC.ipa（剥掉 LC 用不了的 PlugIns/Widget）
IPA_IN=APP-LC.ipa IPA_OUT=APP-LC-signed.ipa \
PROFILE=证书目录/描述文件.mobileprovision \
  ./sign-fixed.sh 证书.p12 p12密码
# => APP-LC-signed.ipa 直接发测试者导入 LiveContainer
```
测试者拿到的文件：APP-LC-signed.ipa（已签名，导入即用）＋ [LiveContainer-安装指南.md](./LiveContainer-安装指南.md)
注意：应用最低 iOS 17.0；证书 profile 绑定固定 bundle id，Widget appex 签不了，所以 LC/签名包一律不带 PlugIns。


---


---


<!-- 左右排列 -->
<div style="display: flex; justify-content: space-evenly; align-items: center; width: 100%; overflow: auto; gap: 40px; padding: 10px 0;">
    <img src="./X/1.PNG" alt="Preview" width="300" />
    <img src="./X/2.PNG" alt="Preview" width="300" />
    <img src="./X/3.PNG" alt="Preview" width="300" />
    <img src="./X/4.PNG" alt="Preview" width="300" />
    <img src="./X/5.PNG" alt="Preview" width="300" />
    <img src="./X/6.PNG" alt="Preview" width="300" />
</div>

<hr style="border: 1px solid #ccc; margin: 20px 0;">

---

<!-- 左右排列 -->
<div style="display: flex; justify-content: space-evenly; align-items: center; width: 100%; overflow: auto; gap: 40px; padding: 10px 0;">
    <img src="./X/7.PNG" alt="Preview" width="300" />
    <img src="./X/8.PNG" alt="Preview" width="300" />
    <img src="./X/9.PNG" alt="Preview" width="300" />
    <img src="./X/10.PNG" alt="Preview" width="300" />
    <img src="./X/11.PNG" alt="Preview" width="300" />
    <img src="./X/12.PNG" alt="Preview" width="300" />
</div>

<hr style="border: 1px solid #ccc; margin: 20px 0;">