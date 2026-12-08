// CanNotDelete locks on the "critical" resources the ai-readiness scanner
// looks for (AZ-GV-05). Free. scripts/teardown.sh removes them before deleting.

param keyVaultName string
param vnetName string

resource kv 'Microsoft.KeyVault/vaults@2023-07-01' existing = {
  name: keyVaultName
}

resource vnet 'Microsoft.Network/virtualNetworks@2024-01-01' existing = {
  name: vnetName
}

resource kvLock 'Microsoft.Authorization/locks@2020-05-01' = {
  scope: kv
  name: 'sandbox-no-delete'
  properties: {
    level: 'CanNotDelete'
    notes: 'azure-sandbox baseline. teardown.sh removes this lock first.'
  }
}

resource vnetLock 'Microsoft.Authorization/locks@2020-05-01' = {
  scope: vnet
  name: 'sandbox-no-delete'
  properties: {
    level: 'CanNotDelete'
    notes: 'azure-sandbox baseline. teardown.sh removes this lock first.'
  }
}
