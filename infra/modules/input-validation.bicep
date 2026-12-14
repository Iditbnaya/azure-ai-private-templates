import { checkedResourceId } from '../../bicep/modules-network-secured/deployment-functions.bicep'

@export()
var workerVersions = {
  'dotnet-isolated': ['10.0', '11.0']
  node: ['22', '24']
  python: ['3.11', '3.12', '3.13', '3.14']
  java: ['8', '11', '17', '21', '25']
  powershell: ['7.6']
}

@export()
func checkedRuntimeVersion(os string, worker string, version string) string =>
  worker == 'python' && os != 'Linux'
    ? fail('Python Functions require Linux.')
    : contains(workerVersions[worker], version) ? version : fail('Invalid runtimeVersion for ${worker}. Select one of: ${join(workerVersions[worker], ', ')}.')

@export()
func checkedPackageBlobPath(value string) string =>
  length(split(value, '/')) >= 2 && length(first(split(value, '/'))) >= 3 && length(first(split(value, '/'))) <= 63 && empty(filter(
      range(0, length(first(split(value, '/')))),
      i => !contains('abcdefghijklmnopqrstuvwxyz0123456789-', substring(first(split(value, '/')), i, 1))
    )) && !startsWith(value, '-') && !endsWith(first(split(value, '/')), '-') && !contains(first(split(value, '/')), '--') && endsWith(toLower(value), '.zip') && !contains(value, '//') && !contains(
      split(value, '/'),
      '..'
    ) && !contains(split(value, '/'), '.') && empty(filter(
      range(0, length(value)),
      i => !contains('abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._/', substring(value, i, 1))
    ))
    ? value
    : fail('Supply deploymentPackageBlobPath as a valid private container/blob.zip path using URL-safe letters, digits, hyphens, underscores, dots and slashes; the container must be 3-63 lowercase letters, digits or single hyphens. Do not supply a URL, query string, SAS token or relative path segment.')

@export()
func subnetId(value string) string =>
  length(split(value, '/')) == 11
    ? (!empty(checkedResourceId(join(take(split(value, '/'), 9), '/'), 'Microsoft.Network/virtualNetworks')) && toLower(split(
          value,
          '/'
        )[9]) == 'subnets' && !empty(split(value, '/')[10])
        ? value
        : fail('Supply a full existing VNet subnet ARM ID.'))
    : fail('Supply a full existing VNet subnet ARM ID.')

@export()
func zoneId(value string, zoneName string) string =>
  !empty(checkedResourceId(value, 'Microsoft.Network/privateDnsZones')) && toLower(last(split(value, '/'))) == toLower(zoneName)
    ? value
    : fail('Supply the existing private DNS zone ARM ID for ${zoneName}.')
