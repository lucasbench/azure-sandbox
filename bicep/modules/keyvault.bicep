// Key Vault: Azure RBAC data plane, default-deny network, soft delete,
// audit logs to the workspace. Purge protection is opt-in (see main.bicep).

param location string
param prefix string
param tags object
param workspaceId string
param allowedIpAddresses array
param enablePurgeProtection bool

resource kv 'Microsoft.KeyVault/vaults@2023-07-01' = {
  name: take('kv-${prefix}-${uniqueString(resourceGroup().id)}', 24)
  location: location
  tags: tags
  properties: {
    tenantId: subscription().tenantId
    sku: { family: 'A', name: 'standard' }
    enableRbacAuthorization: true         // no access policies
    enableSoftDelete: true
    softDeleteRetentionInDays: 7          // shortest window, so a purge-protected vault frees its name soonest
    enablePurgeProtection: enablePurgeProtection ? true : null   // the API rejects an explicit false
    enabledForDeployment: false
    enabledForTemplateDeployment: false
    enabledForDiskEncryption: false
    // Disabled unless you list your own IP; even then the firewall default is Deny.
    publicNetworkAccess: empty(allowedIpAddresses) ? 'Disabled' : 'Enabled'
    networkAcls: {
      defaultAction: 'Deny'
      bypass: 'AzureServices'
      ipRules: [for ip in allowedIpAddresses: { value: ip }]
      virtualNetworkRules: []
    }
  }
}

resource kvDiag 'Microsoft.Insights/diagnosticSettings@2021-05-01-preview' = {
  name: 'to-law'
  scope: kv
  properties: {
    workspaceId: workspaceId
    logs: [ { categoryGroup: 'audit', enabled: true } ]   // who read which secret
    metrics: [ { category: 'AllMetrics', enabled: true } ]
  }
}

output id string = kv.id
output name string = kv.name
