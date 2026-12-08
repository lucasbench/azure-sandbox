// Built-in Azure Policy guardrails, assigned to the sandbox resource group
// only (so they disappear with it and never touch the rest of the subscription).
// Free. Policy takes up to ~30 minutes to start evaluating after assignment.

param location string
param tagName string

@allowed([ 'Deny', 'Audit' ])
param effect string

var builtIn = {
  allowedLocations: 'e56962a6-4747-49cd-b67b-bf8b01975c4c'
  requireTag: '871b6d14-10aa-478d-b590-94f262ecfa99'
  noPublicStorage: '4fa4b6c0-31ca-4c0d-b10d-24b96f62a751'
  secureTransfer: '404c3081-a854-4457-ae30-26a93ef643f9'
}

resource allowedLocations 'Microsoft.Authorization/policyAssignments@2024-04-01' = {
  name: 'sandbox-allowed-locations'
  properties: {
    displayName: 'sandbox: allowed locations'
    policyDefinitionId: tenantResourceId('Microsoft.Authorization/policyDefinitions', builtIn.allowedLocations)
    parameters: {
      listOfAllowedLocations: { value: [ location ] }
      effect: { value: effect }
    }
    nonComplianceMessages: [ { message: 'Sandbox resources must be in ${location}.' } ]
  }
}

// The built-in definition always denies; there is no Audit variant.
resource requireTag 'Microsoft.Authorization/policyAssignments@2024-04-01' = {
  name: 'sandbox-require-${tagName}-tag'
  properties: {
    displayName: 'sandbox: require the ${tagName} tag on resources'
    policyDefinitionId: tenantResourceId('Microsoft.Authorization/policyDefinitions', builtIn.requireTag)
    parameters: {
      tagName: { value: tagName }
    }
    // NICs are created by the platform for private endpoints, without tags.
    resourceSelectors: [
      {
        name: 'skip-platform-nics'
        selectors: [ { kind: 'resourceType', notIn: [ 'Microsoft.Network/networkInterfaces' ] } ]
      }
    ]
    nonComplianceMessages: [ { message: 'Add the ${tagName} tag (e.g. ${tagName}=sandbox).' } ]
  }
}

resource noPublicStorage 'Microsoft.Authorization/policyAssignments@2024-04-01' = {
  name: 'sandbox-no-public-storage'
  properties: {
    displayName: 'sandbox: storage accounts must not allow public (anonymous) blob access'
    policyDefinitionId: tenantResourceId('Microsoft.Authorization/policyDefinitions', builtIn.noPublicStorage)
    parameters: {
      effect: { value: effect }
    }
  }
}

resource secureTransfer 'Microsoft.Authorization/policyAssignments@2024-04-01' = {
  name: 'sandbox-storage-https-only'
  properties: {
    displayName: 'sandbox: storage accounts must require secure transfer (HTTPS)'
    policyDefinitionId: tenantResourceId('Microsoft.Authorization/policyDefinitions', builtIn.secureTransfer)
    parameters: {
      effect: { value: effect }
    }
  }
}
