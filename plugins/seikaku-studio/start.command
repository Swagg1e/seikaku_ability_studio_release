#!/bin/zsh
set -eu
cd "${0:A:h}"
app="${SEIKAKU_HOME:-$HOME/Library/Application Support/Seikaku Studio Release}/Seikaku Studio Bank.app"
exe="$app/Contents/MacOS/SeikakuBank"
if [[ ! -x "$exe" || studio/Intensity.swift -nt "$exe" || src/App.swift -nt "$exe" || src/Core.swift -nt "$exe" || src/Capture.swift -nt "$exe" || src/Test.swift -nt "$exe" || bank.json -nt "$exe" || "${1:-}" == --build ]]; then
 mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
 cp bank.json "$app/Contents/Resources/"
 cp Info.plist "$app/Contents/"
 swiftc -swift-version 5 -module-cache-path "${TMPDIR:-/tmp}/seikaku-modules" src/*.swift studio/Intensity.swift -o "$exe"
 codesign --force --sign - "$app"
fi
case "${1:-}" in
 --build) exit 0;;
 --test|--lookup) exec "$exe" "$@";;
 *) exec /bin/zsh studio/start.command;;
esac
