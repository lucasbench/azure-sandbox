// User-assigned managed identity for future workloads: no secrets to rotate.
// rbac.bicep gives it read-only data access (secrets user, blob reader).

param location string
param prefix string
param tags object

resource uami 'Microsoft.ManagedIdentity/userAssignedIdentities@2023-01-31' = {
  name: 'id-${prefix}-workload'
  location: location
  tags: tags
}

output id string = uami.id
output principalId string = uami.properties.principalId
output clientId string = uami.properties.clientId
