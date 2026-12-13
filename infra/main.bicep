targetScope = 'resourceGroup'

import { checkedResourceName, checkedStorageName, checkedResourceId } from '../bicep/modules-network-secured/deployment-functions.bicep'
import { subnetId, zoneId, checkedRuntimeVersion } from './modules/input-validation.bicep'

@description('Select the existing integration VNet region. Confirm Elastic Premium availability and quota for your subscription.')
@allowed([
  'australiaeast'
  'brazilsouth'
  'canadacentral'
  'canadaeast'
  'centralindia'
  'centralus'
  'eastasia'
  'eastus'
  'eastus2'
  'francecentral'
  'germanywestcentral'
  'israelcentral'
  'italynorth'
  'japaneast'
  'japanwest'
  'koreacentral'
  'northcentralus'
  'northeurope'
  'norwayeast'
  'polandcentral'
  'southafricanorth'
  'southcentralus'
  'southeastasia'
  'southindia'
  'spaincentral'
  'swedencentral'
  'switzerlandnorth'
  'uaenorth'
  'uksouth'
  'ukwest'
  'westeurope'
  'westus'
  'westus2'
  'westus3'
])
param location string
@minLength(2)
@maxLength(60)
param functionAppName string
@description('Enter the resource name for the new Elastic Premium plan. Choose its size in Hosting Plan SKU.')
@minLength(1)
param hostingPlanName string
@description('Select the size of the new Elastic Premium plan: EP1, EP2 or EP3.')
@allowed(['EP1', 'EP2', 'EP3'])
param hostingPlanSku string
@allowed(['Windows', 'Linux'])
param operatingSystem string
@allowed(['dotnet-isolated', 'node', 'python', 'java', 'powershell'])
param workerRuntime string
@description('Select the language version for Worker Runtime: .NET isolated 10.0/11.0; Node 22/24; Python 3.11-3.14 (Linux only); Java 8/11/17/21/25; PowerShell 7.6. The Functions host stays on v4.')
@allowed(['10.0', '11.0', '22', '24', '3.11', '3.12', '3.13', '3.14', '8', '11', '17', '21', '25', '7.6'])
param runtimeVersion string
@minValue(1)
param minimumInstances int
@minValue(1)
param maximumInstances int
param zoneRedundant bool
@description('Optional resource tags. Omit if none are required by your organization.')
param tags object = {}

@description('Full existing subnet ID, delegated to Microsoft.Web/serverFarms. This template does not modify the subnet.')
@minLength(1)
param integrationSubnetResourceId string
@description('Full separate existing subnet ID for private endpoints, in the hub or approved spoke.')
@minLength(1)
param privateEndpointSubnetResourceId string
@description('Existing RG for endpoints, in the endpoint VNet subscription. May differ from the application RG.')
@minLength(1)
param privateEndpointResourceGroupName string
@description('True routes application AND configuration egress through VNet integration. False still routes private content-share traffic through the VNet. No UDR/firewall is created.')
param routeAllOutboundTraffic bool
@description('True attaches endpoint DNS zone groups to existing central zones (updates their records). False leaves DNS record/zone-group provisioning to the platform team before app creation.')
param createPrivateDnsZoneGroups bool
@description('Use manual private-link requests where target approval belongs to another team. Complete approval in the preparation pass before creating the app.')
param manualPrivateEndpointApproval bool
@description('False performs storage/vault/network preparation only. Use this first when platform-managed DNS or endpoint approvals must be completed before the Function App can mount private storage.')
param deployFunctionApp bool
param privateDnsZoneResourceIds {
  functionApp: string
  keyVault: string
  blob: string
  file: string
  queue: string
  table: string
}
param privateEndpointNames {
  functionApp: string
  keyVault: string
  blob: string
  file: string
  queue: string
  table: string
}

@description('Full existing approved dedicated Functions storage ID, or empty to create a new account. Existing account configuration is not changed.')
param existingStorageAccountResourceId string = ''
@description('Required only when creating storage. Enter a globally unique name (3-24 lowercase letters or digits).')
param storageAccountName string = ''
@allowed(['Standard_LRS', 'Standard_ZRS', 'Standard_GRS', 'Standard_RAGRS', 'Standard_GZRS', 'Standard_RAGZRS'])
param storageSkuName string
@description('Creation-only setting for new storage; when true also requires reused storage to have infrastructure encryption already enabled.')
param storageRequireInfrastructureEncryption bool
@description('Azure Files share mounted by the Premium app for its code and content. Use a dedicated, stable share name even when reusing an account.')
@minLength(3)
@maxLength(63)
param contentShareName string
@description('Maximum size in GiB for that content share (1-5120); this is not the storage account capacity.')
@minValue(1)
@maxValue(5120)
param contentShareQuotaGiB int
@description('Optional additional roles for the actual bindings. Queue triggers/Durable need Queue Data Contributor; Blob triggers also need Storage Account Contributor. Base host roles are always assigned.')
@allowed(['Storage Queue Data Contributor', 'Storage Account Contributor'])
param additionalStorageRoles array = []
@minLength(3)
@maxLength(24)
param keyVaultName string
@allowed(['standard', 'premium'])
param keyVaultSkuName string
@minValue(7)
@maxValue(90)
param keyVaultSoftDeleteRetentionDays int
@description('Grant the Function system identity Key Vault Secrets User. No secrets are provisioned by this template.')
param grantKeyVaultSecretsUser bool

@description('ID of the Entra tenant trusted to issue tokens for this API.')
@minLength(36)
@maxLength(36)
param authenticationTenantId string
@description('Application (client) ID of the Function API registration, not the calling app or a client secret.')
@minLength(36)
@maxLength(36)
param authenticationClientId string
@description('Accepted access-token audience (aud) values that identify this API. Use the audience issued for your API registration.')
@minLength(1)
param allowedAudiences string[]
@description('Nonempty approved caller application/client IDs, including managed identity client IDs where appropriate. Not principal/object IDs.')
@minLength(1)
param allowedCallerApplicationIds string[]
@description('Existing workspace-based Application Insights ARM ID, or empty for no app telemetry configuration. Central AMPLS/private ingestion is a platform prerequisite, not created here.')
param existingApplicationInsightsResourceId string = ''

var integrationId = subnetId(integrationSubnetResourceId)
var endpointSubnetId = subnetId(privateEndpointSubnetResourceId)
var integrationParts = split(integrationId, '/')
var endpointParts = split(endpointSubnetId, '/')
var existingStorageId = checkedResourceId(existingStorageAccountResourceId, 'Microsoft.Storage/storageAccounts')
var storageParts = split(existingStorageId, '/')
var storageSubscription = empty(existingStorageId) ? subscription().subscriptionId : storageParts[2]
var storageResourceGroup = empty(existingStorageId) ? resourceGroup().name : storageParts[4]
var storageName = !empty(existingStorageId) ? storageParts[8] : (empty(storageAccountName)
  ? fail('Supply storageAccountName to create an account, or existingStorageAccountResourceId to reuse one.')
  : checkedStorageName(storageAccountName))
var storageServices = ['blob', 'file', 'queue', 'table']
var storageSuffix = environment().suffixes.storage
var deploymentSuffix = uniqueString(resourceGroup().id, functionAppName)
var endpointNames = length(union(map(items(privateEndpointNames), endpoint => toLower(endpoint.value)), [])) == 6 ? privateEndpointNames : fail('All six private endpoint names must be distinct.')
var zones = {
  functionApp: zoneId(privateDnsZoneResourceIds.functionApp, 'privatelink.azurewebsites.net')
  keyVault: zoneId(privateDnsZoneResourceIds.keyVault, 'privatelink.vaultcore.azure.net')
  blob: zoneId(privateDnsZoneResourceIds.blob, 'privatelink.blob.${storageSuffix}')
  file: zoneId(privateDnsZoneResourceIds.file, 'privatelink.file.${storageSuffix}')
  queue: zoneId(privateDnsZoneResourceIds.queue, 'privatelink.queue.${storageSuffix}')
  table: zoneId(privateDnsZoneResourceIds.table, 'privatelink.table.${storageSuffix}')
}

resource integrationVnet 'Microsoft.Network/virtualNetworks@2025-03-01' existing = {
  name: integrationParts[8]
  scope: resourceGroup(integrationParts[2], integrationParts[4])
}
resource integrationSubnet 'Microsoft.Network/virtualNetworks/subnets@2025-03-01' existing = {
  parent: integrationVnet
  name: integrationParts[10]
}
resource endpointVnet 'Microsoft.Network/virtualNetworks@2025-03-01' existing = {
  name: endpointParts[8]
  scope: resourceGroup(endpointParts[2], endpointParts[4])
}

var validatedIntegrationId = toLower(integrationId) != toLower(endpointSubnetId) && toLower(integrationVnet.location) == toLower(location) && contains(
    map(integrationSubnet.properties.delegations ?? [], delegation => delegation.properties.serviceName),
    'Microsoft.Web/serverFarms'
  )
  ? integrationId
  : fail('Use distinct integration/PE subnets. The integration VNet must match the app region and the integration subnet must already delegate to Microsoft.Web/serverFarms.')

module storage './modules/storage.bicep' = {
  name: 'function-storage-${deploymentSuffix}'
  scope: resourceGroup(storageSubscription, storageResourceGroup)
  params: {
    name: storageName
    location: location
    useExisting: !empty(existingStorageId)
    skuName: storageSkuName
    requireInfrastructureEncryption: storageRequireInfrastructureEncryption
    contentShareName: checkedResourceName(contentShareName, 'contentShareName')
    contentShareQuotaGiB: contentShareQuotaGiB
    tags: tags
  }
}

module storageEndpoints './modules/private-endpoint.bicep' = [
  for service in storageServices: {
    name: 'function-storage-pe-${service}-${deploymentSuffix}'
    scope: resourceGroup(endpointParts[2], privateEndpointResourceGroupName)
    params: {
      name: checkedResourceName(endpointNames[service], 'privateEndpointNames.${service}')
      location: endpointVnet.location
      subnetResourceId: endpointSubnetId
      targetResourceId: storage.outputs.resourceId
      groupId: service
      privateDnsZoneResourceId: zones[service]
      createDnsZoneGroup: createPrivateDnsZoneGroups
      manualApproval: manualPrivateEndpointApproval
      tags: tags
    }
  }
]

module vault './modules/key-vault.bicep' = {
  name: 'function-key-vault-${deploymentSuffix}'
  params: {
    name: checkedResourceName(keyVaultName, 'keyVaultName')
    location: location
    skuName: keyVaultSkuName
    softDeleteRetentionDays: keyVaultSoftDeleteRetentionDays
    tags: tags
  }
}
module vaultEndpoint './modules/private-endpoint.bicep' = {
  name: 'function-vault-pe-${deploymentSuffix}'
  scope: resourceGroup(endpointParts[2], privateEndpointResourceGroupName)
  params: {
    name: checkedResourceName(endpointNames.keyVault, 'privateEndpointNames.keyVault')
    location: endpointVnet.location
    subnetResourceId: endpointSubnetId
    targetResourceId: vault.outputs.resourceId
    groupId: 'vault'
    privateDnsZoneResourceId: zones.keyVault
    createDnsZoneGroup: createPrivateDnsZoneGroups
    manualApproval: manualPrivateEndpointApproval
    tags: tags
  }
}

module functionApp './modules/function-app.bicep' = if (deployFunctionApp) {
  name: 'private-function-app-${deploymentSuffix}'
  params: {
    name: checkedResourceName(functionAppName, 'functionAppName')
    location: location
    planName: checkedResourceName(hostingPlanName, 'hostingPlanName')
    planSkuName: hostingPlanSku
    operatingSystem: operatingSystem
    workerRuntime: workerRuntime
    runtimeVersion: checkedRuntimeVersion(operatingSystem, workerRuntime, runtimeVersion)
    minimumInstances: minimumInstances
    maximumInstances: maximumInstances
    zoneRedundant: zoneRedundant
    integrationSubnetResourceId: validatedIntegrationId
    routeAllOutboundTraffic: routeAllOutboundTraffic
    storageAccountResourceId: storage.outputs.resourceId
    contentShareName: contentShareName
    authenticationTenantId: authenticationTenantId
    authenticationClientId: authenticationClientId
    allowedAudiences: allowedAudiences
    allowedCallerApplicationIds: allowedCallerApplicationIds
    existingApplicationInsightsResourceId: checkedResourceId(
      existingApplicationInsightsResourceId,
      'Microsoft.Insights/components'
    )
    tags: tags
  }
  dependsOn: [storageEndpoints, vaultEndpoint]
}

module functionEndpoint './modules/private-endpoint.bicep' = if (deployFunctionApp) {
  name: 'function-app-pe-${deploymentSuffix}'
  scope: resourceGroup(endpointParts[2], privateEndpointResourceGroupName)
  params: {
    name: checkedResourceName(endpointNames.functionApp, 'privateEndpointNames.functionApp')
    location: endpointVnet.location
    subnetResourceId: endpointSubnetId
    targetResourceId: functionApp!.outputs.resourceId
    groupId: 'sites'
    privateDnsZoneResourceId: zones.functionApp
    createDnsZoneGroup: createPrivateDnsZoneGroups
    manualApproval: manualPrivateEndpointApproval
    tags: tags
  }
}
module storageRoles './modules/storage-roles.bicep' = if (deployFunctionApp) {
  name: 'function-storage-roles-${deploymentSuffix}'
  scope: resourceGroup(storageSubscription, storageResourceGroup)
  params: {
    accountName: storage.outputs.accountName
    principalId: functionApp!.outputs.principalId
    additionalRoles: additionalStorageRoles
  }
}

module vaultRole './modules/key-vault-role.bicep' = if (deployFunctionApp && grantKeyVaultSecretsUser) {
  name: 'function-vault-role-${deploymentSuffix}'
  params: {
    vaultName: keyVaultName
    principalId: functionApp!.outputs.principalId
  }
}

output functionAppResourceId string = deployFunctionApp ? functionApp!.outputs.resourceId : ''
output functionAppPrincipalId string = deployFunctionApp ? functionApp!.outputs.principalId : ''
output functionAppUrl string = deployFunctionApp ? 'https://${functionApp!.outputs.defaultHostname}' : ''
output keyVaultResourceId string = vault.outputs.resourceId
output keyVaultUri string = vault.outputs.vaultUri
output storageAccountResourceId string = storage.outputs.resourceId
output functionPrivateEndpointResourceId string = deployFunctionApp ? functionEndpoint!.outputs.resourceId : ''
output keyVaultPrivateEndpointResourceId string = vaultEndpoint.outputs.resourceId
output storagePrivateEndpointResourceIds array = [
  for (service, i) in storageServices: storageEndpoints[i].outputs.resourceId
]
output contentShareResourceId string = storage.outputs.contentShareId
