#!/bin/sh
set -eu
if [ "$(uname -s)" != Darwin ]; then
    echo "Requires a macOS desktop and Xcode 16 or later." >&2
    exit 1
fi
cd "$(dirname "$0")/.."
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
output=$(mktemp -d)
export MACOSX_DEPLOYMENT_TARGET=14.0
swiftc -parse-as-library Achico/Processor/*.swift Achico/Resources/CompressionSettings.swift \
    Achico/Views/DropZoneView.swift Achico/Views/MultiFileProcessingView.swift Tests/Capture.swift -o "$scratch/capture"
"$scratch/capture" "$output"
echo "Native snapshots written to $output"
