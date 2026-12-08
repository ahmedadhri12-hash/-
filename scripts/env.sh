#!/usr/bin/env bash
# Source me: `source scripts/env.sh`
export HOME="${HOME:-/root}"
export FLUTTER_ROOT=/opt/flutter
export ANDROID_HOME=/opt/android-sdk
export ANDROID_SDK_ROOT=/opt/android-sdk
export PATH="/opt/flutter/bin:/opt/flutter/bin/cache/dart-sdk/bin:$ANDROID_HOME/cmdline-tools/latest/bin:$ANDROID_HOME/platform-tools:$PATH"
export PUB_CACHE="${PUB_CACHE:-$HOME/.pub-cache}"
