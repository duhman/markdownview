#!/usr/bin/env bash
# Build a signed, sandboxed application for the host Mac.
set -euo pipefail
cd "$(dirname "$0")"

CONFIG=release
INSTALL=false
for argument in "$@"; do
    case "$argument" in
        release|debug) CONFIG="$argument" ;;
        --install) INSTALL=true ;;
        *) echo "Usage: $0 [release|debug] [--install]" >&2; exit 2 ;;
    esac
done

APP=MarkdownView.app
plutil -lint Assets/Info.plist Assets/MarkdownView.entitlements
swift build -c "$CONFIG"
BINARY="$(swift build -c "$CONFIG" --show-bin-path)/MarkdownView"
test -x "$BINARY"

STAGING="$(mktemp -d "$PWD/.build/package.XXXXXX")"
trap 'rm -rf "$STAGING"' EXIT
CONTENTS="$STAGING/$APP/Contents"
mkdir -p "$CONTENTS/MacOS" "$CONTENTS/Resources"
cp "$BINARY" "$CONTENTS/MacOS/"
cp Assets/MarkdownView.icns "$CONTENTS/Resources/"
cp Assets/Info.plist "$CONTENTS/"
codesign --force --sign - --entitlements Assets/MarkdownView.entitlements "$STAGING/$APP"
codesign --verify --strict "$STAGING/$APP"
lipo -info "$CONTENTS/MacOS/MarkdownView"

# Stage next to the destination so installation is a single filesystem operation.
publish_bundle() (
    local directory="$1" target="$1/$APP" stage existing operation=new
    if [[ -e "$target" || -L "$target" ]]; then
        existing="$(plutil -extract CFBundleIdentifier raw "$target/Contents/Info.plist" 2>/dev/null || true)"
        if [[ -L "$target" || "$existing" != "com.bigmac.markdownview" ]]; then
            echo "Refusing to overwrite an unrelated item at $target" >&2
            exit 1
        fi
        operation=replace
    fi
    stage="$(mktemp -d "$directory/.MarkdownView.XXXXXX")"
    trap 'rm -rf "$stage"' EXIT
    ditto "$STAGING/$APP" "$stage/$APP"
    codesign --verify --strict "$stage/$APP"
    swift - "$stage/$APP" "$target" "$operation" <<'SWIFT'
import Darwin
let args = CommandLine.arguments
let flags = args[3] == "replace" ? RENAME_SWAP : RENAME_EXCL
if renamex_np(args[1], args[2], UInt32(flags)) != 0 {
    perror("Could not install MarkdownView")
    exit(1)
}
SWIFT
    codesign --verify --strict "$target"
    echo "Created $target"
)

publish_bundle "$PWD"
if [[ "$INSTALL" == true ]]; then publish_bundle /Applications; fi
