#!/bin/bash
# Rebuild the Rust adapter for iPhone and Apple Silicon iOS Simulator.
set -euo pipefail
cd "$(dirname "$0")"
here="$PWD"
revision=582d8203b4d6abf7bb1924e9af2b3be11df95a11
checksum=09f2c24c4a3e3771f430b0791a1cbe67a896835926aaff41ce7071956aa82dbf
mkdir -p build
archive="build/mambotts-$revision.tar.gz"
if [[ ! -f "$archive" ]]; then
  curl -fL --retry 3 "https://codeload.github.com/maxmelichov/MamboTTS/tar.gz/$revision" -o "$archive.partial"
  mv "$archive.partial" "$archive"
fi
echo "$checksum  $archive" | shasum -a 256 -c -
staging=$(mktemp -d "$here/build/source.XXXXXX")
trap 'rm -rf "$staging"' EXIT
tar -xzf "$archive" -C "$staging" --strip-components=2 \
  "MamboTTS-$revision/crates/blue-rs" "MamboTTS-$revision/crates/renikud-plus-rs"
(cd "$staging" && patch -p1 < "$here/mobile.patch")
rm -rf "$here/build/upstream"
mv "$staging" "$here/build/upstream"
export IPHONEOS_DEPLOYMENT_TARGET=17.0
export CARGO_TARGET_DIR="$here/target"
for triple in aarch64-apple-ios aarch64-apple-ios-sim; do
  cargo build --release --lib --locked --target "$triple"
done
framework="$here/build/VoiceHarborBlue.xcframework"
rm -rf "$framework"
xcodebuild -create-xcframework \
  -library "$CARGO_TARGET_DIR/aarch64-apple-ios/release/libvoiceharbor_blue.a" -headers "$here/include" \
  -library "$CARGO_TARGET_DIR/aarch64-apple-ios-sim/release/libvoiceharbor_blue.a" -headers "$here/include" \
  -output "$framework"
