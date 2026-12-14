targetScope = 'resourceGroup'

import { checkedResourceName, checkedStorageName, checkedResourceId } from '../bicep/modules-network-secured/deployment-functions.bicep'
import { subnetId, zoneId, checkedRuntimeVersion, checkedPackageBlobPath } from './modules/input-validation.bicep'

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
@description('True routes application AND configuration egress through VNet integration. No UDR/firewall is created. Verify private Blob package retrieval and host storage connectivity before using the app.')
param routeAllOutboundTraffic bool
@description('Yes: link the private endpoints to the existing DNS zones supplied below, so Azure maintains their records. No: your network team or Azure Policy manages these records. Private DNS must work either way.')
param createPrivateDnsZoneGroups bool
@description('Use manual private-link requests where target approval belongs to another team. Complete approval in the preparation pass before creating the app.')
param manualPrivateEndpointApproval bool
@description('False prepares storage, the private package container, vault and endpoints only. Upload the ready-to-run ZIP package and complete DNS/approvals before creating the Function App.')
param deployFunctionApp bool
@description('Enter a JSON array of storage services whose private endpoints this template manages, for example ["blob", "queue", "table"], ["table"], or []. Only blob, queue and table are supported. Omit a service only when its approved endpoint and private DNS for the selected account already work from the Function VNet. Skipped endpoints and DNS are not changed or validated.')
param storagePrivateEndpointServices string[] = ['blob', 'queue', 'table']
@description('Full existing private DNS zone IDs. functionApp and keyVault are required; blob, queue and table are required only when selected in storagePrivateEndpointServices.')
param privateDnsZoneResourceIds {
  functionApp: string
  keyVault: string
  blob: string?
  queue: string?
  table: string?
}
@description('Names for endpoints managed by this template. functionApp and keyVault are required; supply storage names only for selected storagePrivateEndpointServices. Do not reuse the name of an endpoint connected to a different resource.')
param privateEndpointNames {
  functionApp: string
  keyVault: string
  blob: string?
  queue: string?
  table: string?
}

@description('Optional. Leave blank to create a new storage account. To reuse an approved account, enter its full resource ID; its settings are not changed.')
param existingStorageAccountResourceId string = ''
@description('Required only when creating storage. Enter a globally unique name (3-24 lowercase letters or digits).')
param storageAccountName string = ''
@description('Required only when creating storage. Leave blank when reusing an account; its existing SKU is kept.')
@allowed(['', 'Standard_LRS', 'Standard_ZRS', 'Standard_GRS', 'Standard_RAGRS', 'Standard_GZRS', 'Standard_RAGZRS'])
param storageSkuName string = ''
@description('Adds a second encryption layer to new storage (recommended: true). It cannot be changed after creation. When true, a reused account must already have it enabled.')
param storageRequireInfrastructureEncryption bool
@description('Private Blob path for the ready-to-run ZIP in the selected storage account, for example function-packages/app.zip. The template creates the private container, not the package. Use URL-safe letters, digits, hyphens, underscores, dots and slashes; no URL or SAS token. Upload the package before app use.')
@minLength(1)
param deploymentPackageBlobPath string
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

@description('Optional. Leave blank for no Application Insights telemetry. To enable it, enter the resource ID of an existing workspace-based component with public ingestion/query disabled and private access through AMPLS.')
param existingApplicationInsightsResourceId string = ''

var integrationId = subnetId(integrationSubnetResourceId)
var endpointSubnetId = subnetId(privateEndpointSubnetResourceId)
var integrationParts = split(integrationId, '/')
var endpointParts = split(endpointSubnetId, '/')
var vnetResourceIds = union(
  [toLower(join(take(integrationParts, 9), '/'))],
  [toLower(join(take(endpointParts, 9), '/'))]
)
var existingStorageId = checkedResourceId(existingStorageAccountResourceId, 'Microsoft.Storage/storageAccounts')
var storageParts = split(existingStorageId, '/')
var storageSubscription = empty(existingStorageId) ? subscription().subscriptionId : storageParts[2]
var storageResourceGroup = empty(existingStorageId) ? resourceGroup().name : storageParts[4]
var storageName = !empty(existingStorageId) ? storageParts[8] : (empty(storageAccountName)
  ? fail('Supply storageAccountName to create an account, or existingStorageAccountResourceId to reuse one.')
  : checkedStorageName(storageAccountName))
var storageSku = !empty(existingStorageId) ? '' : (empty(storageSkuName)
  ? fail('Select storageSkuName to create a new storage account, or supply existingStorageAccountResourceId to reuse one.')
  : storageSkuName)
var packageBlobPath = checkedPackageBlobPath(deploymentPackageBlobPath)
var storageServices = empty(filter(storagePrivateEndpointServices, service => !contains(['blob', 'queue', 'table'], service)))
  ? (length(union(storagePrivateEndpointServices, [])) == length(storagePrivateEndpointServices)
      ? storagePrivateEndpointServices
      : fail('storagePrivateEndpointServices must not contain duplicate services.'))
  : fail('storagePrivateEndpointServices supports only blob, queue and table. Enter a JSON array such as ["table"] or [].')
var storageSuffix = environment().suffixes.storage
var deploymentSuffix = uniqueString(resourceGroup().id, functionAppName)
var selectedEndpointNames = map(concat(['functionApp', 'keyVault'], storageServices), service => toLower(checkedResourceName(privateEndpointNames[?service] ?? '', 'privateEndpointNames.${service}')))
var endpointNames = length(union(selectedEndpointNames, [])) == length(selectedEndpointNames)
  ? privateEndpointNames
  : fail('Private endpoint names for selected services must be distinct.')
var zones = {
  functionApp: zoneId(privateDnsZoneResourceIds.functionApp, 'privatelink.azurewebsites.net')
  keyVault: zoneId(privateDnsZoneResourceIds.keyVault, 'privatelink.vaultcore.azure.net')
  blob: contains(storageServices, 'blob') ? zoneId(privateDnsZoneResourceIds.?blob ?? '', 'privatelink.blob.${storageSuffix}') : ''
  queue: contains(storageServices, 'queue') ? zoneId(privateDnsZoneResourceIds.?queue ?? '', 'privatelink.queue.${storageSuffix}') : ''
  table: contains(storageServices, 'table') ? zoneId(privateDnsZoneResourceIds.?table ?? '', 'privatelink.table.${storageSuffix}') : ''
}

resource vnets 'Microsoft.Network/virtualNetworks@2025-03-01' existing = [
  for vnetResourceId in vnetResourceIds: {
    name: split(vnetResourceId, '/')[8]
    scope: resourceGroup(split(vnetResourceId, '/')[2], split(vnetResourceId, '/')[4])
  }
]
resource integrationSubnet 'Microsoft.Network/virtualNetworks/subnets@2025-03-01' existing = {
  parent: vnets[0]
  name: integrationParts[10]
}

var endpointLocation = vnets[length(vnetResourceIds) - 1].location
var validatedIntegrationId = toLower(integrationId) != toLower(endpointSubnetId) && toLower(vnets[0].location) == toLower(location) && contains(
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
    skuName: storageSku
    requireInfrastructureEncryption: storageRequireInfrastructureEncryption
    deploymentPackageBlobPath: packageBlobPath
    tags: tags
  }
}

module storageEndpoints './modules/private-endpoint.bicep' = [
  for service in storageServices: {
    name: 'function-storage-pe-${service}-${deploymentSuffix}'
    scope: resourceGroup(endpointParts[2], privateEndpointResourceGroupName)
    params: {
      name: checkedResourceName(endpointNames[?service] ?? '', 'privateEndpointNames.${service}')
      location: endpointLocation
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
    location: endpointLocation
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
    deploymentPackageUrl: storage.outputs.deploymentPackageUrl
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
    location: endpointLocation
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
output deploymentPackageUrl string = storage.outputs.deploymentPackageUrl
