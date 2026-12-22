#!/bin/sh
# Runs the tests. With only the Command Line Tools, Swift can't find its test plugin, so name the folder.
set -eu
cd "$(dirname "$0")/.."

PLUGINS="$(xcode-select -p)/usr/lib/swift/host/plugins/testing"
if [ -d "$PLUGINS" ]; then
  set -- -Xswiftc -plugin-path -Xswiftc "$PLUGINS" "$@"
fi
swift test "$@"
