BASEDIR = $(shell pwd)

ifeq ($(CI),)
    RESOLVE_FLAGS = -disableAutomaticPackageResolution
endif

all: ipa

ipa:
	@/bin/zsh -o pipefail -c 'xcodebuild -project APP.xcodeproj -scheme APP -configuration Release -sdk iphoneos -derivedDataPath build $(RESOLVE_FLAGS) CODE_SIGNING_ALLOWED=NO OTHER_SWIFT_FLAGS="\$$(inherited) -disable-sandbox" 2>&1 | tee /tmp/app_build.log'
	mkdir -p build/Payload
	rsync -a --delete build/Build/Products/Release-iphoneos/APP.app/ build/Payload/APP.app/
	cd build && rm -f APP.ipa.tmp && zip -qry APP.ipa.tmp Payload && mv APP.ipa.tmp APP.ipa
	mv build/APP.ipa ./

l10n:
	@python3 Tools/l10n_audit.py

clean:
	xcodebuild -project APP.xcodeproj -scheme APP -configuration Release -sdk iphoneos -derivedDataPath build $(RESOLVE_FLAGS) CODE_SIGNING_ALLOWED=NO clean
	rm -f APP.ipa

