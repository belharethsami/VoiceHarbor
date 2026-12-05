#!/bin/bash
# Run after build.sh and the app's runtime bootstrap script.
set -euo pipefail
if [[ $# != 1 ]]; then
  echo "Usage: $0 /absolute/path/to/BlueV3-bundle" >&2
  exit 2
fi
pack=$(cd "$1" && pwd)
cd "$(dirname "$0")"
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
ort="../../Vendor/macos/onnxruntime.xcframework/macos-arm64_x86_64"
cargo build --release --lib --locked
xcrun swiftc -O -I include BlueEngine.swift Checks/main.swift \
  target/release/libvoiceharbor_blue.a -F "$ort" -framework onnxruntime \
  -framework Security -framework Accelerate -framework CoreML -lc++ -o "$scratch/test"
/usr/bin/sandbox-exec -p '(version 1) (allow default) (deny network*)' "$scratch/test" "$pack"
