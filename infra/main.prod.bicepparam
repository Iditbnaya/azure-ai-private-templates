using './main.bicep'

// Illustrative selections only, NOT approved PROD defaults. Replace every ID,
// name, runtime, capacity and policy choice in an ignored .local.bicepparam copy.
param location = '<approved-region>'
param functionAppName = 'replace-function-app'
param hostingPlanName = 'replace-function-plan'
param operatingSystem = 'Windows'
param workerRuntime = 'node'
param runtimeVersion = '22'
param hostingPlanSku = 'EP1'
param minimumInstances = 1
param maximumInstances = 3
param zoneRedundant = false
param tags = {
  environment: 'prod'
}

param integrationSubnetResourceId = '/subscriptions/<networkSubscriptionId>/resourceGroups/<networkResourceGroup>/providers/Microsoft.Network/virtualNetworks/<vnetName>/subnets/<functionIntegrationSubnet>'
param privateEndpointSubnetResourceId = '/subscriptions/<networkSubscriptionId>/resourceGroups/<networkResourceGroup>/providers/Microsoft.Network/virtualNetworks/<vnetName>/subnets/<privateEndpointSubnet>'
param privateEndpointResourceGroupName = '<privateEndpointResourceGroup>'
param routeAllOutboundTraffic = true
param createPrivateDnsZoneGroups = true
param manualPrivateEndpointApproval = false
// Start with false if platform-owned DNS or endpoint approvals are not ready.
// App-specific outputs are intentionally empty in this preparation-only pass.
param deployFunctionApp = false
param privateDnsZoneResourceIds = {
  functionApp: '/subscriptions/<dnsSubscriptionId>/resourceGroups/<dnsResourceGroup>/providers/Microsoft.Network/privateDnsZones/privatelink.azurewebsites.net'
  keyVault: '/subscriptions/<dnsSubscriptionId>/resourceGroups/<dnsResourceGroup>/providers/Microsoft.Network/privateDnsZones/privatelink.vaultcore.azure.net'
  blob: '/subscriptions/<dnsSubscriptionId>/resourceGroups/<dnsResourceGroup>/providers/Microsoft.Network/privateDnsZones/privatelink.blob.core.windows.net'
  file: '/subscriptions/<dnsSubscriptionId>/resourceGroups/<dnsResourceGroup>/providers/Microsoft.Network/privateDnsZones/privatelink.file.core.windows.net'
  queue: '/subscriptions/<dnsSubscriptionId>/resourceGroups/<dnsResourceGroup>/providers/Microsoft.Network/privateDnsZones/privatelink.queue.core.windows.net'
  table: '/subscriptions/<dnsSubscriptionId>/resourceGroups/<dnsResourceGroup>/providers/Microsoft.Network/privateDnsZones/privatelink.table.core.windows.net'
}
param privateEndpointNames = {
  functionApp: 'replace-pe-function'
  keyVault: 'replace-pe-vault'
  blob: 'replace-pe-blob'
  file: 'replace-pe-file'
  queue: 'replace-pe-queue'
  table: 'replace-pe-table'
}

// Empty existing ID selects new dedicated storage. For existing storage,
// provide its full ARM ID and leave storageAccountName empty.
param existingStorageAccountResourceId = ''
param storageAccountName = 'replacefunctionstorage'
param storageSkuName = 'Standard_ZRS'
param storageRequireInfrastructureEncryption = true
param contentShareName = 'replace-function-content'
param contentShareQuotaGiB = 100
// Add Queue Data Contributor for queue triggers/Durable.
// Blob triggers also require Storage Account Contributor.
param additionalStorageRoles = []
param keyVaultName = 'replace-function-vault'
param keyVaultSkuName = 'standard'
param keyVaultSoftDeleteRetentionDays = 90
param grantKeyVaultSecretsUser = true

// These are Entra app/client IDs, not client secrets or principal/object IDs.
param authenticationTenantId = '00000000-0000-0000-0000-000000000000'
param authenticationClientId = '00000000-0000-0000-0000-000000000001'
param allowedAudiences = ['api://<approved-api-application-id>']
param allowedCallerApplicationIds = ['00000000-0000-0000-0000-000000000002']
// Empty means telemetry is not configured. Otherwise the existing resource
// must use Log Analytics, disable public ingestion/query and have central AMPLS.
param existingApplicationInsightsResourceId = ''
