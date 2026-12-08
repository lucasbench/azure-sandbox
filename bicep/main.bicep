// azure-sandbox: a secure-by-default Azure baseline in ONE tagged resource group.
// Subscription scope because it also creates the resource group, the budget,
// the activity-log export and (optionally) Defender plans.
//
// Everything billable is an off-by-default parameter with its cost stated.
// Deploy with scripts/deploy.sh (what-if first), remove with scripts/teardown.sh.

targetScope = 'subscription'

// ---------------------------------------------------------------- core

@description('Region for every resource. The allowed-locations policy pins the group to it.')
param location string = 'eastus'

@description('Name of the one resource group this baseline lives in.')
param resourceGroupName string = 'rg-sandbox'

@description('Short prefix for resource names (lowercase letters/digits, 2-6 chars).')
@minLength(2)
@maxLength(6)
param prefix string = 'sbx'

@description('Tags on the group and every resource. teardown.sh finds the group by env=sandbox.')
param tags object = {
  env: 'sandbox'
  managedBy: 'azure-sandbox'
}

// ---------------------------------------------------------------- access

@description('Object ID of the person deploying (deploy.sh fills it from az ad signed-in-user). Gets Key Vault Administrator and Storage Blob Data Contributor on the sandbox data planes. Empty = no data-plane access for anyone but the managed identity.')
param deployerPrincipalId string = ''

@description('Public IPv4 addresses (no CIDR or /32) allowed through the Key Vault and storage firewalls. Empty (default) = public network access fully disabled.')
param allowedIpAddresses array = []

// ---------------------------------------------------------------- cost guard

@description('Monthly budget for the WHOLE subscription, in the billing currency. Free.')
param budgetAmount int = 5

@description('Budget start: first day of the current month (must be the 1st).')
param budgetStartDate string = utcNow('yyyy-MM-01')

@description('Extra e-mail addresses for budget alerts. Owners of the subscription are always notified. Keep addresses out of the repo: pass them from sandbox.local.json.')
param budgetContactEmails array = []

@description('Log Analytics retention in days. 31 is free; 90 keeps the ai-readiness AZ-LOG-02 check clean and costs about $0.10 per GB per month beyond day 31 (this baseline sends a few MB).')
@minValue(30)
@maxValue(730)
param logRetentionDays int = 90

@description('Daily ingestion cap for the workspace in GB. 0.1 GB/day caps ingestion at roughly $0.25/day.')
param logDailyCapGb string = '0.1'

// ---------------------------------------------------------------- hardening toggles (free)

@description('CanNotDelete locks on the Key Vault and VNet. Free. teardown.sh removes them first.')
param enableDeleteLocks bool = true

@description('Policy effect for allowed locations, public storage and secure transfer. Deny blocks, Audit only reports.')
@allowed([ 'Deny', 'Audit' ])
param policyEffect string = 'Deny'

@description('Key Vault purge protection. IRREVERSIBLE once on: the vault can then not be purged for 7 days and its name stays reserved. Off by default so teardown.sh can purge. Turning it on also clears the AZ-KV-02 finding.')
param enablePurgeProtection bool = false

// ---------------------------------------------------------------- billable, all OFF by default

@description('BILLABLE: Microsoft Sentinel on the workspace. ~$4-5 per GB analysed on top of Log Analytics after the 31-day free trial (10 GB/day). Clears AZ-LOG-01.')
param enableSentinel bool = false

@description('BILLABLE: private endpoints for Key Vault (vault) and storage (blob) + private DNS zones. ~$7.30/month per endpoint + ~$0.50/month per DNS zone, ~$16/month total.')
param enablePrivateEndpoints bool = false

@description('BILLABLE, SUBSCRIPTION-WIDE: Defender for Cloud plans to turn on, e.g. [\'KeyVaults\', \'StorageAccounts\']. KeyVaults ~$0.02 per 10k operations; StorageAccounts ~$10/account/month; Arm ~$4/month. NOT removed by teardown (it prints the command).')
param defenderPlans array = []

// ================================================================ resources

resource rg 'Microsoft.Resources/resourceGroups@2024-03-01' = {
  name: resourceGroupName
  location: location
  tags: tags
}

module monitoring 'modules/monitoring.bicep' = {
  scope: rg
  name: 'sandbox-monitoring'
  params: {
    location: location
    prefix: prefix
    tags: tags
    retentionDays: logRetentionDays
    dailyCapGb: logDailyCapGb
    enableSentinel: enableSentinel
  }
}

module identity 'modules/identity.bicep' = {
  scope: rg
  name: 'sandbox-identity'
  params: {
    location: location
    prefix: prefix
    tags: tags
  }
}

module network 'modules/network.bicep' = {
  scope: rg
  name: 'sandbox-network'
  params: {
    location: location
    prefix: prefix
    tags: tags
    workspaceId: monitoring.outputs.workspaceId
  }
}

module keyVault 'modules/keyvault.bicep' = {
  scope: rg
  name: 'sandbox-keyvault'
  params: {
    location: location
    prefix: prefix
    tags: tags
    workspaceId: monitoring.outputs.workspaceId
    allowedIpAddresses: allowedIpAddresses
    enablePurgeProtection: enablePurgeProtection
  }
}

module storage 'modules/storage.bicep' = {
  scope: rg
  name: 'sandbox-storage'
  params: {
    location: location
    prefix: prefix
    tags: tags
    workspaceId: monitoring.outputs.workspaceId
    allowedIpAddresses: allowedIpAddresses
  }
}

module rbac 'modules/rbac.bicep' = {
  scope: rg
  name: 'sandbox-rbac'
  params: {
    keyVaultName: keyVault.outputs.name
    storageAccountName: storage.outputs.name
    identityPrincipalId: identity.outputs.principalId
    deployerPrincipalId: deployerPrincipalId
  }
}

module policy 'modules/policy.bicep' = {
  scope: rg
  name: 'sandbox-policy'
  params: {
    location: location
    tagName: 'env'
    effect: policyEffect
  }
}

module locks 'modules/locks.bicep' = if (enableDeleteLocks) {
  scope: rg
  name: 'sandbox-locks'
  params: {
    keyVaultName: keyVault.outputs.name
    vnetName: network.outputs.vnetName
  }
}

module privateEndpoints 'modules/private-endpoints.bicep' = if (enablePrivateEndpoints) {
  scope: rg
  name: 'sandbox-private-endpoints'
  params: {
    location: location
    prefix: prefix
    tags: tags
    vnetId: network.outputs.vnetId
    subnetId: network.outputs.privateEndpointSubnetId
    keyVaultId: keyVault.outputs.id
    storageAccountId: storage.outputs.id
  }
}

// ---------------------------------------------------------------- subscription-level

// Activity log (who changed what in the subscription) -> workspace. Free.
// teardown.sh deletes this setting, because it outlives the resource group.
resource activityLog 'Microsoft.Insights/diagnosticSettings@2021-05-01-preview' = {
  name: 'sandbox-activity-to-law'
  properties: {
    workspaceId: monitoring.outputs.workspaceId
    logs: [for c in [ 'Administrative', 'Security', 'ServiceHealth', 'Alert', 'Recommendation', 'Policy', 'Autoscale', 'ResourceHealth' ]: {
      category: c
      enabled: true
    }]
  }
}

// Budget for the whole subscription. Free. Kept by teardown on purpose:
// it keeps watching for leftovers (Defender plans, soft-deleted resources).
resource budget 'Microsoft.Consumption/budgets@2023-11-01' = {
  name: 'budget-${prefix}'
  properties: {
    category: 'Cost'
    amount: budgetAmount
    timeGrain: 'Monthly'
    timePeriod: {
      startDate: budgetStartDate
    }
    notifications: {
      actual50: {
        enabled: true
        operator: 'GreaterThan'
        threshold: 50
        thresholdType: 'Actual'
        contactRoles: [ 'Owner' ]
        contactEmails: budgetContactEmails
      }
      actual100: {
        enabled: true
        operator: 'GreaterThan'
        threshold: 100
        thresholdType: 'Actual'
        contactRoles: [ 'Owner' ]
        contactEmails: budgetContactEmails
      }
      forecast100: {
        enabled: true
        operator: 'GreaterThan'
        threshold: 100
        thresholdType: 'Forecasted'
        contactRoles: [ 'Owner' ]
        contactEmails: budgetContactEmails
      }
    }
  }
}

// Defender plans are per subscription and must be written one at a time.
@batchSize(1)
resource defender 'Microsoft.Security/pricings@2024-01-01' = [for plan in defenderPlans: {
  name: plan
  properties: {
    pricingTier: 'Standard'
    subPlan: plan == 'StorageAccounts' ? 'DefenderForStorageV2' : null
  }
}]

// ---------------------------------------------------------------- outputs

output resourceGroupName string = rg.name
output workspaceName string = monitoring.outputs.workspaceName
output keyVaultName string = keyVault.outputs.name
output storageAccountName string = storage.outputs.name
output identityClientId string = identity.outputs.clientId
output vnetName string = network.outputs.vnetName
