# asc-env.sh: sourced by Scripts/testflight.sh and Scripts/asc-builds.sh, from
# the repository root. It loads the App Store Connect API key with Admin
# access (cloud signing mints the distribution certificate, which an App
# Manager key may not do). The key is the team's, so one key serves every
# app. It is read from one of these files, never from the repository:
#
#   $SCAFFOLD_ASC_ENV
#   ~/.scaffold-asc.env
#   ~/.asc.env
#   ~/.<another app>-asc.env, the file another app's checkout set up
#   (~/.sundial-asc.env, ~/.dictophone-asc.env)
#
# The first of the first three that exists is used. Of the files of other
# apps, the first whose key can read this team's identifiers is used: a Mac
# can carry keys of several teams, and a key of another team, or one without
# access to Certificates, Identifiers & Profiles, fails in xcodebuild with
# "Authentication failed".
#
# The file exports ASC_KEY_ID, ASC_ISSUER_ID and ASC_KEY_PATH (the
# AuthKey_*.p8 file, kept outside the repository). Variables already set in
# the environment win.

ASC_API=https://api.appstoreconnect.apple.com/v1
ASC_TEAM=$(sed -n 's/^ *DEVELOPMENT_TEAM: *"\{0,1\}\([A-Z0-9]*\)"\{0,1\}$/\1/p' project.yml | head -1)

# An ES256 JSON Web Token for the App Store Connect API, valid for 15 minutes,
# from ASC_KEY_ID, ASC_ISSUER_ID and ASC_KEY_PATH. openssl signs in DER, a
# sequence of two integers; the token wants r and s as 32 bytes each.
asc_token() {
    local now header payload signature
    now=$(date +%s)
    header=$(printf '{"alg":"ES256","kid":"%s","typ":"JWT"}' "$ASC_KEY_ID" | openssl base64 -A | tr '+/' '-_' | tr -d '=')
    payload=$(printf '{"iss":"%s","iat":%d,"exp":%d,"aud":"appstoreconnect-v1"}' \
        "$ASC_ISSUER_ID" "$now" $((now + 900)) | openssl base64 -A | tr '+/' '-_' | tr -d '=')
    signature=$(printf '%s.%s' "$header" "$payload" | openssl dgst -sha256 -sign "$ASC_KEY_PATH" | python3 -I -c '
import base64, sys
der = sys.stdin.buffer.read()
r_len = der[3]
r = der[4:4 + r_len]
s = der[6 + r_len:6 + r_len + der[5 + r_len]]
raw = r[-32:].rjust(32, b"\0") + s[-32:].rjust(32, b"\0")
print(base64.urlsafe_b64encode(raw).decode().rstrip("="))')
    printf '%s.%s.%s' "$header" "$payload" "$signature"
}

# Whether the loaded key can sign this team's builds. Prints one word:
# "ok"; "team <id>" when the key belongs to another team, or reads no
# identifier at all; "refused" when
# Apple refuses the key for identifiers; "unknown" when the check could not
# run (no connection, no key file).
asc_key_verdict() {
    local body status
    [ -n "${ASC_KEY_ID:-}" ] && [ -n "${ASC_ISSUER_ID:-}" ] && [ -f "${ASC_KEY_PATH:-}" ] || { echo unknown; return; }
    body=$(mktemp)
    status=$(curl -sS -o "$body" -w '%{http_code}' -H "Authorization: Bearer $(asc_token 2>/dev/null)" \
        "$ASC_API/bundleIds?limit=1&fields%5BbundleIds%5D=seedId" 2>/dev/null) || status=000
    case "$status" in
        200) python3 -I -c '
import json, sys
data = json.load(open(sys.argv[1])).get("data", [])
team = data[0]["attributes"].get("seedId", "") if data else ""
print("ok" if team and (not sys.argv[2] or team == sys.argv[2]) else "team " + (team or "with no identifiers"))' "$body" "$ASC_TEAM" 2>/dev/null || echo unknown ;;
        401|403) echo refused ;;
        *) echo unknown ;;
    esac
    rm -f "$body"
}

if [ -z "${ASC_KEY_ID:-}" ]; then
    for candidate in "${SCAFFOLD_ASC_ENV:-}" "$HOME/.scaffold-asc.env" "$HOME/.asc.env"; do
        if [ -n "$candidate" ] && [ -f "$candidate" ]; then
            echo "==> Reading the App Store Connect key settings from $candidate" >&2
            # shellcheck disable=SC1090
            source "$candidate"
            break
        fi
    done
fi

if [ -z "${ASC_KEY_ID:-}" ]; then
    unchecked=""
    for candidate in "$HOME"/.*-asc.env; do
        [ -f "$candidate" ] || continue
        # shellcheck disable=SC1090
        verdict=$(source "$candidate"; asc_key_verdict)
        case "$verdict" in
            ok)
                echo "==> Reading the App Store Connect key settings from $candidate" >&2
                # shellcheck disable=SC1090
                source "$candidate"
                break ;;
            unknown) [ -n "$unchecked" ] || unchecked="$candidate" ;;
            team*) echo "    Skipping $candidate: its key belongs to ${verdict}, not team $ASC_TEAM." >&2 ;;
            refused) echo "    Skipping $candidate: Apple refuses its key for identifiers and profiles." >&2 ;;
        esac
    done
    if [ -z "${ASC_KEY_ID:-}" ] && [ -n "$unchecked" ]; then
        echo "==> Reading the App Store Connect key settings from $unchecked (the key could not be checked)" >&2
        # shellcheck disable=SC1090
        source "$unchecked"
    fi
fi

if [ -z "${ASC_KEY_ID:-}" ]; then
    echo "!!  No usable App Store Connect key settings found. Looked for ~/.scaffold-asc.env," >&2
    echo "    ~/.asc.env and ~/.*-asc.env. See the header of Scripts/asc-env.sh." >&2
    exit 1
fi
: "${ASC_ISSUER_ID:?set ASC_ISSUER_ID}"
: "${ASC_KEY_PATH:?set ASC_KEY_PATH to the AuthKey_*.p8 file}"

# xcodebuild demands an absolute path to the key.
ASC_KEY_PATH="$(cd "$(dirname "$ASC_KEY_PATH")" && pwd)/$(basename "$ASC_KEY_PATH")"
[ -f "$ASC_KEY_PATH" ] || { echo "!!  key not found at $ASC_KEY_PATH" >&2; exit 1; }
export ASC_KEY_ID ASC_ISSUER_ID ASC_KEY_PATH
