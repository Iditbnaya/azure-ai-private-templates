// Adapted from microsoft-foundry/foundry-samples Template 15.
targetScope = 'resourceGroup'
import {
  checkedResourceName
  checkedResourceId
  checkedSearchName
  checkedStorageName
  checkedCosmosName
  checkedFoundryAccountName
  checkedProjectName
  checkedCapabilityHostName
  checkedNetworkName
} from 'modules-network-secured/deployment-functions.bicep'

@description('Select the same region as Stage 1. Confirm regional SKU, model and quota availability before deployment.')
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
@description('Exact name for the Foundry account: 2-64 letters, digits or hyphens; start and end with a letter/digit. No underscores, periods or spaces. Example: foundry-ai-demo. Also used for its globally available custom subdomain, not your personal Azure account.')
@minLength(2)
@maxLength(64)
param accountName string
@description('Exact name for the project: 2-64 letters, digits, underscores, periods or hyphens; start with a letter/digit. Example: agent-project. Unique within the Foundry account; retain it on reruns.')
@minLength(2)
@maxLength(64)
param projectName string

// Model deployment parameters
@description('Exact name for your model deployment, separate from the catalog Model Name. Recommended convention: lowercase letters, digits and hyphens, for example chat-prod. Azure validates deployment-specific restrictions.')
@minLength(1)
param modelDeploymentName string
@description('The name of the model you want to deploy')
param modelName string = 'gpt-4.1'
@description('The provider of your model')
param modelFormat string = 'OpenAI'
@description('The version of your model')
param modelVersion string = '2025-04-14'
@description('The sku of your model deployment')
param modelSkuName string = 'GlobalStandard'
@description('The tokens per minute (TPM) of your model deployment')
@minValue(1)
param modelCapacity int = 30

var uniqueSuffix = uniqueString(resourceGroup().id, deployment().name)
var resolvedAccountName = checkedFoundryAccountName(accountName)
var resolvedProjectName = checkedProjectName(projectName)

@description('This project will be a sub-resource of your account')
param projectDescription string = 'A project for the AI Foundry account with network secured deployed Agent'

@description('The display name of the project')
param displayName string = 'network secured agent project'

// Virtual Network parameters
@description('VNet name: 2-64 letters, digits, underscores, periods or hyphens. Start with a letter/digit; end with a letter/digit/underscore. Example: vnet-ai-demo. Leave blank when existingVnetResourceId is supplied.')
@maxLength(64)
param vnetName string = ''

@description('Agent subnet name: 1-80 letters, digits, underscores, periods or hyphens. Start with a letter/digit; end with a letter/digit/underscore. Match Stage 1.')
@minLength(1)
@maxLength(80)
param agentSubnetName string = 'agent-subnet'

@description('Private endpoint subnet name: 1-80 letters, digits, underscores, periods or hyphens. Start with a letter/digit; end with a letter/digit/underscore. Match Stage 1.')
@minLength(1)
@maxLength(80)
param peSubnetName string = 'pe-subnet'

// Existing resources
@description('Existing Virtual Network Resource ID')
param existingVnetResourceId string = ''

@description('Reviewed VNet address space, validated against the existing VNet when reusing one.')
param vnetAddressPrefix string = '10.77.0.0/23'

@description('Address prefix for the agent subnet')
param agentSubnetPrefix string = '10.77.0.0/24'

@description('Address prefix for the private endpoint subnet')
param peSubnetPrefix string = '10.77.1.0/26'

@description('The AI Search Service full ARM Resource ID (optional)')
param aiSearchResourceId string = ''
@description('The AI Storage Account full ARM Resource ID (optional)')
param azureStorageAccountResourceId string = ''
@description('The Cosmos DB Account full ARM Resource ID (optional)')
param azureCosmosDBAccountResourceId string = ''

@description('Subscription for all private DNS zones, new or reused. Empty uses the deployment subscription.')
param dnsZonesSubscriptionId string = ''
param dnsZoneResourceGroupName string = resourceGroup().name
param existingDnsZoneResourceIds object = {}
@description('DNS VNet link name: 1-80 letters, digits, underscores, periods or hyphens. Start with a letter/digit; end with a letter/digit/underscore. Example: ai-vnet-link. Match Stage 1.')
@minLength(1)
@maxLength(80)
param dnsZoneLinkName string
@description('Optional per-zone link names, keyed by zone FQDN. Each name follows the same rules as dnsZoneLinkName and takes precedence for that zone.')
param dnsZoneLinkNames object = {}

@description('Object mapping DNS zone names to their resource group')
param existingDnsZones object = {
  'privatelink.services.ai.azure.com': ''
  'privatelink.openai.azure.com': ''
  'privatelink.cognitiveservices.azure.com': ''
  'privatelink.search.windows.net': ''
  'privatelink.blob.${environment().suffixes.storage}': ''
  'privatelink.documents.azure.com': ''
}

@description('Zone Names for Validation of existing Private Dns Zones')
param dnsZoneNames array = [
  'privatelink.services.ai.azure.com'
  'privatelink.openai.azure.com'
  'privatelink.cognitiveservices.azure.com'
  'privatelink.search.windows.net'
  'privatelink.blob.${environment().suffixes.storage}'
  'privatelink.documents.azure.com'
]

@description('Existing firewall private IP. Empty creates no UDR; both subnets remain private.')
param firewallPrivateIp string = ''
@description('Route table name: 1-80 letters, digits, underscores, periods or hyphens. Start with a letter/digit; end with a letter/digit/underscore. Required only when firewallPrivateIp is supplied; match Stage 1.')
@maxLength(80)
param routeTableName string = ''

@description('Choose a name for the NEW Foundry (AI account) private endpoint created in Stage 2, such as pe-foundry. It connects to the Foundry account specified by Account Name, not a Stage 1 resource. Enter an endpoint name, not a service name or resource ID. Use 2-64 letters, digits, underscores, periods or hyphens; start with a letter/digit and end with a letter/digit/underscore. Keep this name on reruns.')
@minLength(2)
@maxLength(64)
param aiAccountPrivateEndpointName string
@description('Choose a name for the NEW Azure AI Search private endpoint created in Stage 2, such as pe-search. It connects to the configured Search service; do not copy its Stage 1 service name or resource ID here. Use 2-64 letters, digits, underscores, periods or hyphens; start with a letter/digit and end with a letter/digit/underscore. Keep this name on reruns.')
@minLength(2)
@maxLength(64)
param aiSearchPrivateEndpointName string
@description('Choose a name for the NEW Storage Blob private endpoint created in Stage 2, such as pe-storage. It connects to the configured storage account; do not copy its Stage 1 account name or resource ID here. Use 2-64 letters, digits, underscores, periods or hyphens; start with a letter/digit and end with a letter/digit/underscore. Keep this name on reruns.')
@minLength(2)
@maxLength(64)
param storagePrivateEndpointName string
@description('Choose a name for the NEW Cosmos DB private endpoint created in Stage 2, such as pe-cosmos. It connects to the configured Cosmos DB account (NoSQL/Sql); do not copy its Stage 1 account name or resource ID here. This is separate from the Foundry endpoint. Use 2-64 letters, digits, underscores, periods or hyphens; start with a letter/digit and end with a letter/digit/underscore. Keep this name on reruns.')
@minLength(2)
@maxLength(64)
param cosmosDBPrivateEndpointName string

@description('Search replicas. Three supports query and indexing availability; validate regional capacity and SKU limits.')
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

@description('Storage redundancy SKU. Verify regional support; geo-replication alone is not an application DR plan.')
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

@description('Enable Cosmos DB availability-zone redundancy only in a supported region. This template remains single-region.')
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

@description('Cosmos DB name: 3-44 lowercase letters, digits or hyphens; no uppercase letters, underscores or spaces. Example: cosmos-ai-demo. Must be globally available. Leave blank when azureCosmosDBAccountResourceId is supplied.')
@maxLength(44)
param cosmosDBName string = ''
@description('Search name: 2-60 lowercase letters, digits or hyphens. First two and last characters must be letters/digits; no consecutive hyphens, uppercase letters, underscores or spaces. Example: ai-search-demo. Must be globally available. Leave blank when aiSearchResourceId is supplied.')
@maxLength(60)
param aiSearchName string = ''
@description('Storage name: 3-24 lowercase letters or digits only; no uppercase letters, hyphens, underscores or spaces. Example: staidev123. Must be globally available. Leave blank when azureStorageAccountResourceId is supplied.')
@maxLength(24)
param azureStorageName string = ''

// Check if existing resources have been passed in
var storagePassedIn = azureStorageAccountResourceId != ''
var searchPassedIn = aiSearchResourceId != ''
var cosmosPassedIn = azureCosmosDBAccountResourceId != ''
var existingVnetPassedIn = existingVnetResourceId != ''

var acsParts = split(checkedResourceId(aiSearchResourceId, 'Microsoft.Search/searchServices'), '/')
var aiSearchServiceSubscriptionId = searchPassedIn ? acsParts[2] : subscription().subscriptionId
var aiSearchServiceResourceGroupName = searchPassedIn ? acsParts[4] : resourceGroup().name

var cosmosParts = split(checkedResourceId(azureCosmosDBAccountResourceId, 'Microsoft.DocumentDB/databaseAccounts'), '/')
var cosmosDBSubscriptionId = cosmosPassedIn ? cosmosParts[2] : subscription().subscriptionId
var cosmosDBResourceGroupName = cosmosPassedIn ? cosmosParts[4] : resourceGroup().name

var storageParts = split(checkedResourceId(azureStorageAccountResourceId, 'Microsoft.Storage/storageAccounts'), '/')
var azureStorageSubscriptionId = storagePassedIn ? storageParts[2] : subscription().subscriptionId
var azureStorageResourceGroupName = storagePassedIn ? storageParts[4] : resourceGroup().name

var vnetParts = split(checkedResourceId(existingVnetResourceId, 'Microsoft.Network/virtualNetworks'), '/')
var vnetSubscriptionId = existingVnetPassedIn ? vnetParts[2] : subscription().subscriptionId
var vnetResourceGroupName = existingVnetPassedIn ? vnetParts[4] : resourceGroup().name
var resolvedVnetName = existingVnetPassedIn ? last(vnetParts) : checkedNetworkName(vnetName, 'vnetName', 2, 64)

// Resolve DNS zones subscription ID
var resolvedDnsZonesSubscriptionId = empty(dnsZonesSubscriptionId)
  ? subscription().subscriptionId
  : dnsZonesSubscriptionId

@description('Capability host name: 1-255 letters, digits, underscores or hyphens; start with a letter/digit. No periods or spaces. Example: agent-host.')
@minLength(1)
@maxLength(255)
param projectCapHost string

// Create Virtual Network and Subnets
module vnet 'modules-network-secured/network-agent-vnet.bicep' = {
  name: 'vnet-${uniqueSuffix}-deployment'
  params: {
    location: location
    vnetName: resolvedVnetName
    useExistingVnet: existingVnetPassedIn
    existingVnetResourceGroupName: vnetResourceGroupName
    agentSubnetName: agentSubnetName
    peSubnetName: peSubnetName
    vnetAddressPrefix: vnetAddressPrefix
    agentSubnetPrefix: agentSubnetPrefix
    peSubnetPrefix: peSubnetPrefix
    existingVnetSubscriptionId: vnetSubscriptionId
    firewallPrivateIp: firewallPrivateIp
    routeTableName: routeTableName
    tags: resourceTags
  }
}

/*
  Create the AI Services account and model deployment
*/
module aiAccount 'modules-network-secured/ai-account-identity.bicep' = {
  name: 'account-${uniqueSuffix}-deployment'
  params: {
    accountName: resolvedAccountName
    location: location
    modelDeploymentName: checkedResourceName(modelDeploymentName, 'modelDeploymentName')
    modelName: modelName
    modelFormat: modelFormat
    modelVersion: modelVersion
    modelSkuName: modelSkuName
    modelCapacity: modelCapacity
    agentSubnetId: vnet.outputs.agentSubnetId
    tags: resourceTags
  }
}

/*
  Validate existing resources
*/
module validateExistingResources 'modules-network-secured/validate-existing-resources.bicep' = {
  name: 'validate-existing-resources-${uniqueSuffix}-deployment'
  params: {
    aiSearchResourceId: aiSearchResourceId
    azureStorageAccountResourceId: azureStorageAccountResourceId
    azureCosmosDBAccountResourceId: azureCosmosDBAccountResourceId
  }
}

// Create new agent dependent resources
module aiDependencies 'modules-network-secured/standard-dependent-resources.bicep' = {
  name: 'dependencies-${uniqueSuffix}-deployment'
  params: {
    location: location
    azureStorageName: storagePassedIn ? azureStorageName : checkedStorageName(azureStorageName)
    aiSearchName: searchPassedIn ? aiSearchName : checkedSearchName(aiSearchName)
    cosmosDBName: cosmosPassedIn ? cosmosDBName : checkedCosmosName(cosmosDBName)
    aiSearchResourceId: aiSearchResourceId
    aiSearchExists: searchPassedIn
    azureStorageAccountResourceId: azureStorageAccountResourceId
    azureStorageExists: storagePassedIn
    cosmosDBResourceId: azureCosmosDBAccountResourceId
    cosmosDBExists: cosmosPassedIn
    privateDefaults: true
    searchReplicaCount: searchReplicaCount
    searchPartitionCount: searchPartitionCount
    searchSkuName: searchSkuName
    searchDisableLocalAuth: searchDisableLocalAuth
    searchSemanticSearch: searchSemanticSearch
    sku: { name: storageSkuName }
    storageRequireInfrastructureEncryption: storageRequireInfrastructureEncryption
    cosmosZoneRedundant: cosmosZoneRedundant
    storageAllowSharedKeyAccess: storageAllowSharedKeyAccess
    storageNetworkAclBypass: storageNetworkAclBypass
    cosmosDisableLocalAuth: cosmosDisableLocalAuth
    cosmosBackupIntervalInMinutes: cosmosBackupIntervalInMinutes
    cosmosBackupRetentionInHours: cosmosBackupRetentionInHours
    cosmosBackupStorageRedundancy: cosmosBackupStorageRedundancy
    tags: resourceTags
  }
  dependsOn: [validateExistingResources]
}

// Private Endpoint and DNS Configuration
module privateEndpointAndDNS 'modules-network-secured/private-endpoint-and-dns.bicep' = {
  name: '${uniqueSuffix}-private-endpoint'
  params: {
    location: location
    aiAccountName: aiAccount.outputs.accountName
    aiSearchName: aiDependencies.outputs.aiSearchName
    storageName: aiDependencies.outputs.azureStorageName
    cosmosDBName: aiDependencies.outputs.cosmosDBName
    vnetName: vnet.outputs.virtualNetworkName
    peSubnetName: vnet.outputs.peSubnetName
    vnetResourceGroupName: vnet.outputs.virtualNetworkResourceGroup
    vnetSubscriptionId: vnet.outputs.virtualNetworkSubscriptionId
    cosmosDBSubscriptionId: cosmosDBSubscriptionId
    cosmosDBResourceGroupName: cosmosDBResourceGroupName
    aiSearchSubscriptionId: aiSearchServiceSubscriptionId
    aiSearchResourceGroupName: aiSearchServiceResourceGroupName
    storageAccountResourceGroupName: azureStorageResourceGroupName
    storageAccountSubscriptionId: azureStorageSubscriptionId
    existingDnsZones: existingDnsZones
    dnsZonesSubscriptionId: resolvedDnsZonesSubscriptionId
    dnsZoneResourceGroupName: dnsZoneResourceGroupName
    existingDnsZoneResourceIds: existingDnsZoneResourceIds
    dnsZoneLinkName: dnsZoneLinkName
    dnsZoneLinkNames: dnsZoneLinkNames
    dnsZoneNames: dnsZoneNames
    aiAccountPrivateEndpointName: checkedNetworkName(
      aiAccountPrivateEndpointName,
      'aiAccountPrivateEndpointName',
      2,
      64
    )
    aiSearchPrivateEndpointName: checkedNetworkName(aiSearchPrivateEndpointName, 'aiSearchPrivateEndpointName', 2, 64)
    storagePrivateEndpointName: checkedNetworkName(storagePrivateEndpointName, 'storagePrivateEndpointName', 2, 64)
    cosmosDBPrivateEndpointName: checkedNetworkName(cosmosDBPrivateEndpointName, 'cosmosDBPrivateEndpointName', 2, 64)
    tags: resourceTags
  }
}

/*
  Creates a new project (sub-resource of the AI Services account)
*/
module aiProject 'modules-network-secured/ai-project-identity.bicep' = {
  name: 'project-${uniqueSuffix}-deployment'
  params: {
    projectName: resolvedProjectName
    projectDescription: projectDescription
    displayName: displayName
    location: location
    aiSearchName: aiDependencies.outputs.aiSearchName
    aiSearchServiceResourceGroupName: aiDependencies.outputs.aiSearchServiceResourceGroupName
    aiSearchServiceSubscriptionId: aiDependencies.outputs.aiSearchServiceSubscriptionId
    cosmosDBName: aiDependencies.outputs.cosmosDBName
    cosmosDBSubscriptionId: aiDependencies.outputs.cosmosDBSubscriptionId
    cosmosDBResourceGroupName: aiDependencies.outputs.cosmosDBResourceGroupName
    azureStorageName: aiDependencies.outputs.azureStorageName
    azureStorageSubscriptionId: aiDependencies.outputs.azureStorageSubscriptionId
    azureStorageResourceGroupName: aiDependencies.outputs.azureStorageResourceGroupName
    accountName: aiAccount.outputs.accountName
    tags: resourceTags
  }
  dependsOn: [
    privateEndpointAndDNS
  ]
}

module formatProjectWorkspaceId 'modules-network-secured/format-project-workspace-id.bicep' = {
  name: 'format-project-workspace-id-${uniqueSuffix}-deployment'
  params: {
    projectWorkspaceId: aiProject.outputs.projectWorkspaceId
  }
}

/*
  Assigns the project SMI the storage blob data contributor role
*/
module storageAccountRoleAssignment 'modules-network-secured/azure-storage-account-role-assignment.bicep' = {
  name: 'storage-${uniqueSuffix}-deployment'
  scope: resourceGroup(azureStorageSubscriptionId, azureStorageResourceGroupName)
  params: {
    azureStorageName: aiDependencies.outputs.azureStorageName
    projectPrincipalId: aiProject.outputs.projectPrincipalId
  }
  dependsOn: [
    privateEndpointAndDNS
  ]
}

// The Cosmos DB Operator role must be assigned before the caphost is created
module cosmosAccountRoleAssignments 'modules-network-secured/cosmosdb-account-role-assignment.bicep' = {
  name: 'cosmos-account-ra-${uniqueSuffix}-deployment'
  scope: resourceGroup(cosmosDBSubscriptionId, cosmosDBResourceGroupName)
  params: {
    cosmosDBName: aiDependencies.outputs.cosmosDBName
    projectPrincipalId: aiProject.outputs.projectPrincipalId
  }
  dependsOn: [
    privateEndpointAndDNS
  ]
}

// AI Search role assignments
module aiSearchRoleAssignments 'modules-network-secured/ai-search-role-assignments.bicep' = {
  name: 'ai-search-ra-${uniqueSuffix}-deployment'
  scope: resourceGroup(aiSearchServiceSubscriptionId, aiSearchServiceResourceGroupName)
  params: {
    aiSearchName: aiDependencies.outputs.aiSearchName
    projectPrincipalId: aiProject.outputs.projectPrincipalId
  }
  dependsOn: [
    privateEndpointAndDNS
  ]
}

// Capability host for the project
module addProjectCapabilityHost 'modules-network-secured/add-project-capability-host.bicep' = {
  name: 'capabilityHost-configuration-${uniqueSuffix}-deployment'
  params: {
    accountName: aiAccount.outputs.accountName
    projectName: aiProject.outputs.projectName
    cosmosDBConnection: aiProject.outputs.cosmosDBConnection
    azureStorageConnection: aiProject.outputs.azureStorageConnection
    aiSearchConnection: aiProject.outputs.aiSearchConnection
    projectCapHost: checkedCapabilityHostName(projectCapHost)
  }
  dependsOn: [
    privateEndpointAndDNS
    cosmosAccountRoleAssignments
    storageAccountRoleAssignment
    aiSearchRoleAssignments
  ]
}

// Storage Blob Data Owner role (must be assigned after caphost)
module storageContainersRoleAssignment 'modules-network-secured/blob-storage-container-role-assignments.bicep' = {
  name: 'storage-containers-ra-${uniqueSuffix}-deployment'
  scope: resourceGroup(azureStorageSubscriptionId, azureStorageResourceGroupName)
  params: {
    aiProjectPrincipalId: aiProject.outputs.projectPrincipalId
    storageName: aiDependencies.outputs.azureStorageName
    workspaceId: formatProjectWorkspaceId.outputs.projectWorkspaceIdGuid
  }
  dependsOn: [
    addProjectCapabilityHost
  ]
}

// Cosmos Built-In Data Contributor role (must be assigned after caphost)
module cosmosContainerRoleAssignments 'modules-network-secured/cosmos-container-role-assignments.bicep' = {
  name: 'cosmos-containers-ra-${uniqueSuffix}-deployment'
  scope: resourceGroup(cosmosDBSubscriptionId, cosmosDBResourceGroupName)
  params: {
    cosmosAccountName: aiDependencies.outputs.cosmosDBName
    projectWorkspaceId: formatProjectWorkspaceId.outputs.projectWorkspaceIdGuid
    projectPrincipalId: aiProject.outputs.projectPrincipalId
  }

  dependsOn: [
    addProjectCapabilityHost
    storageContainersRoleAssignment
  ]
}

output existingVnetResourceId string = vnet.outputs.virtualNetworkId
output vnetAddressPrefix string = vnet.outputs.vnetAddressPrefix
output agentSubnetPrefix string = vnet.outputs.agentSubnetPrefix
output peSubnetPrefix string = vnet.outputs.peSubnetPrefix
output aiSearchResourceId string = aiDependencies.outputs.aiSearchID
output azureStorageAccountResourceId string = aiDependencies.outputs.azureStorageId
output azureCosmosDBAccountResourceId string = aiDependencies.outputs.cosmosDBId
output dnsZonesSubscriptionId string = resolvedDnsZonesSubscriptionId
