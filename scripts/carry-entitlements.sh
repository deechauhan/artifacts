#!/bin/bash
# Gives an unsigned archive's app and share extension their entitlements, ad hoc, so the export
# that signs it for distribution asks for them (#300). The archive is built unsigned so no
# development certificate is made (#325), but then nothing in it says the app and its extension
# share an app group, and the export signs without one. Extensions first: re-signing an app
# seals what's inside it.
#
# usage: scripts/carry-entitlements.sh build/Artifacts.xcarchive
set -euo pipefail
archive="$1"
app="$archive/Products/Applications/Artifacts.app"
here="$(cd "$(dirname "$0")/.." && pwd)"
test -d "$app" || { echo "error: no app at $app" >&2; exit 1; }
codesign --force --sign - --entitlements "$here/ShareExtension/ShareExtension.entitlements" \
  "$app/PlugIns/ArtifactsShare.appex"
codesign --force --sign - --entitlements "$here/App/Artifacts.entitlements" "$app"
codesign --display --entitlements - "$app" 2>/dev/null | grep -q application-groups \
  || { echo "error: the app group didn't take" >&2; exit 1; }
echo "Entitlements carried into $app"
