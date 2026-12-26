#!/bin/zsh
set -euo pipefail
unset SDKROOT
cd "${0:A:h}"
root="${SEIKAKU_HOME:-$HOME/Library/Application Support/Seikaku Studio Release}"
app="$root/Seikaku Studio.app"
exe="$app/Contents/MacOS/SeikakuStudio"
mkdir -p "$root"
# A marketplace copy can have fresh mtimes for identical source. Keep the
# existing signed bundle in that case, including after granting screen access.
stamp="$app/Contents/Resources/BuildInputs"
inputs="$(LC_ALL=C /usr/bin/shasum -a 256 -- *.swift Info.plist engine.py ability.py assets/AppIcon.icns samples/*)"
if [[ ! -x "$exe" || ! -f "$stamp" || "$(<"$stamp")" != "$inputs" || "${1:-}" == --build ]] ||
   ! codesign --verify --strict "$app" >/dev/null 2>&1; then
   stage="$(mktemp -d "$root/.build.XXXXXX")"
   trap 'rm -rf "$stage"' EXIT
   dest="$stage/Seikaku Studio.app"
   mkdir -p "$dest/Contents/MacOS" "$dest/Contents/Resources"
   cp Info.plist "$dest/Contents/"
   cp -R samples engine.py ability.py assets/AppIcon.icns "$dest/Contents/Resources/"
   print -r -- "$inputs" > "$dest/Contents/Resources/BuildInputs"
   swiftc -O -whole-module-optimization -swift-version 5 -module-cache-path "${TMPDIR:-/tmp}/seikaku-modules" *.swift -o "$dest/Contents/MacOS/SeikakuStudio"
   codesign --force --sign - "$dest"
   codesign --verify --strict "$dest"
   if [[ -d "$app" ]]; then
     [[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$app/Contents/Info.plist")" == local.studio.seikakustudio ]] || exit 1
     mv "$app" "$stage/old.app"
   fi
   if ! mv "$dest" "$app"; then
     if [[ -d "$stage/old.app" && ! -e "$app" ]]; then mv "$stage/old.app" "$app"; fi
     exit 1
   fi
fi
case "${1:-}" in
 --build|--path) print -r -- "$app" ;;
 "") open "$app" ;;
 *) exit 2 ;;
esac
