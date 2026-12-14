# Private Azure AI Foundry - Two-Stage Deployment

An anonymized, private-by-default Bicep baseline adapted from
[Microsoft Foundry Template 15](https://github.com/microsoft-foundry/foundry-samples/tree/main/infrastructure/infrastructure-setup-bicep/15-private-network-standard-agent-setup).
This is infrastructure preparation, not production certification or evidence of
deployment into your environment. Regional availability, model quota, Azure
Policy, runtime connectivity, backup recovery and workload sizing require
environment-specific acceptance.

| Template / stage | Bicep source / generated portal artifact | Responsibility |
|---|---|---|
| 1 | `bicep/prerequisites.bicep` / `bicep/prerequisites.json` | VNet with agent/PE subnets, new or BYO Search/Storage/Cosmos, private DNS zones and VNet links |
| 2 | `bicep/main.bicep` / `bicep/azuredeploy.json` | Reuses Stage 1 resources/subnets/zones; creates Foundry account/project/model, private endpoints, AAD connections, capability host and roles |
| 3 (independent) | `infra/main.bicep` / `infra/azuredeploy.json` | Private Function App, Elastic Premium plan, key-free host/Blob package storage (no Azure Files), Key Vault and private endpoints using existing hub/spoke networking |

[Deploy Stage 1](https://portal.azure.com/#create/Microsoft.Template/uri/https%3A%2F%2Fraw.githubusercontent.com%2FIditbnaya%2Fazure-ai-private-prerequisites%2Fmain%2Fbicep%2Fprerequisites.json)
|
[Deploy Stage 2](https://portal.azure.com/#create/Microsoft.Template/uri/https%3A%2F%2Fraw.githubusercontent.com%2FIditbnaya%2Fazure-ai-private-prerequisites%2Fmain%2Fbicep%2Fazuredeploy.json)
|
[Deploy Template 3: Function App](https://portal.azure.com/#create/Microsoft.Template/uri/https%3A%2F%2Fraw.githubusercontent.com%2FIditbnaya%2Fazure-ai-private-prerequisites%2Fmain%2Finfra%2Fazuredeploy.json)

Portal links execute the public repository's published `main` revision, not a
local edit. Regenerate and review the affected JSON artifacts before publication.
Both stages present `location` as a region dropdown; select the same region in
both. These choices do not guarantee regional SKU/model availability or
subscription quota.
Stage 1 data services remain inaccessible until Stage 2 creates their private
endpoints. Neither stage creates a client VM, VPN/ExpressRoute, peering,
firewall, NAT, enterprise DNS forwarding, diagnostics platform or complete
monitoring/SRE solution.

Template 3 is the separately parameterized private Function App and Key Vault
deployment using existing hub/spoke networking; see
[the Functions infrastructure guide](infra/README.md) for required inputs and
approval/DNS preparation. It is not a third Foundry stage, does not consume the
Foundry output handoff, and does not create shared network/DNS resources.

## Resources created by each template

The lists below cover resources declared by the templates, including child
resources. Bicep modules also create nested ARM deployment records. Both stages
use existing resource groups; neither creates a resource group.

### Stage 1: Prerequisites (`bicep/prerequisites.bicep`)

| Resource | Creation or reuse behavior |
|---|---|
| Virtual network | Creates one VNet, or reuses the VNet selected by the existing-VNet inputs. |
| Agent and private-endpoint subnets | Creates or reconciles two named subnets in the selected VNet, preserving supported existing subnet settings in reuse mode. |
| Route table and default route | Creates a route table containing a `0.0.0.0/0` route to an existing firewall only when `firewallPrivateIp` is supplied; attaches it to the agent subnet. Does not create the firewall. |
| Azure AI Search service | Creates one service unless `aiSearchResourceId` selects an existing service. |
| Azure Storage account | Creates one StorageV2 account unless `azureStorageAccountResourceId` selects an existing account. Infrastructure encryption defaults to enabled for new accounts. |
| Azure Cosmos DB account | Creates one account for NoSQL unless `azureCosmosDBAccountResourceId` selects an existing account. |
| Private DNS zones | Creates or reuses three data-service zones: `privatelink.search.windows.net`, `privatelink.blob.<storageSuffix>` and `privatelink.documents.azure.com`. With `includeAiDnsZones = true`, also handles `privatelink.services.ai.azure.com`, `privatelink.openai.azure.com` and `privatelink.cognitiveservices.azure.com`. |
| Private DNS zone VNet links | Creates or updates one link per selected zone to the selected VNet, including links in reused zones. Autoregistration is disabled. Preserve exact existing link names on reruns. |

Stage 1 does **not** create private endpoints, a Foundry account, a project,
a model deployment, project connections, a capability host or role assignments.
Supplying existing data-service IDs references those services without modifying
their configuration.

### Stage 2: Foundry (`bicep/main.bicep`)

| Resource | Creation or reuse behavior |
|---|---|
| VNet, two subnets and optional firewall route table | Uses the same shared network modules as Stage 1. Normally reuses the Stage 1 VNet and reconciles its named subnets. Can create the network when existing-VNet inputs are omitted. |
| Search, Storage and Cosmos DB | Normally references the three Stage 1 services through their resource IDs. Creates any service whose existing-resource ID is omitted, using the shared Stage 1 data-service module. |
| Foundry account | Creates one `Microsoft.CognitiveServices/accounts` resource of kind `AIServices`, with a system-assigned managed identity. |
| Model deployment | Creates one model deployment under the Foundry account, using the selected model, version, SKU and capacity. |
| Private endpoints | Creates four endpoints in the private-endpoint subnet: Foundry (`account`), Search (`searchService`), Storage Blob (`blob`) and Cosmos DB for NoSQL (`Sql`). Azure also provisions their network interfaces. |
| Private DNS zones and VNet links | Creates or reuses the six zones listed above and manages their VNet links. Reuse Stage 1 zone IDs and exact link names. |
| Private endpoint DNS zone groups | Creates four child zone groups, one per endpoint. The Foundry group references its three AI zones; the other groups each reference their service's zone. |
| Foundry project | Creates one project under the account, with its own system-assigned managed identity. |
| Project connections | Creates three AAD-authenticated connections: Search, Storage and Cosmos DB. |
| Project capability host | Creates one project-scoped capability host configured to use the three project connections. Its name is supplied through `projectCapHost`. |
| Azure role assignments | Grants the project identity Storage Blob Data Contributor, Cosmos DB Operator, Search Index Data Contributor and Search Service Contributor on the respective accounts/services. Adds a conditional Storage Blob Data Owner assignment for workspace-specific agent containers after capability-host creation. |
| Cosmos DB data-plane role assignment | Grants the project identity Cosmos DB Built-in Data Contributor scoped to the `enterprise_memory` database after capability-host creation. |

System-assigned identities belong to their parent resources; no standalone
user-assigned managed identity is declared. The templates do not explicitly
declare Blob containers, Cosmos databases/containers or Search indexes as ARM
resources; service-managed provisioning and runtime data creation are separate
from this infrastructure inventory.

## Network and scope

Both entry points target an existing resource group. New data services, Foundry
resources and private endpoints are created in the deployment RG. An
`existingVnetResourceId` selects the exact VNet subscription/RG; subnet modules
and an optional agent UDR run in that scope. BYO data-service IDs select the
scopes for connections and role assignments without modifying the data services.
Supplying an ID does not prove security configuration or service compatibility.

New VNets explicitly contain:

| Subnet | Default prefix | Configuration |
|---|---|---|
| `agent-subnet` | `10.77.0.0/24` | Delegated to `Microsoft.App/environments`; default outbound disabled |
| `pe-subnet` | `10.77.1.0/26` | Private endpoint policies disabled; default outbound disabled |

The default VNet is `10.77.0.0/23`. Canonical IPv4 CIDRs are required. Shared
Bicep functions reject subnet overlap, prefixes outside the supplied VNet,
agent subnets smaller than /27, and PE subnets smaller than /29. Azure further
validates service-specific sizing and VNet properties. Existing-VNet mode
checks the actual region/address space, rejects exact-name subnet CIDR changes
and overlap with other IPv4 subnets, and preserves allowed writable subnet
properties such as NSGs, NAT and existing routes. Managed subnet inputs remain
single-prefix IPv4; exact subnet names must match, not only CIDRs.

After the initial creation, use `existingVnetResourceId` for **both** stages on
reruns. Do not redeclare a populated VNet as new: doing so can overwrite
independently managed subnet properties. Legacy Stage 1 `useExistingVnet = true`
is still supported for same-RG reuse by `vnetName`.

A nonempty `firewallPrivateIp` routes `0.0.0.0/0` on the agent subnet to an
**existing, reachable** firewall. Empty means no new UDR, not automatic internet
access; in reuse mode it preserves an existing route table. Approve an egress
design, DNS, return routing and allow rules for runtime/authentication/tool
dependencies. Private endpoint and service-managed flows do not all traverse a
default route.

## Naming, environments and tags

Choose resource names directly. There is no Naming Mode, Region Code or Instance
field, and the templates do not add naming prefixes, suffixes or timestamps.
Names are passed through unchanged, not automatically lowercased or repaired.
The templates reject invalid names with field-specific errors. Azure still
checks global availability, reserved names and service restrictions. There is
no automatic collision retry.

| Resources | Name inputs |
|---|---|
| New VNet and data services, either stage | `vnetName`, `aiSearchName`, `azureStorageName`, `cosmosDBName` |
| Subnets, both stages | `agentSubnetName`, `peSubnetName` (editable defaults) |
| Optional firewall route table, both stages | `routeTableName`, required when `firewallPrivateIp` is supplied |
| DNS VNet links, both stages | `dnsZoneLinkName`, with optional per-zone `dnsZoneLinkNames` |
| Foundry account and project, Stage 2 | `accountName`, `projectName` |
| Model deployment and capability host, Stage 2 | `modelDeploymentName`, `projectCapHost` |
| Private endpoints, Stage 2 | `aiAccountPrivateEndpointName`, `aiSearchPrivateEndpointName`, `storagePrivateEndpointName`, `cosmosDBPrivateEndpointName` |

When an existing resource ID is supplied, its name is taken from that ID; leave
the corresponding new-resource name blank. Storage names must contain 3-24
lowercase letters or digits, without separators. `modelDeploymentName` is your
chosen deployment name, while `modelName` identifies the actual catalog model.
Required DNS zone FQDNs, SKU/model identifiers and service-managed names are not
arbitrary naming inputs. Internal deployment identifiers and role-assignment
GUIDs remain generated; connection/DNS-group configuration names follow the
chosen service names.

### Which private endpoint name goes in each Stage 2 field?

**Choose four distinct names for the private endpoints Stage 2 will create.**
A private endpoint is a separate network resource that connects privately to a
service. These fields are **not** asking for service names, resource IDs, DNS
zone names or deployment names copied from Stage 1. Stage 1 does not create these
private endpoints or the Foundry account.

| Stage 2 field | Service it connects to | Example endpoint name you can choose |
|---|---|---|
| AI Account Private Endpoint Name (`aiAccountPrivateEndpointName`) | **Foundry** account created in Stage 2 using `accountName` | `pe-foundry` |
| AI Search Private Endpoint Name (`aiSearchPrivateEndpointName`) | **Azure AI Search** service identified by Stage 1's `aiSearchResourceId` | `pe-search` |
| Storage Private Endpoint Name (`storagePrivateEndpointName`) | **Storage Blob** service of the account identified by Stage 1's `azureStorageAccountResourceId` | `pe-storage` |
| Cosmos DB Private Endpoint Name (`cosmosDBPrivateEndpointName`) | **Cosmos DB for NoSQL** account identified by Stage 1's `azureCosmosDBAccountResourceId` | `pe-cosmos` |

If you create data services directly in Stage 2 instead of supplying Stage 1
resource IDs, their endpoints connect to those new services instead. The examples
are editable names, not defaults or existing resources to look up. Keep your
chosen endpoint names unchanged on reruns. Separately, `peSubnetName` must match
the **subnet name** used in Stage 1; it is not an individual endpoint name.

### Name validation before deployment

The standard **Deploy to Azure** form displays each name's rules in its help
text and applies parameter length limits. It does not support custom regex
validation while typing. Character checks run as template expressions, including
checks on new data-service names in the top-level module inputs, rather than
silently rewriting the names. Use **Review + create** or
`az deployment group validate` before creating resources; do not continue after
a validation error. Preflight is best effort, not a guarantee of deployment
success or name availability. These changes have not been validated against a
live portal deployment.

| Name field | Allowed format | Example |
|---|---|---|
| Search service | 2-60 lowercase letters, digits or hyphens. First **two** and last characters must be letters/digits. No consecutive hyphens. | `ai-search-demo` |
| Storage account | 3-24 lowercase letters or digits only. No hyphens, underscores or spaces. | `staidev123` |
| Cosmos DB account | 3-44 lowercase letters, digits or hyphens. | `cosmos-ai-demo` |
| Foundry account/custom subdomain | 2-64 letters, digits or hyphens. Start and end with a letter/digit. | `foundry-ai-demo` |
| Foundry project | 2-64 letters, digits, underscores, periods or hyphens. Start with a letter/digit. | `agent-project` |
| Project capability host | 1-255 letters, digits, underscores or hyphens. Start with a letter/digit. | `agent-host` |
| VNet and private endpoints | 2-64 letters, digits, underscores, periods or hyphens. Start with a letter/digit; end with a letter/digit/underscore. | `vnet-ai-demo`, `pe-search` |
| Subnets, route tables and DNS VNet links | 1-80 letters, digits, underscores, periods or hyphens. Start with a letter/digit; end with a letter/digit/underscore. | `agent-subnet`, `rt-agent`, `ai-vnet-link` |
| Model deployment | Recommended convention: lowercase letters, digits and hyphens; the selected service/API validates deployment-specific restrictions. | `chat-prod` |

All examples are illustrative, not reserved names. Search, Storage, Cosmos DB
and the Foundry custom subdomain require globally available names. Uppercase
letters are invalid for Search, Storage and Cosmos DB even though they are
accepted by some other resource types. Supplying an existing resource ID bypasses
new-name validation for that resource; it does not rename or change the resource.

Sources: [Search naming rules](https://learn.microsoft.com/rest/api/searchservice/naming-rules),
[Azure resource naming rules](https://learn.microsoft.com/azure/azure-resource-manager/management/resource-name-rules),
[Cosmos DB account names](https://learn.microsoft.com/azure/cosmos-db/how-to-create-account),
[project schema](https://learn.microsoft.com/azure/templates/microsoft.cognitiveservices/2025-04-01-preview/accounts/projects),
[capability-host schema](https://learn.microsoft.com/azure/templates/microsoft.cognitiveservices/2025-04-01-preview/accounts/projects/capabilityhosts),
and [preflight validation](https://learn.microsoft.com/azure/azure-resource-manager/bicep/deploy-preflight).

Stage 2's **Account Name** (`accountName`) is the name of the Azure AI Foundry
resource, not your personal Azure account. **Project Name** (`projectName`) is
the name of the project inside that resource. Both are required. Retain all
exact resource names, including subnet, endpoint, route-table and DNS-link names,
on every rerun to avoid creating different resources.

Use separate deployment RGs, parameter copies, VNet ranges and preferably
subscriptions for dev/prod. The supplied dev and prod examples use distinct
names and ranges; they are not a substitute for RBAC/policy separation.
`tags` supplies additional policy tags (without personal/customer data).
`workload`, `environment`, and `region` tags are enforced consistently on managed
taggable resources. These tags do not control resource names. Existing BYO
resources are not retagged.

## Data security and sizing

Public network access remains disabled for all newly created services. Storage
also disables public blobs and requires HTTPS/TLS 1.2; Cosmos explicitly
requires `Tls12`, Session consistency and Periodic backups. Foundry account local
authentication remains disabled and project connections use AAD.

| Parameters | Baseline |
|---|---|
| `searchSkuName`, `searchReplicaCount`, `searchPartitionCount` | `standard`, 3, 1 |
| `searchDisableLocalAuth`, `searchSemanticSearch` | `true`, `disabled`; semantic choices: `disabled`, `free`, `standard` |
| `storageSkuName`, `storageAllowSharedKeyAccess`, `storageNetworkAclBypass` | `Standard_ZRS`, `false`, `None` |
| `storageRequireInfrastructureEncryption` | `true`; creation-only infrastructure encryption for new storage accounts |
| `cosmosZoneRedundant`, `cosmosDisableLocalAuth` | `false`, `true` |
| `cosmosBackupIntervalInMinutes`, `cosmosBackupRetentionInHours`, `cosmosBackupStorageRedundancy` | 240, 24, `Geo` |

Explicit key-auth or trusted-service exceptions are configurable for policy
alignment, not recommended defaults; require separate security approval.
Both stages enable Storage infrastructure encryption by default through
`storageRequireInfrastructureEncryption`. In the portal, leave **Storage Require
Infrastructure Encryption** set to `true` when policy requires double encryption.
This setting cannot change after account creation. For accounts originally
created without it, retain `false` on reruns that manage the account, or supply
`azureStorageAccountResourceId` to reference the account without modifying it.
Reusing an account does not make it policy-compliant: if infrastructure encryption
is required but absent, plan a separately approved new account and data migration.
Keep this creation setting consistent between stages when they manage the same
account. See [Storage infrastructure encryption](https://learn.microsoft.com/azure/storage/common/infrastructure-encryption-enable).
Semantic ranker, redundancy and SKU support must be checked in the selected
region. The pinned Search API accepts partitions 1/2/3/4/6/12; basic is limited
to one partition and up to three replicas. Cosmos retention must cover at least
two backup intervals. Zone backup/availability redundancy is opt-in and must be
supported. Cosmos remains single-region; Storage ZRS is not cross-region DR.
Three Search replicas cost more than the one-replica dev example and do not
alone certify SLA conditions.

## Private DNS

Both stages use shared zone/link modules. Stage 1 always handles
`privatelink.search.windows.net`, `privatelink.blob.<storageSuffix>` (derived
from `environment().suffixes.storage`) and `privatelink.documents.azure.com`.
Set `includeAiDnsZones = true` to prepare the Foundry zones in Stage 1.
Stage 2 always handles these three data zones plus
`privatelink.services.ai.azure.com`, `privatelink.openai.azure.com` and
`privatelink.cognitiveservices.azure.com`, attaching private endpoint DNS zone
groups to the selected zones.

- `existingDnsZoneResourceIds` maps zone FQDNs to full ARM IDs for reuse.
- `dnsZonesSubscriptionId` selects the subscription for **all** zones, including
  newly created zones; empty resolves to the deployment subscription.
- `dnsZoneResourceGroupName` selects an already-existing RG for new zones,
  defaulting to the deployment RG name within that DNS subscription.
- Missing/empty mappings create zones; nonempty IDs reference them. ID type,
  subscription, zone FQDN and any legacy RG mapping must agree. Zones spread
  across multiple subscriptions are not supported by this interface.
- VNet links with autoregistration disabled are managed for new and reused zones.
  Supply `dnsZoneLinkName` for the name used across zones. For an already linked VNet, supply
  its **exact** link name in `dnsZoneLinkNames` to avoid creating a second link
  for the same zone/VNet pair.
- Legacy `existingDnsZones` (FQDN -> RG **name**, not ID) remains accepted.
  If both forms are supplied they must agree. Never create competing zones for
  the same namespace.

Cross-subscription network/DNS operations require explicit access in every
selected scope. VNet links alone do not configure enterprise DNS forwarding
or private client connectivity.

## Eight-output handoff

Both entry points expose **exactly** these non-secret outputs. Keep actual
environment IDs private:

```text
existingVnetResourceId
vnetAddressPrefix
agentSubnetPrefix
peSubnetPrefix
aiSearchResourceId
azureStorageAccountResourceId
azureCosmosDBAccountResourceId
dnsZonesSubscriptionId
```

Copy Stage 1 output values into the identically named Stage 2 parameters.
Also retain the reviewed `agentSubnetName`/`peSubnetName`, location, DNS zone
IDs/RGs and existing link names in the private parameter files. DNS identifiers
are configuration, not additional outputs. Reuse Stage 1's three data-zone IDs
in Stage 2; supply AI-zone IDs too if Stage 1 created them. Stage 2 creates a new
Foundry account/project/model; it is not an existing-account upgrade template.

Deployment names can be generated by the portal. This read-only lookup discovers
the most recent **successful Stage 1** deployment in the selected subscription/RG,
using its Stage 1-only `includeAiDnsZones` parameter and handoff outputs to exclude
Stage 2 and nested deployments. If the RG contains multiple Stage 1 deployments,
check the selected name before copying its outputs.

```powershell
$subscription = '<subscriptionId>'
$resourceGroup = '<resourceGroup>'
$stage1Query = "[?properties.provisioningState == 'Succeeded' && " +
    "properties.parameters.includeAiDnsZones != null && " +
    "properties.outputs.existingVnetResourceId != null && " +
    "properties.outputs.aiSearchResourceId != null] | " +
    "sort_by(@, &properties.timestamp) | [-1].name"
$deploymentName = az deployment group list --subscription $subscription --resource-group $resourceGroup --query $stage1Query -o tsv
if ($LASTEXITCODE -ne 0) { throw 'Could not list Stage 1 deployments.' }
if ([string]::IsNullOrWhiteSpace($deploymentName)) {
    throw 'No successful Stage 1 deployment was found in the selected subscription/resource group.'
}
Write-Host "Using Stage 1 deployment: $deploymentName"
$outputsJson = az deployment group show --subscription $subscription --resource-group $resourceGroup --name $deploymentName --query properties.outputs -o json
if ($LASTEXITCODE -ne 0) { throw 'Could not retrieve Stage 1 deployment outputs.' }
$outputs = $outputsJson | ConvertFrom-Json -ErrorAction Stop
if ($null -eq $outputs -or @($outputs.PSObject.Properties).Count -eq 0) {
    throw 'The selected deployment has no outputs.'
}
# Inspect locally and copy each .value into the reviewed Stage 2 private file.
$outputs | ConvertTo-Json -Depth 10
```

## Parameter files

`prerequisites.bicepparam` is the anonymous production baseline.
`prerequisites.prod.bicepparam` inherits it; `prerequisites.dev.bicepparam`
overrides environment, CIDRs and cost-related settings without relaxing private
access. `main.prod.bicepparam` and `main.dev.bicepparam` inherit
`main.bicepparam`, which demonstrates full BYO resource and DNS IDs using
`<subscriptionId>`, `<resourceGroup>`, and neutral resource-name placeholders.
They must be replaced before Azure validation/deployment. The resource names in
the examples are editable illustrations, not globally reserved names.

Copy a selected example beside its source to `*.local.bicepparam`; these files
are ignored. Verify with `git check-ignore` before adding environment values.
Preserve `using`/`extends` paths. Never commit actual IDs, tenant names, endpoints,
credentials, private parameter JSON or deployment screenshots.

## Build, test and lint

Requirements: Azure CLI with Bicep CLI 0.44.1 or later, and Python 3 for the
standard-library regression suite. Commands run from the repository root.

```powershell
az bicep lint --file .\bicep\prerequisites.bicep
az bicep lint --file .\bicep\main.bicep
az bicep build --file .\bicep\prerequisites.bicep --outfile .\bicep\prerequisites.json
az bicep build --file .\bicep\main.bicep --outfile .\bicep\azuredeploy.json
az bicep build-params --file .\bicep\prerequisites.prod.bicepparam --stdout > $null
az bicep build-params --file .\bicep\main.prod.bicepparam --stdout > $null
python -m unittest discover -s .\tests -v
# One focused regression test:
python -m unittest discover -s .\tests -k network_validation -v
```

Tests compile both entry points and all parameter examples, evaluate the actual
Bicep validation functions (including rejected CIDRs/IDs), inspect private
subnets/DNS links, and verify exact outputs and generated-artifact consistency.
These checks do not contact Azure and do not establish deployment success.

## Azure validation and deployment safeguards

Select an approved existing RG, explicit subscription/region and a reviewed
private parameter file. Do not use the CLI's default subscription implicitly.
Register required providers before validation: `Microsoft.Network`,
`Microsoft.Storage`, `Microsoft.Search`, `Microsoft.DocumentDB`, plus
`Microsoft.App`, `Microsoft.CognitiveServices`, `Microsoft.ManagedIdentity`
and `Microsoft.Resources` for Stage 2; confirm any
`Microsoft.ContainerService` requirements for the selected agent service.

Use scoped Contributor/custom deployment permissions, scoped network/DNS
permissions in shared subscriptions/RGs, and Stage 2
`Microsoft.Authorization/roleAssignments/write` permissions (for example
RBAC Administrator). Provider registration is subscription-scoped. Management
permissions do not grant data-plane access.

```powershell
$subscription = '<subscriptionId>'
$resourceGroup = '<resourceGroup>'
$location = '<region>'
$parameters = '.\bicep\prerequisites.local.bicepparam'
az group show --subscription $subscription --name $resourceGroup
az deployment group validate --subscription $subscription --resource-group $resourceGroup --template-file .\bicep\prerequisites.bicep --parameters $parameters --parameters location=$location
az deployment group what-if --subscription $subscription --resource-group $resourceGroup --mode Incremental --template-file .\bicep\prerequisites.bicep --parameters $parameters --parameters location=$location
# Only after approval of the exact what-if, targets and parameter revision:
az deployment group create --subscription $subscription --resource-group $resourceGroup --name private-ai-prerequisites --mode Incremental --template-file .\bicep\prerequisites.bicep --parameters $parameters --parameters location=$location
```

For Stage 2, substitute its approved subscription/RG,
`.\bicep\main.bicep`, private `main.local.bicepparam`, and deployment name
`private-foundry`. Retain the exact source revision, names, scopes and reviewed
parameters privately for reruns.

Stop on unexpected deletes/replacements, public/key-auth enablement, subnet or
scope changes. Incremental mode does not guarantee nondestructive property
updates. What-if must be run against the actual environment; no
absence-of-destructive-change claim can be made from offline compilation alone.
Neither validation nor what-if is automatically performed by editing/publishing
this repository. Deployment and shared-resource cleanup require explicit approval.

## Compatibility and change summary

- Stage 1 now owns explicit subnet creation. Existing Stage 1 installations with
  populated VNets must use reuse mode with their exact subnet names/CIDRs.
- Output names/types for the eight-value contract are unchanged. Extra former
  Stage 1 outputs (`agentSubnetName`, `peSubnetName`, `foundryParameters`) were
  removed to meet the exact contract; consumers must retain these settings in
  their parameter configuration rather than read the removed object.
- Naming Mode, Region Code, Instance and the old prefix/suffix/timestamp inputs
  have been removed. Remove `namingMode`, `regionCode`, `instance`,
  `resourcePrefix`, `nameSuffix`, `aiServices`, `firstProjectName` and
  `deploymentTimestamp` from older parameter files. Supply the exact deployed
  resource names explicitly; names are no longer reconstructed from tokens.
  If an instance tag is required by policy, supply it in `tags`.
- Stage 2's `accountNameOverride` and `projectNameOverride` parameters are now
  `accountName` and `projectName`. Update these keys in existing private parameter
  files; blank values no longer generate names.
- Existing DNS RG mappings remain supported. Links are now explicitly managed
  even for reused zones. Older Stage 2 links used service/suffix names; populate
  `dnsZoneLinkNames` with the exact deployed names before migration.
- New Blob Data Owner assignment names include the project principal so isolated
  environments can use BYO storage without assignment-name collisions.
  Deployments previously using legacy role-assignment IDs require a reviewed
  migration; entering the same resource names alone does not preserve those
  old assignment IDs. Review what-if before updating an existing environment.
- Search auth/semantic mode, Storage key/bypass settings and Cosmos
  auth/backup/zone settings are configurable, retaining secure defaults.
  Cosmos TLS and backup policy are now explicit. The project capability host
  omits the unsupported `capabilityHostKind` property for its pinned API.
  Taggable managed resources share enforced environment/workload tags.

## Production acceptance

- Verify private endpoint approval, service public/local-auth settings and
  private DNS from actual VNet and on-premises clients. Test managed-identity
  Blob/Search/Cosmos/Foundry operations; public and unauthorized access must fail.
- Confirm actual BYO-resource policy/configuration, approved private connectivity,
  DNS forwarding, runtime egress, firewall allow rules and return routing.
- Load-test capacity/TPM, define SLO/RTO/RPO, test backups/restores and document
  regional recovery/alternate model capacity. This single-region baseline is
  not an HA/DR guarantee.
- Add diagnostic settings, approved telemetry retention/privacy controls,
  health/security/capacity alerts, budgets and incident ownership.
- Review publication rights and privacy separately; ignored files and history
  still require review. Do not delete the prerequisites RG while Stage 2 depends
  on it.

The upstream-derived patterns are distributed with the included MIT license.
