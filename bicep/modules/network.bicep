// VNet with two subnets, each with its own NSG. Nothing is reachable from the
// internet: each NSG has an explicit deny for the Internet service tag on top
// of Azure's default DenyAllInBound. No public IPs anywhere in the baseline.

param location string
param prefix string
param tags object
param workspaceId string

var subnets = [
  { name: 'snet-workload', prefix: '10.20.1.0/24' }
  { name: 'snet-private-endpoints', prefix: '10.20.2.0/24' }
]

resource nsgs 'Microsoft.Network/networkSecurityGroups@2024-01-01' = [for s in subnets: {
  name: 'nsg-${prefix}-${s.name}'
  location: location
  tags: tags
  properties: {
    securityRules: [
      {
        name: 'Deny-Internet-Inbound'
        properties: {
          description: 'Explicit: nothing from the internet. Add narrower Allow rules above this one only when a project needs them.'
          priority: 4000
          direction: 'Inbound'
          access: 'Deny'
          protocol: '*'
          sourceAddressPrefix: 'Internet'
          sourcePortRange: '*'
          destinationAddressPrefix: '*'
          destinationPortRange: '*'
        }
      }
    ]
  }
}]

resource nsgDiag 'Microsoft.Insights/diagnosticSettings@2021-05-01-preview' = [for (s, i) in subnets: {
  name: 'to-law'
  scope: nsgs[i]
  properties: {
    workspaceId: workspaceId
    logs: [ { categoryGroup: 'allLogs', enabled: true } ]
  }
}]

resource vnet 'Microsoft.Network/virtualNetworks@2024-01-01' = {
  name: 'vnet-${prefix}'
  location: location
  tags: tags
  properties: {
    addressSpace: { addressPrefixes: [ '10.20.0.0/16' ] }
    subnets: [for (s, i) in subnets: {
      name: s.name
      properties: {
        addressPrefix: s.prefix
        networkSecurityGroup: { id: nsgs[i].id }
        defaultOutboundAccess: false          // no implicit outbound internet IP
        privateEndpointNetworkPolicies: 'Enabled'   // NSGs apply to private endpoints too
      }
    }]
  }
}

output vnetId string = vnet.id
output vnetName string = vnet.name
output workloadSubnetId string = vnet.properties.subnets[0].id
output privateEndpointSubnetId string = vnet.properties.subnets[1].id
