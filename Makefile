SHELL := /bin/bash
APP := dist/ChatFold.app
SOURCES := $(wildcard Sources/ChatFold/*.swift Sources/ChatFold/*/*.swift)
ARCHS ?= arm64 x86_64
BINARIES := $(addprefix .build/chatfold-release/ChatFold-,$(ARCHS))
SWIFTFLAGS := -parse-as-library -swift-version 5 -O -whole-module-optimization -module-name ChatFold
# ChatFold Local 的公开证书指纹，codesign 据此精确选择登录钥匙串中的身份。
override RELEASE_CERT := 06B24D5FB7FBAEC0D2067A190368BDF90177E2F7
SIGN_IDENTITY ?= $(RELEASE_CERT)
export SIGN_IDENTITY

# 允许开发者显式指定本地 app 签名，发布包必须沿用固定证书。
ifneq ($(filter dmg signing-check,$(MAKECMDGOALS)),)
ifneq ($(SIGN_IDENTITY),$(RELEASE_CERT))
$(error 发布必须使用 ChatFold Local，不能替换签名身份)
endif
endif

define verify_archs
for arch in $(ARCHS); do \
	xcrun lipo "$(1)/Contents/MacOS/ChatFold" -verify_arch "$$arch" || \
		{ echo "应用缺少所需架构 $$arch" >&2; exit 1; }; \
done
endef

.PHONY: app test windows-check render signing-check dmg
app: $(BINARIES) Resources/Info.plist .build/ChatFold.icns
	@if [[ "$$SIGN_IDENTITY" == "$(RELEASE_CERT)" ]] && ! security find-identity -p codesigning | grep -qiF "$(RELEASE_CERT)"; then \
		echo '钥匙串中缺少 ChatFold Local 发布证书或私钥。仅本地调试可用 make app SIGN_IDENTITY=-' >&2; exit 1; \
	fi
	mkdir -p $(APP)/Contents/{MacOS,Resources}
	plutil -lint Resources/Info.plist
	cp Resources/Info.plist $(APP)/Contents/
	cp .build/ChatFold.icns $(APP)/Contents/Resources/
	xcrun lipo -create $(BINARIES) -output $(APP)/Contents/MacOS/ChatFold
	$(call verify_archs,$(APP))
	codesign --force --sign "$$SIGN_IDENTITY" --options runtime $(APP)
	codesign --verify --all-architectures --strict --verbose=2 $(APP)

.build/chatfold-release/ChatFold-%: $(SOURCES) Makefile
	mkdir -p $(@D)
	xcrun swiftc $(SWIFTFLAGS) -target $*-apple-macos14.0 $(SOURCES) -o $@

.build/ChatFold.icns: Tools/MakeIcon.swift
	xcrun swift Tools/MakeIcon.swift .build/ChatFold.iconset
	iconutil -c icns .build/ChatFold.iconset -o $@

test:
	bash Tools/checks.sh

windows-check:
	bash Tools/windows-check.sh

render: .build/ChatFold.icns
	bash Tools/render.sh

signing-check: app
	bash Tools/check-signing.sh "$(APP)" "$(RELEASE_CERT)"

# 在同一临时目录内验签、封装与校验，避免其他构建替换已检查的应用或镜像。
dmg: app
	@set -eu; \
	stage="$$(mktemp -d dist/.image.XXXXXXXX)"; \
	trap 'rm -R "$$stage"' EXIT; \
	image="$$stage/ChatFold.dmg"; \
	mkdir "$$stage/contents"; \
	ditto "$(APP)" "$$stage/contents/ChatFold.app"; \
	$(call verify_archs,$$stage/contents/ChatFold.app); \
	ln -s /Applications "$$stage/contents/Applications"; \
	bash Tools/check-signing.sh "$$stage/contents/ChatFold.app" "$(RELEASE_CERT)"; \
	hdiutil create -quiet -format UDZO -volname "ChatFold" -srcfolder "$$stage/contents" "$$image"; \
	codesign --sign "$(RELEASE_CERT)" --identifier dev.chatfold.mac.dmg "$$image"; \
	codesign --verify --strict -R='identifier "dev.chatfold.mac.dmg" and certificate leaf = H"$(RELEASE_CERT)"' "$$image"; \
	hdiutil verify "$$image"; \
	mv -f "$$image" dist/ChatFold.dmg
