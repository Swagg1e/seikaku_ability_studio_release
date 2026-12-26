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
# A pinned leaf is local to this installation. Never silently switch a
# pinned or previously certificate-signed app back to ad hoc identity.
pin="$root/SigningIdentity"
if [[ ! -e "$pin" && ! -L "$pin" ]]; then
   /usr/bin/python3 -IB "$PWD/configure_signing.py" >&2
fi
[[ -f "$pin" ]] || { echo "缺少发布版签名配置，已停止安装。" >&2; exit 1; }
typeset -a signing verify
signing=(--sign -)
verify=(--verify --strict)
if [[ -e "$pin" || -L "$pin" ]]; then
   [[ -f "$pin" && ! -L "$pin" && -O "$pin" ]] || { echo "签名配置不可用。" >&2; exit 1; }
   identity="$(<"$pin")"
   [[ "$identity" =~ '^[[:xdigit:]]{40}$' ]] || { echo "签名证书指纹无效。" >&2; exit 1; }
   chain="${STUDIO_SIGNING_KEYCHAIN:-$HOME/Library/Keychains/login.keychain-db}"
   signing=(--sign "$identity" --keychain "$chain" --timestamp=none)
   verify+=(-R "=identifier \"local.studio.seikakustudio\" and certificate leaf = H\"$identity\"")
elif [[ -x "$exe" ]] && [[ "$(/usr/bin/codesign -d -r- "$app" 2>/dev/null)" == *"certificate leaf"* ]]; then
   echo "缺少 SigningIdentity，请先恢复原签名配置。已保留现有版本。" >&2
   exit 1
fi
stamp="$app/Contents/Resources/BuildInputs"
inputs="$(LC_ALL=C /usr/bin/shasum -a 256 -- *.swift Info.plist engine.py ability.py assets/AppIcon.icns samples/*)"
if [[ ! -x "$exe" || ! -f "$stamp" || "$(<"$stamp")" != "$inputs" || "${1:-}" == --build ]] ||
   ! /usr/bin/codesign "$verify[@]" "$app" >/dev/null 2>&1; then
   stage="$(mktemp -d "$root/.build.XXXXXX")"
   trap 'rm -rf "$stage"' EXIT
   dest="$stage/Seikaku Studio.app"
   mkdir -p "$dest/Contents/MacOS" "$dest/Contents/Resources"
   cp Info.plist "$dest/Contents/"
   cp -R samples engine.py ability.py assets/AppIcon.icns "$dest/Contents/Resources/"
   print -r -- "$inputs" > "$dest/Contents/Resources/BuildInputs"
   swiftc -O -whole-module-optimization -swift-version 5 -module-cache-path "${TMPDIR:-/tmp}/seikaku-modules" *.swift -o "$dest/Contents/MacOS/SeikakuStudio"
   /usr/bin/codesign --force "$signing[@]" "$dest" || {
     echo "签名失败，请检查原证书和钥匙串。已停止安装。" >&2
     exit 1
   }
   /usr/bin/codesign "$verify[@]" "$dest"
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
