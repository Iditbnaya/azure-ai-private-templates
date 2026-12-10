param name string
param location string
param subnetResourceId string
param targetResourceId string
param groupId string
param privateDnsZoneResourceId string
param createDnsZoneGroup bool
param manualApproval bool
param tags object

var connection = {
  name: name
  properties: {
    privateLinkServiceId: targetResourceId
    groupIds: [groupId]
    requestMessage: 'Approve the private Functions infrastructure connection.'
  }
}

resource endpoint 'Microsoft.Network/privateEndpoints@2025-03-01' = {
  name: name
  location: location
  tags: tags
  properties: {
    subnet: {
      id: subnetResourceId
    }
    privateLinkServiceConnections: manualApproval ? [] : [connection]
    manualPrivateLinkServiceConnections: manualApproval ? [connection] : []
  }
}

resource dnsGroup 'Microsoft.Network/privateEndpoints/privateDnsZoneGroups@2025-03-01' = if (createDnsZoneGroup) {
  parent: endpoint
  name: 'default'
  properties: {
    privateDnsZoneConfigs: [
      {
        name: groupId
        properties: {
          privateDnsZoneId: privateDnsZoneResourceId
        }
      }
    ]
  }
}

output resourceId string = endpoint.id
