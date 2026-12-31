#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
find Achico -name '*.swift' -print0 | xargs -0 swiftc -parse
# Swift 6.1's Linux Observation shared library can fail to link.
if [ "$(uname -s)" = Linux ]; then set -- -static-stdlib; else set --; fi
swiftc "$@" Achico/Processor/CompressionFormat.swift Achico/Processor/CompressionBatch.swift Achico/Processor/CopyExport.swift Tests/BatchChecks.swift -o "$scratch/checks"
"$scratch/checks"
if [ "$(uname -s)" = Darwin ]; then
    export MACOSX_DEPLOYMENT_TARGET=14.0
    swiftc -j 1 -parse-as-library Achico/Processor/*.swift Achico/Resources/CompressionSettings.swift \
        Tests/PDFChecks.swift -o "$scratch/pdf-checks"
    "$scratch/pdf-checks"
fi
