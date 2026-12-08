#!/usr/bin/env bash
# Shared by deploy/whatif/teardown. Sourced, not run.
# Reads sandbox.local.json (gitignored) and refuses to continue unless the
# current `az` subscription is the one named there.

set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CONFIG="$ROOT/sandbox.local.json"
TEMPLATE="$ROOT/bicep/main.bicep"

# Flat JSON only: "key": "value" or "key": number. No jq/python needed.
cfg() {
  sed -n "s/.*\"$1\"[[:space:]]*:[[:space:]]*\"\{0,1\}\([^\",}]*\)\"\{0,1\}.*/\1/p" "$CONFIG" | head -n1 |
    tr -d '\r' | sed 's/[[:space:]]*$//'
}

if [ ! -f "$CONFIG" ]; then
  echo "Missing sandbox.local.json. Copy sandbox.local.example.json and fill it in." >&2
  exit 1
fi

WANT_SUB="$(cfg subscription)"
LOC="$(cfg location)";               LOC="${LOC:-eastus}"
RG="$(cfg resourceGroup)";           RG="${RG:-rg-sandbox}"
BUDGET="$(cfg budgetAmount)";        BUDGET="${BUDGET:-5}"
ALERT_EMAIL="$(cfg alertEmail)"
MY_IP="$(cfg myIp)"

if [ -z "$WANT_SUB" ]; then
  echo "sandbox.local.json has no \"subscription\" (name or ID)." >&2
  exit 1
fi

CUR_NAME="$(az account show --query name -o tsv 2>/dev/null | tr -d '\r')" || true
CUR_ID="$(az account show --query id -o tsv 2>/dev/null | tr -d '\r')" || true
if [ -z "$CUR_ID" ]; then
  echo "Not signed in. Run: az login" >&2
  exit 1
fi
if [ "$WANT_SUB" != "$CUR_NAME" ] && [ "$WANT_SUB" != "$CUR_ID" ]; then
  echo "REFUSING: current az subscription is \"$CUR_NAME\", sandbox.local.json says \"$WANT_SUB\"." >&2
  echo "Switch with: az account set --subscription \"$WANT_SUB\"" >&2
  exit 1
fi
echo "Subscription OK: $CUR_NAME"

# Parameters every deploy/what-if gets. EXTRA_PARAMS adds more, e.g.
#   EXTRA_PARAMS="enableSentinel=true policyEffect=Audit" ./scripts/deploy.sh
build_params() {
  PARAMS=(location="$LOC" resourceGroupName="$RG" budgetAmount="$BUDGET")
  [ -n "$ALERT_EMAIL" ] && PARAMS+=(budgetContactEmails="[\"$ALERT_EMAIL\"]")
  [ -n "$MY_IP" ] && PARAMS+=(allowedIpAddresses="[\"$MY_IP\"]")
  local me
  me="$(az ad signed-in-user show --query id -o tsv 2>/dev/null | tr -d '\r')" || true
  [ -n "$me" ] && PARAMS+=(deployerPrincipalId="$me")
  # A budget's start date can't move once created: reuse it on re-deploys.
  local start
  start="$(az consumption budget show --budget-name budget-sbx --query timePeriod.startDate -o tsv 2>/dev/null | tr -d '\r')" || true
  [ -n "$start" ] && PARAMS+=(budgetStartDate="${start%%T*}")
  if [ -n "${EXTRA_PARAMS:-}" ]; then
    # shellcheck disable=SC2206
    PARAMS+=($EXTRA_PARAMS)
  fi
  return 0
}
