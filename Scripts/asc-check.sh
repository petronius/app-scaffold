#!/bin/bash
# asc-check.sh: what the App Store Connect key can see of this app, printed
# before an archive so a signing failure has a named cause. xcodebuild reports
# every such cause as "Authentication failed" and a list of profile errors.
#
# It prints the key file in use, the teams of the identifiers the key reads,
# whether each App ID of project.yml is registered and with which
# capabilities, and whether the app record exists. It exits 1 when Apple
# answered and something the archive needs is missing, and 0 otherwise, also
# when Apple could not be reached.
set -euo pipefail
cd "$(dirname "$0")/.."

# shellcheck source=Scripts/asc-env.sh
source Scripts/asc-env.sh

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
TOKEN=$(asc_token)
# get <name> <url>: the answer in $WORK/<name>.json, its HTTP status printed.
get() {
    local status
    status=$(curl -sS -o "$WORK/$1.json" -w '%{http_code}' -H "Authorization: Bearer $TOKEN" "$2" 2>/dev/null) || status=000
    echo "$status"
}

IDS=$(sed -n 's/^ *PRODUCT_BUNDLE_IDENTIFIER: *//p' project.yml | tr -d "\"'" | tr '\n' ' ')
APP_BUNDLE=${IDS%% *}

echo "==> App Store Connect key $ASC_KEY_ID, team $ASC_TEAM in project.yml"
S_IDS=$(get ids "$ASC_API/bundleIds?limit=200&include=bundleIdCapabilities&fields%5BbundleIds%5D=identifier,seedId,bundleIdCapabilities&fields%5BbundleIdCapabilities%5D=capabilityType")
S_APPS=$(get apps "$ASC_API/apps?limit=200&fields%5Bapps%5D=bundleId,name")

python3 -I - "$WORK" "$S_IDS" "$S_APPS" "$ASC_TEAM" "$APP_BUNDLE" $IDS <<'PY'
import json, sys
work, s_ids, s_apps, team, app_bundle, *wanted = sys.argv[1:]
# The capabilities each App ID needs, as the API names them: a widget reads
# the App Group, and an app also syncs through iCloud and its pushes.
def needs(identifier):
    if identifier.endswith(".widget"):
        return {"APP_GROUPS"}
    return {"APP_GROUPS", "ICLOUD", "PUSH_NOTIFICATIONS"}
failed = False

def problem(text):
    global failed
    failed = True
    print("!!  " + text)

def reason(name):
    try:
        errors = json.load(open(f"{work}/{name}.json")).get("errors", [])
        return "; ".join(e.get("detail") or e.get("title", "") for e in errors)
    except Exception:
        return ""

if s_ids == "200":
    doc = json.load(open(f"{work}/ids.json"))
    caps = {i["id"]: i["attributes"]["capabilityType"] for i in doc.get("included", [])}
    rows = {}
    for b in doc["data"]:
        held = {caps.get(c["id"], "?") for c in b.get("relationships", {}).get("bundleIdCapabilities", {}).get("data", [])}
        rows[b["attributes"]["identifier"]] = (b["attributes"].get("seedId", ""), held)
    teams = sorted({t for t, _ in rows.values() if t})
    print(f"    The key reads {len(rows)} identifiers, of team(s): {', '.join(teams) or 'none'}")
    if teams and team not in teams:
        problem(f"The key belongs to another team than {team}. Use the settings file of this team's key (SCAFFOLD_ASC_ENV).")
    for identifier in wanted:
        if identifier not in rows:
            problem(f"App ID {identifier} is not registered (developer portal, Identifiers).")
            continue
        _, held = rows[identifier]
        print(f"    App ID {identifier}: {', '.join(sorted(held)) or 'no capabilities'}")
        missing = needs(identifier) - held
        if missing:
            problem(f"App ID {identifier} lacks {', '.join(sorted(missing))}. Turn it on in the developer portal and choose the group or the containers there.")
elif s_ids in ("401", "403"):
    problem(f"Apple refuses the key for identifiers (HTTP {s_ids}): {reason('ids')}")
else:
    print(f"    Identifiers could not be read (HTTP {s_ids}).")

if s_apps == "200":
    apps = {a["attributes"]["bundleId"]: a["attributes"].get("name", "") for a in json.load(open(f"{work}/apps.json"))["data"]}
    print(f"    The key sees {len(apps)} app records: {', '.join(sorted(apps)) or 'none'}")
    if app_bundle not in apps:
        problem(f"No app record for {app_bundle} is visible to this key. Create it in App Store Connect under the team of this key, with this bundle ID.")
elif s_apps in ("401", "403"):
    problem(f"Apple refuses the key for apps (HTTP {s_apps}): {reason('apps')}")
else:
    print(f"    App records could not be read (HTTP {s_apps}).")

sys.exit(1 if failed else 0)
PY
