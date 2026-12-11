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

l10n-widget:
	@python3 tools/gen_widget_strings.py

order:
	@python3 tools/gen_order_file.py --binary build/Build/Products/Release-iphoneos/APP.app/APP --out APP/launch.order

order-verify:
	@nm -n build/Build/Products/Release-iphoneos/APP.app/APP | grep -E "3APP3AppV|12ThemeManager|12SettingsView" | head -12

orderfile-collect:
	@tools/orderfile/collect.sh build

orderfile-gen:
	@tools/orderfile/collect.sh gen

macho-verify:
	@tools/macho-harness/run.sh

clean:
	xcodebuild -quiet -project APP.xcodeproj -scheme APP -configuration Release -sdk iphoneos -destination "generic/platform=iOS" -derivedDataPath build $(RESOLVE_FLAGS) CODE_SIGNING_ALLOWED=NO clean
	rm -f APP.ipa

.PHONY: all ipa l10n l10n-widget order order-verify orderfile-collect orderfile-gen macho-verify clean

