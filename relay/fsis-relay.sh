#!/bin/bash
# One call to USDA FSIS's Recall API from this server's fixed address, pushed to the `data` branch of
# Deasus/fsis-relay as recalls.json (FSIS's answer, unchanged) and status.json (what happened).
#
# Why a relay: FSIS allows Recall API clients by one fixed IP address of the calling server, not by
# User-Agent (FSIS API Request Team, 2026-12-10). health-feeds runs on shared runners, so this server
# makes the call and the `fsis` feed reads the files it pushes.
#
# Run by fsis-relay.timer: at most once every 6 hours (four calls a day), the rate given to FSIS.
set -u
API="${FSIS_API:-https://www.fsis.usda.gov/fsis/api/recall/v/1}"     # overridable for local tests only
UA='health-feeds/1.0 (+https://github.com/Deasus/health-feeds)'
REPO="${RELAY_REPO:-git@github.com:Deasus/fsis-relay.git}"
RAW="${RELAY_RAW:-https://raw.githubusercontent.com/Deasus/fsis-relay/data}"
KEY="${HOME}/.ssh/id_ed25519"

W=$(mktemp -d) || exit 1
trap 'rm -rf "$W"' EXIT
cd "$W" || exit 1

when=$(date -u +%Y-%m-%dT%H:%M:%SZ)
code=$(curl -sS --max-time 120 -A "$UA" -H 'Accept: application/json' -o body -w '%{http_code}' "$API" 2>err) || true
[ -n "$code" ] || code=000
ip=$(curl -fsS --max-time 15 "${IP_ECHO:-https://checkip.amazonaws.com}" 2>/dev/null) || ip=''
ip=$(printf '%s' "$ip" | tr -d '[:space:]'); [ -n "$ip" ] || ip=unknown
curl -fsS --max-time 30 -o prev_status.json "$RAW/status.json" 2>/dev/null || echo '{}' > prev_status.json
last_ok=$(jq -r '.last_ok_at // empty' prev_status.json 2>/dev/null)

ref=''
if [ "$code" = 200 ] && jq -e 'type == "array" and length > 0' body >/dev/null 2>&1; then
  jq -c . body > recalls.json
  ok=true
  last_ok=$when
  status="ok, $(jq length recalls.json) records"
else
  ok=false
  # The last good answer stays: never replace FSIS's records with an error.
  curl -fsS --max-time 60 -o recalls.json "$RAW/recalls.json" 2>/dev/null || echo '[]' > recalls.json
  jq -e 'type == "array"' recalls.json >/dev/null 2>&1 || echo '[]' > recalls.json
  # Akamai's refusal page writes "Reference&#32;&#35;18&#46;…": FSIS's network team asks for that reference.
  ref=$(sed -e 's/&#32;/ /g; s/&#35;/#/g; s/&#46;/./g' body 2>/dev/null | grep -ao 'Reference #[0-9a-f.]*' | head -1)
  if [ "$code" = 000 ]; then
    status="no answer: $(head -c 160 err | tr -d '\n')"
  else
    status="HTTP $code${ref:+ ($ref)}"
  fi
fi

jq -n --arg t "$when" --arg s "$status" --arg ip "$ip" --argjson ok "$ok" --arg code "$code" --arg ref "$ref" \
      --arg last "$last_ok" --arg api "$API" --argjson n "$(jq length recalls.json)" \
  '{tried_at: $t, ok: $ok, http: ($code | tonumber? // 0), status: $s,
    error_reference: (if $ref == "" then null else $ref end), from_ip: $ip,
    last_ok_at: (if $last == "" then null else $last end), records_held: $n, api: $api,
    about: "One FSIS Recall API call from this relay'"'"'s fixed address, at most every 6 hours; recalls.json is FSIS'"'"'s last good answer, unchanged."}' \
  > status.json

git init -q -b data .
git add recalls.json status.json
git -c user.name='fsis-relay' -c user.email='fsis-relay@users.noreply.github.com' \
    commit -q -m "FSIS Recall API ${when}: ${status}"
GIT_SSH_COMMAND="ssh -i ${KEY} -o IdentitiesOnly=yes -o StrictHostKeyChecking=yes" git push -q -f "$REPO" data
echo "${when} ${status} from ${ip}"
