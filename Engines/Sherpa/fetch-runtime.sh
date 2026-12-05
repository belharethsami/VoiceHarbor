#!/bin/bash
set -euo pipefail

# These binary distributions are the checksummed inputs used by sherpa-onnx's
# upstream Swift package. Obtain only the two static frameworks we link.
platform=${1:-ios}
vendor=${2:-"$(cd "$(dirname "$0")/../.." && pwd)/Vendor/$platform"}
case "$platform" in
  ios) sherpa_sha=36603efc0908a18a3b4b5ec1a81a15accddbe9948720bf4d931ee14506f42481
       ort_sha=2c2299acbb461d26d4bac4bc85985d40e7c7177ed6072703ae0846d88b0b4599 ;;
  macos) sherpa_sha=f54fb8f2dc19a655e7043fc9f1b260cd4b7e9fd7eceb0136310653ae459a015f
         ort_sha=cb0b0bec912c77229517c463e28a3fac9674c521f9599919efff1ef2b42f3da0 ;;
  *) echo 'Usage: fetch-runtime.sh [ios|macos] [destination]' >&2; exit 2 ;;
esac
mkdir -p "$vendor"
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT

fetch() {
  local name=$1 url=$2 sha=$3
  if [[ -d "$vendor/$name.xcframework" && -f "$vendor/$name.sha256" ]] && [[ $(cat "$vendor/$name.sha256") = "$sha" ]]; then return; fi
  curl --fail --silent --show-error --location --retry 3 "$url" -o "$scratch/$name.zip"
  echo "$sha  $scratch/$name.zip" | shasum -a 256 --check --status
  mkdir "$scratch/$name"
  ditto -x -k "$scratch/$name.zip" "$scratch/$name"
  local framework
  framework=$(find "$scratch/$name" -name '*.xcframework' -type d -maxdepth 2 | head -1)
  test -n "$framework"
  if [[ -d "$vendor/$name.xcframework" ]]; then
    echo "Remove the existing $vendor/$name.xcframework before replacing it." >&2
    return 1
  fi
  mv "$framework" "$vendor/$name.xcframework"
  echo "$sha" > "$vendor/$name.sha256"
}

fetch sherpa-onnx "https://github.com/k2-fsa/sherpa-onnx/releases/download/xcframework/sherpa-onnx-v2.0.3-$platform-static.xcframework.zip" "$sherpa_sha" &
sherpa_pid=$!
fetch onnxruntime "https://github.com/csukuangfj/onnxruntime-libs/releases/download/v1.28.2/onnxruntime-$platform-static-xcframework-1.28.2.xcframework.zip" "$ort_sha" &
ort_pid=$!
sherpa_status=0
wait "$sherpa_pid" || sherpa_status=$?
wait "$ort_pid"
exit "$sherpa_status"
