// BILLABLE (off by default): private endpoints for Key Vault and blob storage,
// with private DNS zones linked to the VNet.
// Cost: ~$7.30/month per endpoint (+ data processed) and ~$0.50/month per zone,
// roughly $16/month total while deployed.

param location string
param prefix string
param tags object
param vnetId string
param subnetId string
param keyVaultId string
param storageAccountId string

var endpoints = [
  { name: 'kv', target: keyVaultId, group: 'vault', zone: 'privatelink.vaultcore.azure.net' }
  { name: 'blob', target: storageAccountId, group: 'blob', zone: 'privatelink.blob.${environment().suffixes.storage}' }
]

resource zones 'Microsoft.Network/privateDnsZones@2020-06-01' = [for e in endpoints: {
  name: e.zone
  location: 'global'
  tags: tags
}]

resource links 'Microsoft.Network/privateDnsZones/virtualNetworkLinks@2020-06-01' = [for (e, i) in endpoints: {
  parent: zones[i]
  name: 'link-${prefix}'
  location: 'global'
  tags: tags
  properties: {
    registrationEnabled: false
    virtualNetwork: { id: vnetId }
  }
}]

resource pes 'Microsoft.Network/privateEndpoints@2024-01-01' = [for e in endpoints: {
  name: 'pe-${prefix}-${e.name}'
  location: location
  tags: tags
  properties: {
    subnet: { id: subnetId }
    privateLinkServiceConnections: [
      {
        name: 'pls-${e.name}'
        properties: {
          privateLinkServiceId: e.target
          groupIds: [ e.group ]
        }
      }
    ]
  }
}]

resource dnsGroups 'Microsoft.Network/privateEndpoints/privateDnsZoneGroups@2024-01-01' = [for (e, i) in endpoints: {
  parent: pes[i]
  name: 'default'
  properties: {
    privateDnsZoneConfigs: [ { name: e.name, properties: { privateDnsZoneId: zones[i].id } } ]
  }
}]
