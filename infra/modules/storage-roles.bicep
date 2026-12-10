param accountName string
param principalId string
@allowed(['Storage Queue Data Contributor', 'Storage Account Contributor'])
param additionalRoles array

resource account 'Microsoft.Storage/storageAccounts@2025-06-01' existing = {
  name: accountName
}

var roles = {
  'Storage Blob Data Owner': 'b7e6dc6d-f1e8-4753-8033-0f276bb0955b'
  'Storage Table Data Contributor': '0a9a7e1f-b9d0-4cc4-a60d-0319b160aaa3'
  'Storage Queue Data Contributor': '974c5e8b-45b9-4653-ba55-5f855dd0fb88'
  'Storage Account Contributor': '17d1049b-9a84-46fb-8f53-869881c3d3ab'
}

var selectedRoles = union(['Storage Blob Data Owner', 'Storage Table Data Contributor'], additionalRoles)

resource assignments 'Microsoft.Authorization/roleAssignments@2022-04-01' = [
  for role in selectedRoles: {
    scope: account
    name: guid(account.id, principalId, roles[role])
    properties: {
      roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', roles[role])
      principalId: principalId
      principalType: 'ServicePrincipal'
    }
  }
]
