#!/usr/bin/env bash
# Delete the sandbox: only resource groups tagged env=sandbox AND
# managedBy=azure-sandbox (what main.bicep sets), after you type
# DELETE. Removes locks first, waits for the delete, offers to purge the
# soft-deleted Key Vault, removes the subscription activity-log setting, then
# lists what is left on purpose or by accident.
source "$(dirname "$0")/common.sh"

groups="$(az group list --query "[?tags.env=='sandbox' && tags.managedBy=='azure-sandbox'].name" -o tsv | tr -d '\r')"
if [ -z "$groups" ]; then
  echo "No resource groups tagged env=sandbox in \"$CUR_NAME\"."
else
  echo "About to DELETE these resource groups in \"$CUR_NAME\" (and everything in them):"
  for rg in $groups; do echo "  - $rg"; done
  read -r -p "Type DELETE to confirm: " c
  [ "$c" = "DELETE" ] || { echo "Aborted."; exit 1; }

  for rg in $groups; do
    for lid in $(az lock list -g "$rg" --query "[].id" -o tsv | tr -d '\r'); do
      echo "Removing lock $lid"
      az lock delete --ids "$lid"
    done
  done

  for rg in $groups; do
    echo "Deleting $rg (takes a few minutes)..."
    az group delete -n "$rg" --yes
  done
fi

# The activity-log export lives on the subscription, not in the group.
if az monitor diagnostic-settings subscription show --name sandbox-activity-to-law >/dev/null 2>&1; then
  echo "Removing subscription diagnostic setting sandbox-activity-to-law"
  az monitor diagnostic-settings subscription delete --name sandbox-activity-to-law --yes
fi

# Soft-deleted vaults from the sandbox keep their name reserved until purged.
deleted="$(az keyvault list-deleted --resource-type vault \
  --query "[?contains(properties.vaultId, '/resourceGroups/$RG/') || contains(properties.vaultId, '/resourcegroups/$RG/')].name" \
  -o tsv 2>/dev/null | tr -d '\r')" || true
for v in $deleted; do
  read -r -p "Purge soft-deleted vault $v permanently? (fails if purge protection was on) [y/N] " p
  if [ "$p" = "y" ]; then
    az keyvault purge --name "$v" || echo "  Could not purge $v (purge protection?). It expires on its own."
  fi
done

echo
echo "==> Left behind (check these):"
echo "-- Soft-deleted Key Vaults:"
az keyvault list-deleted --resource-type vault --query "[].{name:name, purgeDate:properties.scheduledPurgeDate}" -o table 2>/dev/null || true
echo "-- Defender plans still on (billable, subscription-wide):"
az security pricing list --query "value[?pricingTier=='Standard'].name" -o tsv 2>/dev/null || true
echo "   Turn one off: az security pricing create -n <Plan> --tier free"
echo "-- Budgets (kept on purpose; delete with az consumption budget delete --budget-name <name>):"
az consumption budget list --query "[].{name:name, amount:amount}" -o table 2>/dev/null || true
echo "-- Network Watcher (auto-created by Azure with the VNet, free):"
az group list --query "[?name=='NetworkWatcherRG'].name" -o tsv 2>/dev/null || true
echo "-- Any other env=sandbox groups still deleting:"
az group list --tag env=sandbox --query "[].{name:name, state:properties.provisioningState}" -o table
