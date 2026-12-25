#!/bin/bash
set -euo pipefail

# 模拟更新包，检查两个不同构建能否通过对方的 macOS 签名身份要求。
app="${1:?请提供已签名的叠语应用}"
identity="${2:?请提供发布证书的指纹}"
requirement="identifier \"dev.chatfold.mac\" and certificate leaf = H\"$identity\""

verify_app() {
    /usr/bin/codesign --verify --strict --all-architectures -R="$2" "$1"
}

designated_requirement() {
    /usr/bin/codesign -dr - "$1" 2>&1 | sed -n 's/^designated => //p'
}

verify_app "$app" "$requirement"
work="$(mktemp -d "${TMPDIR:-/tmp}/ChatFold-signing.XXXXXXXX")"
trap 'rm -R "$work"' EXIT
next="$work/ChatFold.app"
ditto "$app" "$next"
plist="$next/Contents/Info.plist"
version="$(plutil -extract CFBundleVersion raw "$plist")"
plutil -replace CFBundleVersion -string "$version.1" "$plist"
/usr/bin/codesign --force --sign "$identity" --options runtime "$next"
verify_app "$next" "$requirement"

if cmp -s "$app/Contents/MacOS/ChatFold" "$next/Contents/MacOS/ChatFold"; then
    echo "签名检查需要两份内容不同的构建" >&2
    exit 1
fi
first="$(designated_requirement "$app")"
second="$(designated_requirement "$next")"
[[ -n "$first" && -n "$second" ]] || { echo "构建缺少固定签名身份" >&2; exit 1; }
verify_app "$next" "$first"
verify_app "$app" "$second"
echo "通过 · 两个不同构建由同一发布证书签名，且相互满足签名身份要求"
