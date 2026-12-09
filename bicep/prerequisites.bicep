targetScope = 'resourceGroup'

import { checkedNetworkName, checkedSearchName, checkedStorageName, checkedCosmosName, checkedResourceId } from 'modules-network-secured/deployment-functions.bicep'

@description('Select the actual VNet and data-service region. Confirm regional SKU, model and quota availability before deployment.')
@allowed([
  'australiaeast'
  'brazilsouth'
  'canadaeast'
  'eastus'
  'eastus2'
  'francecentral'
  'germanywestcentral'
  'italynorth'
  'japaneast'
  'koreacentral'
  'norwayeast'
  'polandcentral'
  'southafricanorth'
  'southcentralus'
  'southindia'
  'spaincentral'
  'swedencentral'
  'switzerlandnorth'
  'uaenorth'
  'uksouth'
  'westeurope'
  'westus'
  'westus3'
])
param location string
@description('Workload tag only; does not change resource names.')
@minLength(1)
@maxLength(6)
param workload string = 'ai'
@allowed(['dev', 'test', 'prod'])
param env string = 'prod'
@description('Additional policy tags. Workload, environment and region tags are enforced by the template.')
param tags object = {}
var resourceTags = union(tags, { workload: workload, environment: env, region: location })
var deploymentSuffix = uniqueString(resourceGroup().id, deployment().name)

@description('VNet name: 2-64 letters, digits, underscores, periods or hyphens. Start with a letter/digit; end with a letter/digit/underscore. Example: vnet-ai-demo. Required unless existingVnetResourceId is supplied.')
@maxLength(64)
param vnetName string = ''
@description('Legacy same-RG reuse switch. Prefer existingVnetResourceId for explicit cross-scope reuse.')
param useExistingVnet bool = false
param existingVnetResourceId string = ''
param vnetAddressPrefix string = '10.77.0.0/23'
@description('Agent subnet name: 1-80 letters, digits, underscores, periods or hyphens. Start with a letter/digit; end with a letter/digit/underscore. Keep the same name in both stages.')
@minLength(1)
@maxLength(80)
param agentSubnetName string = 'agent-subnet'
@description('Private endpoint subnet name: 1-80 letters, digits, underscores, periods or hyphens. Start with a letter/digit; end with a letter/digit/underscore. Keep the same name in both stages.')
@minLength(1)
@maxLength(80)
param peSubnetName string = 'pe-subnet'
param agentSubnetPrefix string = '10.77.0.0/24'
param peSubnetPrefix string = '10.77.1.0/26'
param firewallPrivateIp string = ''
@description('Route table name: 1-80 letters, digits, underscores, periods or hyphens. Start with a letter/digit; end with a letter/digit/underscore. Required only when firewallPrivateIp is supplied.')
@maxLength(80)
param routeTableName string = ''

@description('Search name: 2-60 lowercase letters, digits or hyphens. First two and last characters must be letters/digits; no consecutive hyphens, uppercase letters, underscores or spaces. Example: ai-search-demo. Must be globally available. Leave blank when aiSearchResourceId is supplied.')
@maxLength(60)
param aiSearchName string = ''
@description('Storage name: 3-24 lowercase letters or digits only; no uppercase letters, hyphens, underscores or spaces. Example: staidev123. Must be globally available. Leave blank when azureStorageAccountResourceId is supplied.')
@maxLength(24)
param azureStorageName string = ''
@description('Cosmos DB name: 3-44 lowercase letters, digits or hyphens; no uppercase letters, underscores or spaces. Example: cosmos-ai-demo. Must be globally available. Leave blank when azureCosmosDBAccountResourceId is supplied.')
@maxLength(44)
param cosmosDBName string = ''
@description('Optional full ARM IDs for BYO services. Existing services are referenced without modification.')
param aiSearchResourceId string = ''
param azureStorageAccountResourceId string = ''
param azureCosmosDBAccountResourceId string = ''
@minValue(1)
@maxValue(12)
param searchReplicaCount int = 3
@allowed([1, 2, 3, 4, 6, 12])
param searchPartitionCount int = 1
@allowed(['basic', 'standard', 'standard2', 'standard3', 'storage_optimized_l1', 'storage_optimized_l2'])
param searchSkuName string = 'standard'
param searchDisableLocalAuth bool = true
@allowed(['disabled', 'free', 'standard'])
param searchSemanticSearch string = 'disabled'
@allowed(['Standard_LRS', 'Standard_ZRS', 'Standard_GRS', 'Standard_RAGRS', 'Standard_GZRS', 'Standard_RAGZRS'])
param storageSkuName string = 'Standard_ZRS'
@description('Enable infrastructure encryption for new storage accounts. This setting cannot change after creation; retain the original value on reruns. Existing accounts supplied by resource ID are not modified.')
param storageRequireInfrastructureEncryption bool = true
param storageAllowSharedKeyAccess bool = false
@allowed([
  'None'
  'AzureServices'
  'Logging'
  'Metrics'
  'Logging, Metrics'
  'AzureServices, Logging'
  'AzureServices, Metrics'
  'AzureServices, Logging, Metrics'
])
param storageNetworkAclBypass string = 'None'
param cosmosZoneRedundant bool = false
param cosmosDisableLocalAuth bool = true
@minValue(60)
@maxValue(1440)
param cosmosBackupIntervalInMinutes int = 240
@minValue(8)
@maxValue(720)
param cosmosBackupRetentionInHours int = 24
@allowed(['Geo', 'Local', 'Zone'])
param cosmosBackupStorageRedundancy string = 'Geo'

@description('All required DNS zones must reside in this subscription. Empty resolves to the deployment subscription.')
param dnsZonesSubscriptionId string = ''
@description('RG for newly created DNS zones. It must already exist.')
param dnsZoneResourceGroupName string = resourceGroup().name
@description('Map of required zone FQDNs to full existing private DNS zone ARM IDs.')
param existingDnsZoneResourceIds object = {}
@description('Legacy FQDN-to-RG mapping. Full IDs take precedence but must agree with this mapping if both are supplied.')
param existingDnsZones object = {}
@description('DNS VNet link name: 1-80 letters, digits, underscores, periods or hyphens. Start with a letter/digit; end with a letter/digit/underscore. Example: ai-vnet-link. Keep the existing name on reruns.')
@minLength(1)
@maxLength(80)
param dnsZoneLinkName string
@description('Optional per-zone link names, keyed by zone FQDN. Each name follows the same rules as dnsZoneLinkName and takes precedence for that zone.')
param dnsZoneLinkNames object = {}
@description('Prepare Foundry DNS zones in Stage 1 as well as the three data zones.')
param includeAiDnsZones bool = false
var dnsZoneNames = concat(
  [
    'privatelink.search.windows.net'
    'privatelink.blob.${environment().suffixes.storage}'
    'privatelink.documents.azure.com'
  ],
  includeAiDnsZones
    ? [
        'privatelink.services.ai.azure.com'
        'privatelink.openai.azure.com'
        'privatelink.cognitiveservices.azure.com'
      ]
    : []
)
var dnsSubscription = empty(dnsZonesSubscriptionId) ? subscription().subscriptionId : dnsZonesSubscriptionId
var vnetId = checkedResourceId(existingVnetResourceId, 'Microsoft.Network/virtualNetworks')
var reuseVnet = useExistingVnet || !empty(vnetId)
var vnetParts = split(vnetId, '/')

module vnet 'modules-network-secured/network-agent-vnet.bicep' = {
  name: 'network-${deploymentSuffix}'
  params: {
    location: location
    vnetName: empty(vnetId) ? checkedNetworkName(vnetName, 'vnetName', 2, 64) : last(vnetParts)
    useExistingVnet: reuseVnet
    existingVnetSubscriptionId: empty(vnetId) ? subscription().subscriptionId : vnetParts[2]
    existingVnetResourceGroupName: empty(vnetId) ? resourceGroup().name : vnetParts[4]
    vnetAddressPrefix: vnetAddressPrefix
    agentSubnetName: agentSubnetName
    peSubnetName: peSubnetName
    agentSubnetPrefix: agentSubnetPrefix
    peSubnetPrefix: peSubnetPrefix
    firewallPrivateIp: firewallPrivateIp
    routeTableName: routeTableName
    tags: resourceTags
  }
}

module validateExistingResources 'modules-network-secured/validate-existing-resources.bicep' = {
  name: 'validate-data-${deploymentSuffix}'
  params: {
    aiSearchResourceId: aiSearchResourceId
    azureStorageAccountResourceId: azureStorageAccountResourceId
    azureCosmosDBAccountResourceId: azureCosmosDBAccountResourceId
  }
}

module data 'modules-network-secured/standard-dependent-resources.bicep' = {
  name: 'data-prerequisites-${deploymentSuffix}'
  params: {
    location: location
    aiSearchName: empty(aiSearchResourceId) ? checkedSearchName(aiSearchName) : aiSearchName
    azureStorageName: empty(azureStorageAccountResourceId) ? checkedStorageName(azureStorageName) : azureStorageName
    cosmosDBName: empty(azureCosmosDBAccountResourceId) ? checkedCosmosName(cosmosDBName) : cosmosDBName
    aiSearchResourceId: aiSearchResourceId
    azureStorageAccountResourceId: azureStorageAccountResourceId
    cosmosDBResourceId: azureCosmosDBAccountResourceId
    aiSearchExists: !empty(aiSearchResourceId)
    azureStorageExists: !empty(azureStorageAccountResourceId)
    cosmosDBExists: !empty(azureCosmosDBAccountResourceId)
    privateDefaults: true
    searchReplicaCount: searchReplicaCount
    searchPartitionCount: searchPartitionCount
    searchSkuName: searchSkuName
    searchDisableLocalAuth: searchDisableLocalAuth
    searchSemanticSearch: searchSemanticSearch
    sku: { name: storageSkuName }
    storageRequireInfrastructureEncryption: storageRequireInfrastructureEncryption
    storageAllowSharedKeyAccess: storageAllowSharedKeyAccess
    storageNetworkAclBypass: storageNetworkAclBypass
    cosmosZoneRedundant: cosmosZoneRedundant
    cosmosDisableLocalAuth: cosmosDisableLocalAuth
    cosmosBackupIntervalInMinutes: cosmosBackupIntervalInMinutes
    cosmosBackupRetentionInHours: cosmosBackupRetentionInHours
    cosmosBackupStorageRedundancy: cosmosBackupStorageRedundancy
    tags: resourceTags
  }
  dependsOn: [validateExistingResources]
}

module dns 'modules-network-secured/private-dns-zones.bicep' = {
  name: 'dns-prerequisites-${deploymentSuffix}'
  params: {
    zoneNames: dnsZoneNames
    vnetId: vnet.outputs.virtualNetworkId
    dnsZonesSubscriptionId: dnsSubscription
    dnsZoneResourceGroupName: dnsZoneResourceGroupName
    existingDnsZoneResourceIds: existingDnsZoneResourceIds
    existingDnsZones: existingDnsZones
    dnsZoneLinkName: dnsZoneLinkName
    dnsZoneLinkNames: dnsZoneLinkNames
    tags: resourceTags
  }
}

output existingVnetResourceId string = vnet.outputs.virtualNetworkId
output vnetAddressPrefix string = vnet.outputs.vnetAddressPrefix
output agentSubnetPrefix string = vnet.outputs.agentSubnetPrefix
output peSubnetPrefix string = vnet.outputs.peSubnetPrefix
output aiSearchResourceId string = data.outputs.aiSearchID
output azureStorageAccountResourceId string = data.outputs.azureStorageId
output azureCosmosDBAccountResourceId string = data.outputs.cosmosDBId
output dnsZonesSubscriptionId string = dnsSubscription
