#!/usr/bin/env bash
set -euo pipefail

IPA_PATH="${1:-build/AliPDF-unsigned.ipa}"
MAX_IPA_MB=40

[[ -f "$IPA_PATH" ]] || { echo "ERROR: IPA not found at $IPA_PATH" >&2; exit 1; }

IPA_BYTES=$(stat -f%z "$IPA_PATH" 2>/dev/null || stat -c%s "$IPA_PATH")
IPA_MB=$(awk "BEGIN { printf \"%.2f\", $IPA_BYTES / 1048576 }")
echo "IPA: $IPA_PATH"
echo "Exact size: $IPA_BYTES bytes ($IPA_MB MB)"
awk "BEGIN { exit ($IPA_BYTES <= $MAX_IPA_MB * 1048576) ? 0 : 1 }" || {
  echo "ERROR: IPA size ${IPA_MB} MB exceeds budget of ${MAX_IPA_MB} MB" >&2; exit 1; }

WORK_DIR="$(mktemp -d)"
trap 'rm -rf "$WORK_DIR"' EXIT
unzip -q "$IPA_PATH" -d "$WORK_DIR"
APP_DIR="$WORK_DIR/Payload/AliPDF.app"
[[ -d "$APP_DIR" ]] || { echo "ERROR: Payload/AliPDF.app missing" >&2; exit 1; }

plutil -lint "$APP_DIR/Info.plist"
plutil -convert json -o "$WORK_DIR/info.json" "$APP_DIR/Info.plist"
python3 - "$WORK_DIR/info.json" <<'PY'
import json, sys
info = json.load(open(sys.argv[1], encoding="utf-8"))
def eq(key, expected):
    actual = info.get(key)
    print(f"  {key}: {actual}")
    if actual != expected:
        raise SystemExit(f"ERROR: Expected {key} == {expected!r}, got {actual!r}")
eq("CFBundleIdentifier", "com.ali.alipdf")
eq("CFBundleDisplayName", "AliPDF")
eq("MinimumOSVersion", "26.0")
eq("LSSupportsOpeningDocumentsInPlace", True)
doc_types = info.get("CFBundleDocumentTypes", [])
utis = [u for dt in doc_types for u in dt.get("LSItemContentTypes", [])]
print(f"  Document UTIs: {utis}")
if "com.adobe.pdf" not in utis:
    raise SystemExit("ERROR: com.adobe.pdf document type missing")
for dt in doc_types:
    if dt.get("LSHandlerRank") != "Alternate":
        raise SystemExit(f"ERROR: LSHandlerRank must be Alternate: {dt}")
print("  OK: identity + PDF document type verified")
PY

ARCH_INFO=$(lipo -info "$APP_DIR/AliPDF")
echo "  $ARCH_INFO"
echo "$ARCH_INFO" | grep -q "arm64" || { echo "ERROR: not arm64" >&2; exit 1; }

[[ -f "$APP_DIR/Assets.car" ]] || { echo "ERROR: Assets.car missing (icon did not compile)" >&2; exit 1; }
[[ -f "$APP_DIR/PrivacyInfo.xcprivacy" ]] || { echo "ERROR: PrivacyInfo.xcprivacy missing" >&2; exit 1; }
plutil -lint "$APP_DIR/PrivacyInfo.xcprivacy"
[[ -f "$APP_DIR/Sample.pdf" ]] || { echo "ERROR: Sample.pdf missing" >&2; exit 1; }
ls -d "$APP_DIR"/*.lproj 2>/dev/null || true

echo "ALL IPA CHECKS PASSED! Exact IPA size: $IPA_MB MB ($IPA_BYTES bytes)"
