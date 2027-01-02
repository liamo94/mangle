#!/usr/bin/env bash
# Mangle Direct (the GitHub download, with Sparkle) and Mangle (the App Store) build the same app,
# so their settings have to stay in step. This fails if they've drifted apart in anything but
# the expected differences, so a change made to one target gets made to the other:
#   - Direct/Info.plist is Mangle/Info.plist plus Sparkle's SU* keys, which the App Store build
#     must not have.
#   - The targets' build settings differ only in the keys in EXPECTED below.
# build.yml runs it.
set -euo pipefail
cd "$(dirname "$0")/.."

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

plutil -convert json -o "$tmp/store.json" Mangle/Info.plist
plutil -convert json -o "$tmp/direct.json" Direct/Info.plist
plutil -convert json -o "$tmp/project.json" Mangle.xcodeproj/project.pbxproj
python3 - "$tmp" <<'PY'
import json, sys
tmp = sys.argv[1]
load = lambda name: json.load(open(f"{tmp}/{name}.json"))
errors = []

store, direct = load("store"), load("direct")
sparkle = {k for k in direct if k.startswith("SU")}
if not {"SUFeedURL", "SUPublicEDKey"} <= sparkle:
    errors.append("Direct/Info.plist is missing SUFeedURL or SUPublicEDKey.")
if any(k.startswith("SU") for k in store):
    errors.append("Mangle/Info.plist has Sparkle keys; they belong in Direct/Info.plist only.")
if {k: v for k, v in direct.items() if k not in sparkle} != store:
    errors.append("Direct/Info.plist differs from Mangle/Info.plist in more than its SU* keys.")

EXPECTED = {"CODE_SIGN_ENTITLEMENTS", "INFOPLIST_FILE", "PRODUCT_NAME",
            "SWIFT_ACTIVE_COMPILATION_CONDITIONS"}
# The App Store target also carries Xcode's iOS template settings, which don't apply.
IOS = lambda k: "sdk=iphone" in k or k.startswith("INFOPLIST_KEY_UISupportedInterfaceOrientations")
objects = load("project")["objects"]
targets = {o["name"]: o for o in objects.values() if o.get("isa") == "PBXNativeTarget"}
def settings(target):
    configs = objects[targets[target]["buildConfigurationList"]]["buildConfigurations"]
    return {objects[c]["name"]: objects[c]["buildSettings"] for c in configs}
a, b = settings("Mangle"), settings("Mangle Direct")
for config in sorted(set(a) | set(b)):
    x, y = a.get(config, {}), b.get(config, {})
    for key in sorted(set(x) | set(y)):
        if key in EXPECTED or IOS(key):
            continue
        if x.get(key) != y.get(key):
            errors.append(f"{config}: {key} is {x.get(key)!r} in Mangle but {y.get(key)!r} in Mangle Direct.")
    if y.get("PRODUCT_NAME") != "Mangle":
        errors.append(f"{config}: Mangle Direct's PRODUCT_NAME must be Mangle, so it builds Mangle.app.")

if errors:
    print("Mangle and Mangle Direct have drifted apart. Make the same change to both:", *errors, sep="\n  ")
    sys.exit(1)
print("Mangle Direct matches Mangle, plus Sparkle's keys:", ", ".join(sorted(sparkle)))
PY
