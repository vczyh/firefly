#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
version=$(cat VERSION)
build=1
output=dist
universal=false
while (($#)); do
    case "$1" in
        --version|--build|--output)
            if (($# < 2)) || [[ -z "$2" || "$2" == --* ]]; then
                echo "Missing value for $1" >&2
                exit 1
            fi
            case "$1" in
                --version) version=$2 ;;
                --build) build=$2 ;;
                --output) output=$2 ;;
            esac
            shift 2 ;;
        --universal) universal=true; shift ;;
        *) echo "Unknown option: $1" >&2; exit 1 ;;
    esac
done
bash scripts/validate-version.sh "$version"
[[ "$build" =~ ^[0-9]+$ ]] || { echo "Build must be numeric" >&2; exit 1; }
mkdir -p "$output"
output=$(cd "$output" && pwd)
export MACOSX_DEPLOYMENT_TARGET=13.0
sdk_version=$(xcrun --sdk macosx --show-sdk-version)
args=(-c release --product Firefly)
if $universal; then args+=(--arch arm64 --arch x86_64); fi
swift build "${args[@]}"
bin=$(swift build "${args[@]}" --show-bin-path)
rm -rf "$output/Firefly.app"
mkdir -p "$output/Firefly.app/Contents/MacOS" "$output/Firefly.app/Contents/Resources"
app_bin="$output/Firefly.app/Contents/MacOS/Firefly"
cp "$bin/Firefly" "$app_bin"
# SwiftPM stamps the deployment target as the linked SDK, which makes AppKit
# fall back to pre-Liquid-Glass appearance on macOS 26+.
xcrun vtool -set-build-version macos "$MACOSX_DEPLOYMENT_TARGET" "$sdk_version" -replace -output "$app_bin" "$app_bin"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
swiftc -swift-version 6 Sources/Firefly/FireflyGlyph.swift scripts/generate_icon.swift -o "$work/generate_icon"
"$work/generate_icon" "$output/Firefly.app/Contents/Resources/AppIcon.icns"
plist="$output/Firefly.app/Contents/Info.plist"
/usr/bin/plutil -create xml1 "$plist"
for entry in "CFBundleName=Firefly" "CFBundleDisplayName=Firefly" "CFBundleIdentifier=com.vczyh.Firefly" "CFBundleExecutable=Firefly" "CFBundleShortVersionString=$version" "CFBundleVersion=$build" "CFBundleIconFile=AppIcon" "CFBundlePackageType=APPL" "LSMinimumSystemVersion=13.0"; do
    /usr/bin/plutil -insert "${entry%%=*}" -string "${entry#*=}" "$plist"
done
/usr/bin/plutil -insert LSUIElement -bool YES "$plist"
printf 'APPL????' > "$output/Firefly.app/Contents/PkgInfo"
if [[ -n "${CODESIGN_IDENTITY:-}" && "$CODESIGN_IDENTITY" != "-" ]]; then
    codesign --force --deep --options runtime --sign "$CODESIGN_IDENTITY" "$output/Firefly.app"
else
    codesign --force --deep --sign - "$output/Firefly.app"
fi
codesign --verify --deep --strict "$output/Firefly.app"
rm -f "$output/Firefly-$version.zip"
ditto -c -k --sequesterRsrc --keepParent "$output/Firefly.app" "$output/Firefly-$version.zip"
staging="$work/dmg"
mkdir "$staging"
ditto "$output/Firefly.app" "$staging/Firefly.app"
ln -s /Applications "$staging/Applications"
image="$output/Firefly-$version.dmg"
if diskutil image create from --help 2>/dev/null | grep -q -- '--volumeName'; then
    rm -f "$image"
    diskutil image create from --volumeName Firefly --format UDZO "$staging" "$image"
else
    hdiutil create -volname Firefly -srcfolder "$staging" -ov -format UDZO "$image"
fi
(cd "$output" && shasum -a 256 "Firefly-$version.zip" "Firefly-$version.dmg" > checksums.txt)
