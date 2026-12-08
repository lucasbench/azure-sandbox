// Least-privilege data-plane roles, scoped to the one vault and one account.
//   managed identity -> Key Vault Secrets User, Storage Blob Data Reader (read only)
//   deployer (opt.)  -> Key Vault Administrator, Storage Blob Data Contributor

param keyVaultName string
param storageAccountName string
param identityPrincipalId string
param deployerPrincipalId string

var roles = {
  kvSecretsUser: '4633458b-17de-408a-b874-0445c86b69e6'
  kvAdministrator: '00482a5a-887f-4fb3-b363-3b7fe8e74483'
  blobReader: '2a2b9908-6ea1-4ae2-8e65-a410df84e7d1'
  blobContributor: 'ba92f5b4-2d11-453d-a403-e96b0029c9fe'
}

resource kv 'Microsoft.KeyVault/vaults@2023-07-01' existing = {
  name: keyVaultName
}

resource st 'Microsoft.Storage/storageAccounts@2023-05-01' existing = {
  name: storageAccountName
}

resource miKv 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  scope: kv
  name: guid(kv.id, identityPrincipalId, roles.kvSecretsUser)
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', roles.kvSecretsUser)
    principalId: identityPrincipalId
    principalType: 'ServicePrincipal'
  }
}

resource miBlob 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  scope: st
  name: guid(st.id, identityPrincipalId, roles.blobReader)
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', roles.blobReader)
    principalId: identityPrincipalId
    principalType: 'ServicePrincipal'
  }
}

resource meKv 'Microsoft.Authorization/roleAssignments@2022-04-01' = if (!empty(deployerPrincipalId)) {
  scope: kv
  name: guid(kv.id, deployerPrincipalId, roles.kvAdministrator)
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', roles.kvAdministrator)
    principalId: deployerPrincipalId
    principalType: 'User'
  }
}

resource meBlob 'Microsoft.Authorization/roleAssignments@2022-04-01' = if (!empty(deployerPrincipalId)) {
  scope: st
  name: guid(st.id, deployerPrincipalId, roles.blobContributor)
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', roles.blobContributor)
    principalId: deployerPrincipalId
    principalType: 'User'
  }
}
