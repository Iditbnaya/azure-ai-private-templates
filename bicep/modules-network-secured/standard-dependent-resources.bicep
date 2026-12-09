// Creates Azure dependent resources for Azure AI Agent Service standard agent setup
import { checkedSearchName, checkedStorageName, checkedCosmosName, checkedResourceId } from 'deployment-functions.bicep'

@description('Azure region of the deployment')
param location string

@description('The name of the AI Search resource')
param aiSearchName string

@description('Name of the storage account')
param azureStorageName string

@description('Name of the new Cosmos DB account')
param cosmosDBName string

@description('The AI Search Service full ARM Resource ID. This is an optional field, and if not provided, the resource will be created.')
param aiSearchResourceId string

@description('The AI Storage Account full ARM Resource ID. This is an optional field, and if not provided, the resource will be created.')
param azureStorageAccountResourceId string

@description('The Cosmos DB Account full ARM Resource ID. This is an optional field, and if not provided, the resource will be created.')
param cosmosDBResourceId string

param aiSearchExists bool
param azureStorageExists bool
param cosmosDBExists bool

@description('Require Entra authentication and disable trusted-service bypass for prerequisites-only deployments.')
param privateDefaults bool = true

param tags object = {}
param searchDisableLocalAuth bool = privateDefaults
@allowed(['disabled', 'free', 'standard'])
param searchSemanticSearch string = 'disabled'
@description('Creation-only infrastructure encryption setting. Preserve the original value on reruns; reused storage accounts are not modified.')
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
param storageNetworkAclBypass string = privateDefaults ? 'None' : 'AzureServices'
param cosmosDisableLocalAuth bool = true
@minValue(60)
@maxValue(1440)
param cosmosBackupIntervalInMinutes int = 240
@minValue(8)
@maxValue(720)
param cosmosBackupRetentionInHours int = 24
@allowed(['Geo', 'Local', 'Zone'])
param cosmosBackupStorageRedundancy string = 'Geo'

@minValue(1)
@maxValue(12)
param searchReplicaCount int = 3

@allowed([1, 2, 3, 4, 6, 12])
param searchPartitionCount int = 1

@allowed(['basic', 'standard', 'standard2', 'standard3', 'storage_optimized_l1', 'storage_optimized_l2'])
param searchSkuName string = 'standard'

@description('Zone redundancy must be supported in the selected region. Single-region Cosmos DB is not multi-region DR.')
param cosmosZoneRedundant bool = false

var cosmosParts = split(checkedResourceId(cosmosDBResourceId, 'Microsoft.DocumentDB/databaseAccounts'), '/')

resource existingCosmosDB 'Microsoft.DocumentDB/databaseAccounts@2024-11-15' existing = if (cosmosDBExists) {
  name: cosmosParts[8]
  scope: resourceGroup(cosmosParts[2], cosmosParts[4])
}

// CosmosDB creation
resource cosmosDB 'Microsoft.DocumentDB/databaseAccounts@2024-11-15' = if (!cosmosDBExists) {
  name: cosmosDBExists ? cosmosParts[8] : checkedCosmosName(cosmosDBName)
  location: location
  tags: tags
  kind: 'GlobalDocumentDB'
  properties: {
    consistencyPolicy: {
      defaultConsistencyLevel: 'Session'
    }
    disableLocalAuth: cosmosDisableLocalAuth
    minimalTlsVersion: 'Tls12'
    networkAclBypass: 'None'
    networkAclBypassResourceIds: []
    ipRules: []
    backupPolicy: {
      type: 'Periodic'
      periodicModeProperties: {
        backupIntervalInMinutes: cosmosBackupRetentionInHours * 60 >= cosmosBackupIntervalInMinutes * 2
          ? cosmosBackupIntervalInMinutes
          : fail('Cosmos backup retention must cover at least two backup intervals.')
        backupRetentionIntervalInHours: cosmosBackupRetentionInHours
        backupStorageRedundancy: cosmosBackupStorageRedundancy
      }
    }
    enableAutomaticFailover: false
    enableMultipleWriteLocations: false
    publicNetworkAccess: 'Disabled'
    enableFreeTier: false
    locations: [
      {
        locationName: location
        failoverPriority: 0
        isZoneRedundant: cosmosZoneRedundant
      }
    ]
    databaseAccountOfferType: 'Standard'
  }
}

var acsParts = split(checkedResourceId(aiSearchResourceId, 'Microsoft.Search/searchServices'), '/')

resource existingSearchService 'Microsoft.Search/searchServices@2024-06-01-preview' existing = if (aiSearchExists) {
  name: acsParts[8]
  scope: resourceGroup(acsParts[2], acsParts[4])
}

// AI Search creation
resource aiSearch 'Microsoft.Search/searchServices@2024-06-01-preview' = if (!aiSearchExists) {
  name: aiSearchExists ? acsParts[8] : checkedSearchName(aiSearchName)
  location: location
  tags: tags
  identity: {
    type: 'SystemAssigned'
  }
  properties: {
    disableLocalAuth: searchDisableLocalAuth
    authOptions: searchDisableLocalAuth ? null : { aadOrApiKey: { aadAuthFailureMode: 'http401WithBearerChallenge' } }
    encryptionWithCmk: {
      enforcement: 'Unspecified'
    }
    hostingMode: 'default'
    partitionCount: searchSkuName != 'basic' || searchPartitionCount == 1
      ? searchPartitionCount
      : fail('The selected Search API permits only one partition for basic SKU.')
    publicNetworkAccess: 'disabled'
    replicaCount: searchSkuName != 'basic' || searchReplicaCount <= 3
      ? searchReplicaCount
      : fail('Basic Search SKU supports at most three replicas.')
    semanticSearch: searchSemanticSearch
    networkRuleSet: {
      bypass: 'None'
      ipRules: []
    }
  }
  sku: {
    name: searchSkuName
  }
}

var azureStorageParts = split(
  checkedResourceId(azureStorageAccountResourceId, 'Microsoft.Storage/storageAccounts'),
  '/'
)

resource existingAzureStorageAccount 'Microsoft.Storage/storageAccounts@2023-05-01' existing = if (azureStorageExists) {
  name: azureStorageParts[8]
  scope: resourceGroup(azureStorageParts[2], azureStorageParts[4])
}

// Some regions don't support Standard Zone-Redundant storage, need to use Geo-redundant storage
param noZRSRegions array = ['southindia', 'westus']
param sku object = contains(noZRSRegions, location) ? { name: 'Standard_GRS' } : { name: 'Standard_ZRS' }

// Storage creation
resource storage 'Microsoft.Storage/storageAccounts@2023-05-01' = if (!azureStorageExists) {
  name: azureStorageExists ? azureStorageParts[8] : checkedStorageName(azureStorageName)
  location: location
  tags: tags
  kind: 'StorageV2'
  sku: sku
  properties: {
    minimumTlsVersion: 'TLS1_2'
    supportsHttpsTrafficOnly: true
    allowBlobPublicAccess: false
    publicNetworkAccess: 'Disabled'
    encryption: {
      keySource: 'Microsoft.Storage'
      requireInfrastructureEncryption: storageRequireInfrastructureEncryption
    }
    networkAcls: {
      bypass: storageNetworkAclBypass
      defaultAction: 'Deny'
      virtualNetworkRules: []
    }
    allowSharedKeyAccess: storageAllowSharedKeyAccess
  }
}

output aiSearchName string = aiSearchExists ? existingSearchService.name : aiSearch.name
output aiSearchID string = aiSearchExists ? existingSearchService.id : aiSearch.id
output aiSearchServiceResourceGroupName string = aiSearchExists ? acsParts[4] : resourceGroup().name
output aiSearchServiceSubscriptionId string = aiSearchExists ? acsParts[2] : subscription().subscriptionId

output azureStorageName string = azureStorageExists ? existingAzureStorageAccount.name : storage.name
output azureStorageId string = azureStorageExists ? existingAzureStorageAccount.id : storage.id
output azureStorageResourceGroupName string = azureStorageExists ? azureStorageParts[4] : resourceGroup().name
output azureStorageSubscriptionId string = azureStorageExists ? azureStorageParts[2] : subscription().subscriptionId

output cosmosDBName string = cosmosDBExists ? existingCosmosDB.name : cosmosDB.name
output cosmosDBId string = cosmosDBExists ? existingCosmosDB.id : cosmosDB.id
output cosmosDBResourceGroupName string = cosmosDBExists ? cosmosParts[4] : resourceGroup().name
output cosmosDBSubscriptionId string = cosmosDBExists ? cosmosParts[2] : subscription().subscriptionId
