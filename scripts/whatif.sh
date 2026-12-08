#!/usr/bin/env bash
# Show what a deploy WOULD change. Changes nothing.
source "$(dirname "$0")/common.sh"

echo "==> Compiling"
az bicep build --file "$TEMPLATE" --stdout > /dev/null
echo "    OK"

build_params
echo "==> What-if in $LOC (nothing is deployed)"
az deployment sub what-if -l "$LOC" -f "$TEMPLATE" -p "${PARAMS[@]}"
