#!/bin/bash
# Compile each layer with only its permitted dependencies, independent of Xcode's source list.
set -euo pipefail
cd "$(dirname "$0")/../PhotoOrganize"

sdk=$(xcrun --sdk iphonesimulator --show-sdk-path)
target="$(uname -m)-apple-ios27.0-simulator"
files=()
for layer in Domain CoreSupport Services Application; do
    while IFS= read -r -d '' file; do
        files+=("$file")
    done < <(find "$layer" -type f -name '*.swift' -print0)
    echo "Checking $layer and its dependencies"
    xcrun swiftc -typecheck -parse-as-library -swift-version 5 -D DEBUG \
        -module-name PhotoOrganize -sdk "$sdk" -target "$target" "${files[@]}"
done

# The app target is a single Swift module. Keep system mutation APIs out of UI code.
if grep -Enr --include='*.swift' 'store\.(library\.|persistence\.)|PhotoLibraryService\(|PHPhotoLibrary\.shared\(|VisionSorting\.shared\.' Views; then
    echo "Route library changes and persistence through Application" >&2
    exit 1
fi
