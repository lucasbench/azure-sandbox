// Log Analytics workspace: the one place every log in the sandbox goes.
// Optional Microsoft Sentinel on top (billable, off by default).

param location string
param prefix string
param tags object
param retentionDays int
param dailyCapGb string
param enableSentinel bool

resource law 'Microsoft.OperationalInsights/workspaces@2023-09-01' = {
  name: 'law-${prefix}-${uniqueString(resourceGroup().id)}'
  location: location
  tags: tags
  properties: {
    sku: { name: 'PerGB2018' }
    retentionInDays: retentionDays
    workspaceCapping: { dailyQuotaGb: json(dailyCapGb) }   // cost guard
    features: {
      disableLocalAuth: true                 // Entra ID only, no shared workspace keys
      enableLogAccessUsingOnlyResourcePermissions: true
    }
    publicNetworkAccessForIngestion: 'Enabled'
    publicNetworkAccessForQuery: 'Enabled'   // portal queries; access is still RBAC-gated
  }
}

// BILLABLE when on: Sentinel charges per GB analysed after the free trial.
resource sentinel 'Microsoft.SecurityInsights/onboardingStates@2024-03-01' = if (enableSentinel) {
  scope: law
  name: 'default'
  properties: {}
}

output workspaceId string = law.id
output workspaceName string = law.name
