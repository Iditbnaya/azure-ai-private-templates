# Private Function App and Key Vault

This independent, resource-group-scoped template does not change the existing
two-stage Foundry deployment or its output contract. It prepares infrastructure
only, not application code. No Function source was available for inspection.
Runtime compatibility, bindings, sizing, regional capacity, policy and actual
private connectivity therefore require acceptance before production use.
Host storage and private Blob package retrieval use managed identity. Azure
Files and storage account keys are not used; keep shared-key access disabled.

## Deploy to Azure (Template 3)

[Deploy Template 3: Function App](https://portal.azure.com/#create/Microsoft.Template/uri/https%3A%2F%2Fraw.githubusercontent.com%2FIditbnaya%2Fazure-ai-private-prerequisites%2Fmain%2Finfra%2Fazuredeploy.json)

The portal loads the generated `infra/azuredeploy.json` from the public
repository's published `main` revision, not this local checkout. Regenerate and
review that artifact before publication. Select the approved subscription and
existing application resource group, and enter the reviewed parameters below.
This is an independent template, not a third Foundry stage or a consumer of the
Stage 1 output handoff. Complete the existing-network prerequisites and
any preparation pass described below before deploying the Function App.
Use **Review + create** to review the inputs; deployment still requires an
approved what-if and explicit target scope.

## Resources and parameters

Deploy `main.bicep`, or its generated `azuredeploy.json`. Select the integration
VNet's region from **Location**, type the resource name under **Hosting Plan
Name**, and select **EP1**, **EP2** or **EP3** under **Hosting Plan SKU**. The
region list is a template selection, not a live check of subscription capacity.
Tags are optional (`{}`); Azure Policy can still require them. There are no
production sizing/runtime defaults.
`main.prod.bicepparam` contains **illustrations, not approved PROD values**.
Choose supported versions and sizes for the actual application; Python is
rejected on Windows. This is Elastic Premium only, not Flex, Consumption,
containers or an application migration. An existing hosting plan is not reused.

**Runtime Version** selects the language worker, not the Functions host (v4).
The dropdown shows versions across all workers. Choose the row for your app:

| Worker Runtime | Runtime Version | OS |
|---|---|---|
| `dotnet-isolated` | 10.0, 11.0 | Windows or Linux |
| `node` | 22, 24 | Windows or Linux |
| `python` | 3.11, 3.12, 3.13, 3.14 | Linux only |
| `java` | 8, 11, 17, 21, 25 | Windows or Linux |
| `powershell` | 7.6 | Windows or Linux |

These are template choices from the [Functions language support table](https://learn.microsoft.com/azure/azure-functions/supported-languages).
Verify availability for your plan and OS before deployment.

### Portal field guide

| Field | Required? | What it means |
|---|---|---|
| Location | Yes | Region for the app, plan, Key Vault and new storage. Select the same region as the existing integration VNet; the list does not check capacity or quota. |
| Hosting Plan Name | Yes | Name of the **new** Elastic Premium plan resource. An existing plan is not reused. |
| Hosting Plan Sku | Yes | Size of that plan: EP1 (1 vCPU, 3.5 GB), EP2 (2 vCPU, 7 GB) or EP3 (4 vCPU, 14 GB) per instance. |
| Runtime Version | Yes | Language version for the selected Worker Runtime (see the table above). The Functions host stays on v4. |
| Tags | No | Resource tags. Leave `{}` unless your organization requires tags. |
| Storage Private Endpoint Services | No | Services whose endpoints this template manages. Default: `["blob", "queue", "table"]`. Use `["table"]` when Blob/Queue endpoints already work, or `[]` when all three already work. Skipped endpoints and DNS remain externally managed and are not validated. |
| Create Private Dns Zone Groups | Yes (Yes/No) | **Yes** links each private endpoint to the existing DNS zones supplied in this template, and Azure maintains their records. **No** means your network team or Azure Policy manages those records. Private DNS must work either way, and the zone IDs are still required. |
| Private Dns Zone Resource Ids | Yes | Object with `functionApp` and `keyVault` zone IDs, plus only the storage services selected above. Zone IDs for skipped services can be omitted. |
| Private Endpoint Names | Yes | Object with `functionApp` and `keyVault` names, plus only selected storage services. Names for managed endpoints must be distinct; do not reuse an endpoint name connected to a different target. |
| Existing Storage Account Resource Id | No | Blank creates new storage. To reuse an approved account, enter its full resource ID; its settings are not changed. |
| Storage Account Name / Storage Sku Name | Only for new storage | Name and redundancy SKU of the new account. Leave both blank when reusing an account; its existing SKU is kept. |
| Storage Require Infrastructure Encryption | Yes (true/false) | Adds a second encryption layer to **new** storage (recommended: `true`). It cannot be changed after creation. With `true`, reused storage must already have it enabled. |
| Deployment Package Blob Path | Yes | Container/blob path for a ready-to-run ZIP in the selected storage account, for example `function-packages/app.zip`. The template creates the private container, not the package. Use URL-safe letters, digits, hyphens, underscores, dots and slashes. The container uses 3-63 lowercase letters/digits/single hyphens. No URL, SAS token, query string or relative path segments. |
| Existing Application Insights Resource Id | No | Blank means no Application Insights telemetry. To enable it, supply an existing private, workspace-based component. |

Earlier portal fields were removed:

- **Content Share Name / Content Share Quota GiB**: Azure Files is no longer used.
- **Additional Storage Roles**: Storage Queue Data Contributor is always assigned. Storage Account Contributor, needed only for blob triggers, must be granted separately after review.
- **Authentication Client Id / Authentication Tenant Id / Allowed Audiences /
  Allowed Caller Application Ids**: incoming API authentication is configured
  separately after infrastructure deployment.

| Resource | Behavior |
|---|---|
| Elastic Premium plan and Function App | New plan/app, system-assigned identity, HTTPS/TLS 1.2, public network access disabled. |
| Host/package storage | New key-disabled StorageV2 account or approved existing account, with the private Blob container selected by `deploymentPackageBlobPath`. Existing account settings are never changed; the selected container is created or reconciled with anonymous access disabled. |
| Key Vault | New RBAC-enabled vault; public access disabled, no network bypass, soft delete and purge protection enabled. No secrets are created. |
| Private endpoints | By default five: Function `sites`, vault `vault`, and storage `blob`, `queue`, `table`. `storagePrivateEndpointServices` selects which storage endpoints to create/manage; others remain externally managed. There is no Azure Files endpoint. |
| Private DNS zone groups | Optional associations for endpoints managed by this template, using existing zones supplied by full ARM ID. Skipped storage services get no zone groups or DNS changes. Does not create zones or VNet links. |
| Role assignments | Storage Blob Data Owner, Queue Data Contributor and Table Data Contributor on the Functions storage account; optional Key Vault Secrets User. No unrelated downstream-service roles. |
| Application Insights | Optionally references an existing workspace-based resource. Does not create or alter Insights, Log Analytics, AMPLS, monitoring endpoints or monitoring DNS. |

The Function identity always receives Storage Queue Data Contributor, which
queue triggers, Durable Functions and blob triggers require. Blob triggers on
this account also require Storage Account Contributor, a broader management
role. The template does not assign it; grant it separately only after review.
Table Data Contributor supports host diagnostic events. Binding extensions must
support identity-based connections; configure their connection setting names
in the application deployment.

## Existing hub-and-spoke prerequisites

Supply separate full subnet IDs for outbound integration and inbound private
endpoints. The integration VNet must be in the app region and its subnet must
already delegate to `Microsoft.Web/serverFarms`. Do not reuse the Foundry agent
subnet delegated to `Microsoft.App/environments`. Size the integration subnet
for approved maximum scale and platform upgrades; review `/26` or larger with
the platform team rather than assuming any free subnet is suitable.
The two subnets may share a VNet or belong to separate VNets. Shared VNets are
referenced once, including when the supplied IDs use different letter casing.

The endpoint RG must already exist in the **endpoint VNet subscription**;
`privateEndpointResourceGroupName` selects that RG. Endpoint location is read
from the VNet, not assumed to be the app location. Reused storage is accessed in
the subscription and RG parsed from its full ID. Existing central zones can
have their own subscription/RG IDs; these scopes are not replaced with the app
scope. Cross-subscription operations must be in the same supported tenant and
require explicit permissions and provider registrations at each scope.
Register the required `Microsoft.Web`, `Microsoft.Storage`, `Microsoft.KeyVault`
and `Microsoft.Network` providers in their target subscriptions, plus
`Microsoft.Insights` when referencing monitoring. The network subscription also
needs the registrations required by cross-subscription App Service integration.
The deployment identity needs subnet join, endpoint creation/approval, optional
central-zone association, resource creation and role-assignment permissions;
Contributor alone does not grant role-assignment writes.

No shared VNet, subnet, peering, NSG, route table, firewall, vWAN, DNS zone,
VNet link or AMPLS is created or reconfigured. Platform prerequisites include
subnet delegation/free addresses, supported PE policies, peering/routing,
return paths, endpoint approvals and working hub DNS forwarding/resolution.
The DNS zone's RG location does not make private DNS regional.

Supply existing zone IDs for Function and Key Vault, and for each storage
service selected in `storagePrivateEndpointServices`:

- `privatelink.azurewebsites.net`
- `privatelink.vaultcore.azure.net`
- `privatelink.blob.<storageSuffix>`
- `privatelink.queue.<storageSuffix>`
- `privatelink.table.<storageSuffix>`

The Function and vault zone names target Azure public cloud. Storage suffixes
come from `environment().suffixes.storage`. Do not use these examples unchanged
for another cloud. A DNS zone is not a resource inside a VNet: the hub must
already have the appropriate links/resolver/forwarding path. Hub links do not
automatically give peered spokes DNS resolution.

`createPrivateDnsZoneGroups = true` creates endpoint child associations and
therefore permits Azure to maintain records in those central zones. Obtain
platform approval and zone permissions first. The Function `sites` zone group
provides app and SCM records in `privatelink.azurewebsites.net`; verify both.
With `false`, the platform team must provide the records or zone groups.
`manualPrivateEndpointApproval = true` sends requests instead of assuming
permission for automatic target approval.

### Use existing storage private endpoints

Enter **Storage Private Endpoint Services** as a JSON array, including brackets
and double quotes: `["table"]`, not `table`. Use `[]` for no storage endpoint
changes. If the portal shows a single-choice Blob/Queue/Table dropdown, it has
an older template; open a fresh deployment using the corrected published
template. The template validates supported services and rejects duplicates.

The template does not adopt or update skipped endpoints. Before skipping a
service, verify that its existing endpoint targets the **selected storage
account**, has the matching service group (`blob`, `queue` or `table`), is
approved, and has working private DNS and routing from the Function's
integration VNet. An endpoint in another VNet is sufficient only when that
private path actually works. Endpoint existence alone is not validation.
Skip selection is explicit; it does not switch public access on.

For existing Blob and Queue endpoints with no confirmed Table endpoint, enter
`["table"]` in **Storage Private Endpoint Services** and provide `functionApp`,
`keyVault` and `table` entries in both name and DNS objects. Azure Files
endpoints do not replace Table endpoints; this template uses no Files service.

If **all three** storage paths already work, enter `[]`. Then the two objects
can contain only Function and Key Vault:

```json
{
  "functionApp": "replace-pe-function",
  "keyVault": "replace-pe-keyvault"
}
```

```json
{
  "functionApp": "/subscriptions/<dnsSubscriptionId>/resourceGroups/<dnsResourceGroup>/providers/Microsoft.Network/privateDnsZones/privatelink.azurewebsites.net",
  "keyVault": "/subscriptions/<dnsSubscriptionId>/resourceGroups/<dnsResourceGroup>/providers/Microsoft.Network/privateDnsZones/privatelink.vaultcore.azure.net"
}
```

The first object is **Private Endpoint Names**; the second is **Private Dns
Zone Resource Ids**. Replace the illustrative names/IDs with reviewed values.
Omitted storage fields are not read or required. A selected service must have
both its name and zone ID even when `createPrivateDnsZoneGroups = false`.
The output `storagePrivateEndpointResourceIds` contains only endpoints managed
by this deployment, in selection order, or `[]` when none are selected.
Removing a service from a later Incremental deployment does not delete an
endpoint created by an earlier deployment. Keep its ownership and DNS managed
separately. Skipping endpoints does not skip storage policy validation, package
container creation or managed-identity role assignments.

## Private storage and deployment ordering

Leave **Existing Storage Account Resource Id** blank and provide **Storage
Account Name** and **Storage Sku Name** to create dedicated storage in the
application RG. To reuse an approved account, supply its full ARM ID instead
and leave both blank; the existing SKU is kept. **Deployment Package Blob Path**
selects a private container and ZIP blob in that same account. The template
creates/reconciles the container but never builds or uploads a code package.
Use a reviewed container name: its anonymous access is set to `None`, including
on reused accounts. The output `deploymentPackageUrl` gives the resulting URL.

New storage disables public access and anonymous blobs, requires HTTPS/TLS 1.2,
and uses the explicitly selected infrastructure-encryption policy. Encryption
cannot be toggled after creation. Existing storage must already be StorageV2,
disable public/anonymous access and shared-key access, require HTTPS/TLS 1.2,
and satisfy the requested infrastructure-encryption requirement.
If Azure omits `requireInfrastructureEncryption` from an existing account's
response, it is treated as not enabled. Such an account fails the policy check
when **Storage Require Infrastructure Encryption** is `true`; selecting `false`
does not disable normal storage encryption or relax other policy checks.
The template rejects noncompliant existing storage; it does not repair it.
Use dedicated PROD storage or obtain owner approval for its package container, endpoints
and scoped role assignments. Preserve the same names and IDs on reruns.
Replication settings are not changed on existing accounts.

`AzureWebJobsStorage__*` uses system-assigned identity, not an account key.
`WEBSITE_RUN_FROM_PACKAGE` uses the private Blob package URL and
`WEBSITE_RUN_FROM_PACKAGE_BLOB_MI_RESOURCE_ID = SystemAssigned`. The existing
Storage Blob Data Owner grant on the selected account also permits package
reads. No SAS token, `listKeys()`, content-share connection string or
`listKeys/action` permission is required.

This is the supported **without Azure Files** deployment design, not an
Azure Files validation bypass. It requires a built ZIP package with `host.json`
at its root. `wwwroot` is read-only, no shared writable content filesystem or
portal code editing is available, and filesystem log streaming is unavailable.
Use private Application Insights if application telemetry is needed.
Microsoft notes that Elastic Premium scaling can be limited without Azure
Files; verify actual scale behavior against workload requirements.

Application secrets may use supported Key Vault references after the system
identity, role assignment, private vault path and secrets are ready; refresh
references and verify resolution before code rollout. No secret values are
read locally or written by this template.

Use the preparation pass when DNS/approvals are platform-managed:

1. Review/approve a what-if with `deployFunctionApp = false`; this prepares
   storage, its private package container, vault and the selected endpoints
   (four by default: vault plus Blob/Queue/Table). Function
   outputs are intentionally empty because no app was requested in this pass.
2. Obtain endpoint approvals and verify private storage/vault DNS and network
   reachability from the integration network. Complete platform-managed zone
   groups/records before continuing. Build the application outside Azure and
   upload the ready-to-run ZIP to `deploymentPackageUrl` using an authorized
   Entra identity from a private-network-connected runner.
3. Review another what-if with `deployFunctionApp = true`. Storage/vault
   endpoint modules finish before app creation; skipped endpoints have no
   deployment dependency and must already be ready. Then the system identity gets
   its roles and the Function endpoint is provisioned. Finish its approval/DNS.
4. Wait for RBAC propagation, restart if the initial package fetch failed, and
   sync triggers. Verify package retrieval and host startup. Initial package or
   host authorization failures can occur until system-identity roles propagate.
   A successful ARM deployment is not proof of a healthy host.

Do not treat `deployFunctionApp = false` as rollback after creating the app:
Incremental deployments retain previously deployed resources. A condition does
not delete or disable an existing resource.

`routeAllOutboundTraffic = true` sets `outboundVnetRouting.allTraffic`, covering
application and configuration egress. With `false`, verify that the private
package/host storage paths are still reachable; this does **not** mean no
internet access. No content-share routing or validation-skip settings are used.
Platform NSGs/firewalls must allow required HTTPS to private Blob/Queue/Table storage,
DNS to approved resolvers, plus approved authentication, telemetry and runtime
destinations. No SMB 445 rule is required by this template. An all-traffic flag
creates neither routes nor internet egress.

### Migrating an earlier Azure Files deployment

Remove `contentShareName` and the `file` entries from both DNS and endpoint
objects in private parameter files. Supply `deploymentPackageBlobPath` instead.
The former `contentShareResourceId` output is replaced by `deploymentPackageUrl`.
Do not treat this as an in-place, no-impact change to an active application:
review package deployment, app settings, host startup, trigger sync and rollback.
Microsoft does not support switching an existing `WEBSITE_RUN_FROM_PACKAGE=1`
app to an external package URL; use a new app in that case.
Incremental deployments retain old shares, Files endpoints and DNS zones.
Nothing is deleted by this update; cleanup needs separate approval.

## Authentication, monitoring and code deployment

Incoming API authentication is deferred. This template does not configure
App Service Authentication (Easy Auth), create an app registration or require
an authentication client ID. Configure Entra authentication and authorization
separately before using the Function API, including its trusted tenant, API
registration, accepted token audiences and permitted callers.

Private Endpoint alone is not authentication: on a new app, this template
does not enforce an Entra token or HTTP 401 for unauthenticated private callers.
Function-level keys/authLevel and Easy Auth are separate layers; configure and
test the intended application behavior before deploying usable endpoints.
The system-assigned managed identity and its Storage/Key Vault roles are
unchanged; they control outbound data access, not incoming API callers.

No `authsettingsV2` resource is managed by this template. Incremental reruns
do not remove existing authentication or overwrite authentication added
separately later. Existing authentication must be changed separately if needed.

FTP and both SCM/FTP basic publishing credentials are disabled. Use an approved
Entra-authenticated package upload from a private-network-connected runner.
The runner needs approved Blob data-write permissions (not an account key),
private storage DNS/reachability, and ARM access to restart/sync the app.
SCM access, if used by other tooling, still requires its private path.
Public hosted runners are not assumed to have this connectivity.
Build application dependencies into the ZIP; remote build/zip-push to an Azure
Files content mount is not this deployment workflow. No application package,
triggers or `host.json` are invented here. On each release, upload the ZIP,
update `deploymentPackageBlobPath` through reviewed configuration if the path
changes, restart the app when replacing a package at the same URL, and manually
sync triggers. Preserve infrastructure-owned settings on reruns.

Omit **Existing Application Insights Resource Id** if the app should not send
telemetry to Application Insights. When providing it, the resource must
already be workspace-based, disable public query/ingestion, and use the approved
central AMPLS path. The app receives its connection string internally. The
platform team must confirm the associated workspace, AMPLS scoped resources,
DNS and access modes. No competing monitoring PE is deployed.
Application telemetry is not Diagnostic Settings. Diagnostic categories,
destinations, retention, alert thresholds and action groups were not approved;
those remain separate monitoring prerequisites, not guessed alert resources.
Discover supported categories with `az monitor diagnostic-settings categories
list --resource <resource-id>` before preparing separately approved settings.

## Local checks and authorized Azure checks

From the repository root:

```powershell
az bicep lint --file .\infra\main.bicep
az bicep build --file .\infra\main.bicep --stdout > $null
az bicep build-params --file .\infra\main.prod.bicepparam --stdout > $null
python -m unittest discover -s .\tests -p test_function_infra.py -v
az bicep build --file .\infra\main.bicep --outfile .\infra\azuredeploy.json
```

Keep the `.bicepparam` copy beside the source. Before entering real values:

```powershell
Copy-Item .\infra\main.prod.bicepparam .\infra\main.local.bicepparam
git check-ignore .\infra\main.local.bicepparam
```

Stop if the file is not ignored. Never commit actual environment IDs, endpoint
values, deployment evidence or secrets to this public repository.
Only after explicit approval, using reviewed variables and a private file:

```powershell
az deployment group validate --subscription $subscription --resource-group $resourceGroup --template-file .\infra\main.bicep --parameters .\infra\main.local.bicepparam
az deployment group what-if --subscription $subscription --resource-group $resourceGroup --template-file .\infra\main.bicep --parameters .\infra\main.local.bicepparam
```

Deployment itself requires a separately approved what-if, explicit target
scope and Incremental mode. Stop on unexpected shared-resource changes,
deletes/replacements, network changes or any public/key-auth enablement. No Azure operations
are authorized by these instructions.

## Acceptance and rollback

Verify from actual private clients and the publishing runner:

- Endpoint connections are approved; app and SCM hostnames resolve to their PE,
  and storage/vault hostnames resolve through the hub to the intended PEs.
- HTTPS app/SCM and storage/vault access work privately; public-network requests
  fail. After separately configuring incoming API authentication, verify that
  unauthorized callers fail and approved Entra tokens pass authorization.
- Blob package retrieval, host startup, restart, trigger sync and package
  publishing work with shared-key access disabled, without public access,
  SAS tokens, publishing passwords or validation-skip flags.
- Each real trigger/binding and Durable workflow, if present, works with its
  approved identity roles; test scale-out to approved capacity and zone behavior.
- Application telemetry arrives in the intended Insights/workspace via AMPLS.
  Verify separately approved diagnostics and alerts independently.

Use last-known-good code/configuration for application rollback. For an
infrastructure rollback, review a what-if of the previous approved template and
the same names/IDs; never switch public or shared-key access on automatically.
Retain storage data, any legacy file shares and vault secrets. Vault purge protection deliberately blocks
early permanent deletion. Any cleanup requires separate ownership/dependency
review and approval; never delete shared hub resources.

Local compilation does not validate resource availability, RBAC propagation,
platform DNS, actual package retrieval or runtime acceptance.
The generated ARM file must be regenerated after source changes.

## Sources and API compatibility

This adapts the structure of Microsoft's private Functions/Storage quickstart,
not any DEV export, while removing its VNet/DNS creation and public defaults.
Pinned stable API versions are Web/Network `2025-03-01`, Storage `2025-06-01`,
Vault `2025-05-01`, Insights `2020-02-02` and Authorization `2022-04-01`.
These supported versions are pinned for compatibility with the available
Bicep type bundle rather than selecting newer 2026 schemas blindly.
`outboundVnetRouting.allTraffic` is included in the
selected Web schema and checked by local compilation.

- [Microsoft private Functions/Storage example](https://github.com/Azure/azure-quickstart-templates/tree/master/quickstarts/microsoft.web/function-app-private-endpoints-storage-private-endpoints)
- [Secured Functions storage](https://learn.microsoft.com/azure/azure-functions/configure-networking-how-to)
- [Functions connections and identity roles](https://learn.microsoft.com/azure/azure-functions/manage-connections)
- [Functions without Azure Files](https://learn.microsoft.com/azure/azure-functions/storage-considerations#create-an-app-without-azure-files)
- [Blob package deployment and managed identity](https://learn.microsoft.com/azure/azure-functions/run-functions-from-deployment-package#fetch-a-package-from-azure-blob-storage-by-using-a-managed-identity)
- [Outbound application/configuration routing](https://learn.microsoft.com/azure/app-service/configure-vnet-integration-routing)
- [App Service private endpoints and SCM DNS](https://learn.microsoft.com/azure/app-service/overview-private-endpoint)
- [Functions zone redundancy](https://learn.microsoft.com/azure/azure-functions/functions-zone-redundancy)
- [Web sites schema](https://learn.microsoft.com/azure/templates/microsoft.web/2025-03-01/sites)
- [Entra authentication schema](https://learn.microsoft.com/azure/templates/microsoft.web/sites/config-authsettingsv2)
