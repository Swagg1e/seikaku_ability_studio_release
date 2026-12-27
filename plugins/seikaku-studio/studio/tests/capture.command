#!/bin/zsh
set -eu
cd "${0:A:h}/.."
wd="$(mktemp -d)"
trap 'rm -rf "$wd"' EXIT
swiftc -swift-version 5 Intensity.swift Presentation.swift Configuration.swift Journal.swift Review.swift Picker.swift HotKey.swift Extract.swift Verbal.swift QuestionStem.swift Practice.swift Bridge.swift Consistency.swift tests/CaptureTests.swift -o "$wd/check"
"$wd/check"
swiftc -swift-version 5 HotKey.swift tests/ShortcutCheck.swift -o "$wd/keys"
"$wd/keys"
swiftc -swift-version 5 Intensity.swift Presentation.swift Configuration.swift Journal.swift Review.swift Picker.swift HotKey.swift Extract.swift Verbal.swift QuestionStem.swift Practice.swift Bridge.swift Consistency.swift tests/BatchTests.swift -o "$wd/batches"
"$wd/batches"
