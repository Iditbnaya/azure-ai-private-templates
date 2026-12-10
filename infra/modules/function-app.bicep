param name string
param location string
param planName string
param planSkuName string
param operatingSystem string
param workerRuntime string
param runtimeVersion string
param minimumInstances int
param maximumInstances int
param zoneRedundant bool
param integrationSubnetResourceId string
param routeAllOutboundTraffic bool
param storageAccountResourceId string
param contentShareName string
param authenticationTenantId string
param authenticationClientId string
param allowedAudiences array
param allowedCallerApplicationIds array
param existingApplicationInsightsResourceId string
param tags object

var storageParts = split(storageAccountResourceId, '/')
resource storage 'Microsoft.Storage/storageAccounts@2025-06-01' existing = {
  name: storageParts[8]
  scope: resourceGroup(storageParts[2], storageParts[4])
}

var insightsParts = split(existingApplicationInsightsResourceId, '/')
resource insights 'Microsoft.Insights/components@2020-02-02' existing = if (!empty(existingApplicationInsightsResourceId)) {
  name: insightsParts[8]
  scope: resourceGroup(insightsParts[2], insightsParts[4])
}

var linux = operatingSystem == 'Linux'
var compatibleRuntime = linux || workerRuntime != 'python'
var approvedScale = maximumInstances >= minimumInstances && (!zoneRedundant || minimumInstances >= 2)
var contentConnectionString = 'DefaultEndpointsProtocol=https;AccountName=${storage.name};AccountKey=${storage.listKeys().keys[0].value};EndpointSuffix=${environment().suffixes.storage}'
var settings = concat(
  [
    { name: 'FUNCTIONS_EXTENSION_VERSION', value: '~4' }
    { name: 'FUNCTIONS_WORKER_RUNTIME', value: workerRuntime }
    { name: 'AzureWebJobsStorage__credential', value: 'managedidentity' }
    { name: 'AzureWebJobsStorage__blobServiceUri', value: storage.properties.primaryEndpoints.blob }
    { name: 'AzureWebJobsStorage__queueServiceUri', value: storage.properties.primaryEndpoints.queue }
    { name: 'AzureWebJobsStorage__tableServiceUri', value: storage.properties.primaryEndpoints.table }
    { name: 'WEBSITE_CONTENTSHARE', value: contentShareName }
    { name: 'WEBSITE_CONTENTAZUREFILECONNECTIONSTRING', value: contentConnectionString }
  ],
  !linux && workerRuntime == 'node' ? [{ name: 'WEBSITE_NODE_DEFAULT_VERSION', value: '~${runtimeVersion}' }] : [],
  workerRuntime == 'powershell' ? [{ name: 'FUNCTIONS_WORKER_RUNTIME_VERSION', value: '~${runtimeVersion}' }] : [],
  !empty(existingApplicationInsightsResourceId)
    ? [
        {
          name: 'APPLICATIONINSIGHTS_CONNECTION_STRING'
          value: !empty(insights!.properties.WorkspaceResourceId) && insights!.properties.publicNetworkAccessForIngestion == 'Disabled' && insights!.properties.publicNetworkAccessForQuery == 'Disabled'
            ? insights!.properties.ConnectionString
            : fail('Existing Application Insights must be workspace-based with public ingestion/query disabled and a working central AMPLS private path.')
        }
      ]
    : []
)

resource plan 'Microsoft.Web/serverfarms@2025-03-01' = {
  name: planName
  location: location
  tags: tags
  kind: 'elastic'
  sku: {
    name: planSkuName
    tier: 'ElasticPremium'
    capacity: approvedScale
      ? minimumInstances
      : fail('Maximum instances must cover minimum instances; zone redundancy requires at least two minimum instances. Verify regional capacity and zone support.')
  }
  properties: {
    reserved: linux
    maximumElasticWorkerCount: maximumInstances
    zoneRedundant: zoneRedundant
  }
}

resource app 'Microsoft.Web/sites@2025-03-01' = {
  name: name
  location: location
  tags: tags
  kind: compatibleRuntime
    ? (linux ? 'functionapp,linux' : 'functionapp')
    : fail('Python Functions require Linux. Choose an approved compatible OS/runtime pair.')
  identity: {
    type: 'SystemAssigned'
  }
  properties: {
    serverFarmId: plan.id
    virtualNetworkSubnetId: integrationSubnetResourceId
    publicNetworkAccess: 'Disabled'
    httpsOnly: true
    clientAffinityEnabled: false
    outboundVnetRouting: {
      allTraffic: routeAllOutboundTraffic
      contentShareTraffic: true
    }
    siteConfig: {
      minTlsVersion: '1.2'
      scmMinTlsVersion: '1.2'
      ftpsState: 'Disabled'
      remoteDebuggingEnabled: false
      use32BitWorkerProcess: false
      functionsRuntimeScaleMonitoringEnabled: true
      minimumElasticInstanceCount: minimumInstances
      functionAppScaleLimit: maximumInstances
      linuxFxVersion: linux ? '${toUpper(workerRuntime)}|${runtimeVersion}' : null
      netFrameworkVersion: !linux && workerRuntime == 'dotnet-isolated' ? 'v${runtimeVersion}' : null
      javaVersion: !linux && workerRuntime == 'java' ? runtimeVersion : null
      appSettings: settings
    }
  }
}

resource scmPublishing 'Microsoft.Web/sites/basicPublishingCredentialsPolicies@2025-03-01' = {
  parent: app
  name: 'scm'
  properties: {
    allow: false
  }
}

resource ftpPublishing 'Microsoft.Web/sites/basicPublishingCredentialsPolicies@2025-03-01' = {
  parent: app
  name: 'ftp'
  properties: {
    allow: false
  }
}

resource authentication 'Microsoft.Web/sites/config@2025-03-01' = {
  parent: app
  name: 'authsettingsV2'
  properties: {
    platform: {
      enabled: true
      runtimeVersion: '~1'
    }
    globalValidation: {
      requireAuthentication: true
      unauthenticatedClientAction: 'Return401'
    }
    identityProviders: {
      azureActiveDirectory: {
        enabled: true
        registration: {
          clientId: authenticationClientId
          openIdIssuer: '${environment().authentication.loginEndpoint}${authenticationTenantId}/v2.0'
        }
        validation: {
          allowedAudiences: allowedAudiences
          defaultAuthorizationPolicy: {
            allowedApplications: allowedCallerApplicationIds
          }
        }
      }
    }
    httpSettings: {
      requireHttps: true
    }
  }
}

output resourceId string = app.id
output principalId string = app.identity.principalId
output defaultHostname string = app.properties.defaultHostName
