param name string
param location string
param useExisting bool
param skuName string
param requireInfrastructureEncryption bool
param deploymentPackageBlobPath string
param tags object

resource newAccount 'Microsoft.Storage/storageAccounts@2025-06-01' = if (!useExisting) {
  name: name
  location: location
  tags: tags
  kind: 'StorageV2'
  sku: {
    name: skuName
  }
  properties: {
    publicNetworkAccess: 'Disabled'
    allowBlobPublicAccess: false
    supportsHttpsTrafficOnly: true
    minimumTlsVersion: 'TLS1_2'
    allowSharedKeyAccess: false
    defaultToOAuthAuthentication: true
    encryption: {
      keySource: 'Microsoft.Storage'
      requireInfrastructureEncryption: requireInfrastructureEncryption
    }
    networkAcls: {
      bypass: 'None'
      defaultAction: 'Deny'
      ipRules: []
      virtualNetworkRules: []
    }
  }
}

resource account 'Microsoft.Storage/storageAccounts@2025-06-01' existing = {
  name: name
}

var existingAccountApproved = !useExisting
  ? true
  : account.kind == 'StorageV2' && account.properties.publicNetworkAccess == 'Disabled' && account.properties.allowBlobPublicAccess == false && account.properties.supportsHttpsTrafficOnly == true && account.properties.minimumTlsVersion == 'TLS1_2' && account.properties.allowSharedKeyAccess == false && (!requireInfrastructureEncryption || (account.properties.encryption.?requireInfrastructureEncryption ?? false))

resource packageContainer 'Microsoft.Storage/storageAccounts/blobServices/containers@2025-06-01' = {
  name: '${name}/default/${first(split(deploymentPackageBlobPath, '/'))}'
  properties: {
    publicAccess: existingAccountApproved
      ? 'None'
      : fail('Existing storage does not meet the required private Functions storage policy. No account configuration is changed.')
  }
  dependsOn: [newAccount]
}

output resourceId string = existingAccountApproved
  ? account.id
  : fail('Existing storage must be StorageV2, private-only, deny anonymous blobs, require HTTPS/TLS 1.2, disable shared key access, and meet the requested infrastructure-encryption policy. The template does not harden existing accounts.')
output accountName string = name
output deploymentPackageUrl string = '${account.properties.primaryEndpoints.blob}${deploymentPackageBlobPath}'
