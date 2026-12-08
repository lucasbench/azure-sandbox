#!/usr/bin/env bash
# Deploy (or re-deploy = reset) the sandbox baseline. What-if first, then asks.
# Re-running puts every secure setting back after you have "broken" it.
source "$(dirname "$0")/common.sh"

echo "==> Compiling"
az bicep build --file "$TEMPLATE" --stdout > /dev/null
echo "    OK"

build_params
echo "==> What-if in $LOC (nothing is deployed yet)"
az deployment sub what-if -l "$LOC" -f "$TEMPLATE" -p "${PARAMS[@]}"

read -r -p "Deploy this to \"$CUR_NAME\"? [y/N] " go
[ "$go" = "y" ] || { echo "Aborted."; exit 0; }

az deployment sub create -l "$LOC" -f "$TEMPLATE" -p "${PARAMS[@]}" \
  -n "sandbox-$(date +%Y%m%d-%H%M%S)" \
  --query "properties.outputs" -o jsonc

cat <<EOF

Done. Resource group: $RG (tag env=sandbox).
Remove everything with: ./scripts/teardown.sh
EOF
