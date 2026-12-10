import { checkedResourceId } from '../../bicep/modules-network-secured/deployment-functions.bicep'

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
