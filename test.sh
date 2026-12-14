#!/bin/zsh
set -eu
cd "${0:A:h}"
mkdir -p .build
target="$(uname -m)-apple-macos14.0"
for suite in Core ActivityTests ReadTests; do
  files=(Sources/Activity.swift)
  if [[ "$suite" != ActivityTests ]]; then
    files+=(Sources/Windows.swift Sources/Model.swift)
  fi
  swiftc -swift-version 5 -target "$target" "${files[@]}" "Tests/$suite.swift" -o ".build/$suite"
  ".build/$suite"
done
