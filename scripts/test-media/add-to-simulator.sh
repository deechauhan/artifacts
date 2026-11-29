#!/usr/bin/env bash
# Puts the photo-memories test media into a simulator's photo library (MemoriesUITests uses them):
# a BA boarding pass, an Odeon ticket and a street sign, all in London in the last week, and a
# 3-second video of a BFI IMAX ticket (#299). Run once per simulator.
#
#   scripts/test-media/add-to-simulator.sh <simulator udid>
set -euo pipefail
udid="${1:?usage: $0 <simulator udid>}"
here="$(cd "$(dirname "$0")" && pwd)"
out="$(mktemp -d)"
swift "$here/make_photos.swift" "$out"
swift "$here/make_video.swift" "$out/imax.mov"
xcrun simctl addmedia "$udid" "$out"/*.jpg "$out/imax.mov"
echo "Added the test photos and video to $udid"
