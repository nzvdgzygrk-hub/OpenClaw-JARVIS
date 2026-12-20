#!/usr/bin/env bash
# Experimental iPhone-only unsigned IPA for personal sideloading.
# Run on a disposable macOS checkout; does not contact a Gateway.
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"
python3 - <<'PY'
from pathlib import Path
p = Path("apps/ios/project.yml")
s = p.read_text()
# Keep the original application untouched outside this build checkout. Do not
# embed Watch, widget or share targets: personal signing is more restrictive.
for old in (
    "      - target: OpenClawShareExtension\n        embed: true\n",
    "      - target: OpenClawActivityWidget\n        embed: true\n",
    "      - target: OpenClawWatchApp\n",
):
    if old not in s:
        raise SystemExit(f"Unexpected project layout: {old}")
    s = s.replace(old, "", 1)
s = s.replace("        CFBundleDisplayName: OpenClaw\n", "        CFBundleDisplayName: JARVIS\n", 1)
s = s.replace("        OPENCLAW_URL_SCHEME: openclaw\n", "        OPENCLAW_URL_SCHEME: openclaw-jarvis\n", 1)
# The upstream prebuild lint jobs require a separately pinned toolchain.
# This experimental unsigned build still runs the Swift compiler.
start = s.index("    preBuildScripts:\n", s.index("targets:\n"))
end = s.index("    settings:\n", start)
s = s[:start] + s[end:]
p.write_text(s)
PY
cat > apps/ios/LocalSigning.xcconfig <<'EOF'
OPENCLAW_APP_BUNDLE_ID = ai.openclawfoundation.app.jarvis
OPENCLAW_SHARE_BUNDLE_ID = ai.openclawfoundation.app.jarvis.share
OPENCLAW_ACTIVITY_WIDGET_BUNDLE_ID = ai.openclawfoundation.app.jarvis.activitywidget
OPENCLAW_WATCH_APP_BUNDLE_ID = ai.openclawfoundation.app.jarvis.watchkitapp
OPENCLAW_APP_GROUP_ID = group.ai.openclawfoundation.app.jarvis.shared
EOF
python3 scripts/generate-jarvis-sounds.py
pnpm ios:gen
xcodebuild -project apps/ios/OpenClaw.xcodeproj -scheme OpenClaw \
  -configuration Release -destination 'generic/platform=iOS' \
  -derivedDataPath "$PWD/apps/ios/build/jarvis-derived" \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO \
  build
app="apps/ios/build/jarvis-derived/Build/Products/Release-iphoneos/OpenClaw.app"
test -d "$app"
for sound in jarvis-start-g jarvis-work-h jarvis-analysis-c; do
  cmp "apps/ios/Resources/JarvisSounds/$sound.wav" "$app/JarvisSounds/$sound.wav"
done
out="$PWD/apps/ios/build/jarvis-ipa"
mkdir -p "$out/Payload"
ditto "$app" "$out/Payload/OpenClaw.app"
/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$out/Payload/OpenClaw.app/Info.plist"
test "$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$out/Payload/OpenClaw.app/Info.plist")" = ai.openclawfoundation.app.jarvis
(cd "$out" && zip -qry JARVIS-unsigned.ipa Payload)
unzip -tq "$out/JARVIS-unsigned.ipa"

