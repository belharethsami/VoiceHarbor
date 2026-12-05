#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
rustup target add aarch64-apple-ios aarch64-apple-ios-sim
bash Engines/Sherpa/fetch-runtime.sh ios
bash Engines/Blue/build.sh
xcodegen generate
