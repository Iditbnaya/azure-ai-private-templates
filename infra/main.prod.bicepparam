using './main.bicep'

// Illustrative selections only, NOT approved PROD defaults. Replace every ID,
// name, runtime, capacity and policy choice in an ignored .local.bicepparam copy.
param location = 'swedencentral' // Example only; must match your integration VNet.
param functionAppName = 'replace-function-app'
param hostingPlanName = 'replace-function-plan'
param hostingPlanSku = 'EP1'
param operatingSystem = 'Windows'
param workerRuntime = 'node'
param runtimeVersion = '22'
param minimumInstances = 1
param maximumInstances = 3
param zoneRedundant = false
// Optional: param tags = { environment: 'prod' }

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

// Omit the existing ID to create storage. To reuse an approved account, set
// existingStorageAccountResourceId to its full ARM ID and omit the name and SKU.
param storageAccountName = 'replacefunctionstorage'
param storageSkuName = 'Standard_ZRS'
param storageRequireInfrastructureEncryption = true
// Optional: the content share defaults to the Function App name.
// param contentShareName = 'replace-function-content'
param keyVaultName = 'replace-function-vault'
param keyVaultSkuName = 'standard'
param keyVaultSoftDeleteRetentionDays = 90
param grantKeyVaultSecretsUser = true

// These are Entra app/client IDs, not client secrets or principal/object IDs.
// The deployment tenant is trusted; tokens for <clientId> or api://<clientId> are accepted.
param authenticationClientId = '00000000-0000-0000-0000-000000000001'
// Optional: omit to accept any application with a valid token for this API.
param allowedCallerApplicationIds = ['00000000-0000-0000-0000-000000000002']
// Omit existingApplicationInsightsResourceId for no telemetry integration.
// To enable it, supply the ARM ID of an approved private workspace-based component.
