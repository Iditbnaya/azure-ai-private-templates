# Private Function App and Key Vault

This independent, resource-group-scoped template does not change the existing
two-stage Foundry deployment or its output contract. It prepares infrastructure
only, not application code. No Function source was available for inspection.
Runtime compatibility, bindings, sizing, regional capacity, policy and actual
private connectivity therefore require acceptance before production use.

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
| Create Private Dns Zone Groups | Yes (Yes/No) | **Yes** links each private endpoint to the existing DNS zones supplied in this template, and Azure maintains their records. **No** means your network team or Azure Policy manages those records. Private DNS must work either way, and the zone IDs are still required. |
| Existing Storage Account Resource Id | No | Blank creates new storage. To reuse an approved account, enter its full resource ID; its settings are not changed. |
| Storage Account Name / Storage Sku Name | Only for new storage | Name and redundancy SKU of the new account. Leave both blank when reusing an account; its existing SKU is kept. |
| Storage Require Infrastructure Encryption | Yes (true/false) | Adds a second encryption layer to **new** storage (recommended: `true`). It cannot be changed after creation. With `true`, reused storage must already have it enabled. |
| Content Share Name | No | Azure Files share where the Premium plan stores the app code and content. Blank uses the lowercased Function App name. Keep it stable on reruns. |
| Authentication Client Id | Yes | Application (client) ID of the Function API's Entra app registration. Callers must request tokens for this ID or `api://<clientId>`. It is not a caller ID or a secret. |
| Allowed Caller Application Ids | No | Client IDs of applications allowed to call the API. Blank accepts any application with a valid token for this API. |
| Existing Application Insights Resource Id | No | Blank means no Application Insights telemetry. To enable it, supply an existing private, workspace-based component. |

Earlier portal fields were removed:

- **Content Share Quota GiB**: the share uses Azure's default quota.
- **Additional Storage Roles**: Storage Queue Data Contributor is always assigned. Storage Account Contributor, needed only for blob triggers, must be granted separately after review.
- **Authentication Tenant Id**: the deployment tenant is used.
- **Allowed Audiences**: these are derived from the Client Id.

| Resource | Behavior |
|---|---|
| Elastic Premium plan and Function App | New plan/app, system-assigned identity, HTTPS/TLS 1.2, public network access disabled. |
| Host/content storage | New StorageV2 account or approved existing account, with an SMB content share named by `contentShareName` or, by default, the lowercased Function App name. Existing account settings are never changed. |
| Key Vault | New RBAC-enabled vault; public access disabled, no network bypass, soft delete and purge protection enabled. No secrets are created. |
| Private endpoints | Six: Function `sites`, vault `vault`, and storage `blob`, `file`, `queue`, `table`. All four storage endpoints are provisioned so this generic template can support the common host/binding services; review their cost. |
| Private DNS zone groups | Optional associations to the six existing zones supplied by full ARM ID. Does not create zones or VNet links. |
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

Supply existing zone IDs for:

- `privatelink.azurewebsites.net`
- `privatelink.vaultcore.azure.net`
- `privatelink.blob.<storageSuffix>`
- `privatelink.file.<storageSuffix>`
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

## Private storage and deployment ordering

Leave **Existing Storage Account Resource Id** blank and provide **Storage
Account Name** and **Storage Sku Name** to create dedicated storage in the
application RG. To reuse an approved account, supply its full ARM ID instead
and leave both blank; the existing SKU is kept. **Content Share Name** names the
Azure Files share the Premium app mounts for code and content. Leave it blank to
use the lowercased Function App name, which must then contain only lowercase
letters, digits and single hyphens, with at least three characters. Keep the
share name stable on reruns: changing it points the app to a different share.
The share uses Azure's default quota.

New storage disables public access and anonymous blobs, requires HTTPS/TLS 1.2,
and uses the explicitly selected infrastructure-encryption policy. Encryption
cannot be toggled after creation. Existing storage must already be StorageV2,
disable public/anonymous access, require HTTPS/TLS 1.2, permit shared keys for
Azure Files, and satisfy the requested infrastructure-encryption requirement.
The template rejects noncompliant existing storage; it does not repair it.
Use dedicated PROD storage or obtain owner approval for its share, endpoints
and scoped role assignments. Preserve the same names and IDs on reruns.
Large file share enablement and replication settings are not changed on
existing accounts.

`AzureWebJobsStorage__*` uses system-assigned identity, not an account key.
The Premium Azure Files content mount still uses
`WEBSITE_CONTENTAZUREFILECONNECTIONSTRING` and `WEBSITE_CONTENTSHARE`.
Shared-key access is intentionally enabled for this mount. The connection
string is built from ARM `listKeys()` inside the app module, not supplied in a
parameter file or exposed as an output. The deployment identity needs
`listKeys/action` on reused storage. Treat app settings as sensitive.

This template does not put the content connection behind a Key Vault reference:
system-identity/secret access would not be ready during initial content-share
validation. It does not introduce a user-assigned identity, bypass validation,
or remove Azure Files as a workaround. A Key Vault-backed content-secret
bootstrap is a separate architecture change requiring explicit approval.
Application secrets may use supported Key Vault references after the system
identity, role assignment, private vault path and secrets are ready; refresh
references and verify resolution before code rollout. No secret values are
read locally or written by this template.

Use the preparation pass when DNS/approvals are platform-managed:

1. Review/approve a what-if with `deployFunctionApp = false`; this prepares
   storage, its content share, vault and their five private endpoints. Function
   outputs are intentionally empty because no app was requested in this pass.
2. Obtain endpoint approvals and verify private storage/vault DNS and network
   reachability from the integration network. Complete platform-managed zone
   groups/records before continuing.
3. Review another what-if with `deployFunctionApp = true`. Storage/vault
   endpoint modules finish before app creation. Then the system identity gets
   its roles and the Function endpoint is provisioned. Finish its approval/DNS.
4. Wait for RBAC propagation and verify host startup before deploying code.
   Initial host authorization failures can occur until system-identity roles
   propagate. A successful ARM deployment is not proof of a healthy host.

Do not treat `deployFunctionApp = false` as rollback after creating the app:
Incremental deployments retain previously deployed resources. A condition does
not delete or disable an existing resource.

`routeAllOutboundTraffic = true` sets `outboundVnetRouting.allTraffic`, covering
application and configuration egress. With `false`, content-share routing
remains enabled explicitly; this does **not** mean no internet access.
The supported `contentShareTraffic` property replaces the legacy
`vnetContentShareEnabled` flag. No validation-skip settings are used.
Platform NSGs/firewalls must allow required HTTPS and SMB 445 to private storage,
DNS to approved resolvers, plus approved authentication, telemetry and runtime
destinations. An all-traffic flag creates neither routes nor internet egress.

## Authentication, monitoring and code deployment

Entra authentication is enforced: unauthenticated callers get HTTP 401.

| Input | What it controls |
|---|---|
| Authentication Client Id (required) | Which app registration represents the Function API. Tokens must be issued for this client ID or `api://<clientId>`. This is not a caller ID or a secret. |
| Allowed Caller Application Ids (optional) | Which client applications may call the API. Use application/client IDs, not principal/object IDs. Empty accepts any application that obtains a valid token for this API. |

The deployment tenant is the trusted token issuer, so deploy in the tenant that
owns the API registration. If the caller list is empty, restrict access through
the API registration, for example by requiring app-role assignment.

No app registration or client secret is created. Configure token acquisition,
consent/app roles and application authorization for the actual callers.
The issuer is tenant-specific Entra v2.0; configure the API registration and
callers to request compatible v2 access tokens for one of the accepted audiences.
Private Endpoint alone is not authentication. Function-level keys/authLevel
and Easy Auth are separate layers; agree the application behavior explicitly.

FTP and both SCM/FTP basic publishing credentials are disabled. Use an approved
Entra-authenticated publishing method with a private-network-connected runner.
The runner must resolve/reach the app and SCM private hostnames, and storage or
Key Vault data endpoints if its publishing/secret workflow uses them. It also
needs approved Entra and ARM access. Public hosted runners are not assumed to
have this connectivity. Build/zip/package conventions depend on the missing
app source; no application package, remote build, triggers or `host.json` are
invented here. Add application-specific settings with code/config deployment,
preserving all infrastructure-owned settings.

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
deletes/replacements, network changes or any public/key-auth enablement beyond
the explicitly approved Azure Files shared-key requirement. No Azure operations
are authorized by these instructions.

## Acceptance and rollback

Verify from actual private clients and the publishing runner:

- Endpoint connections are approved; app and SCM hostnames resolve to their PE,
  and storage/vault hostnames resolve through the hub to the intended PEs.
- HTTPS app/SCM and storage/vault access work privately; unauthorized callers
  and public-network requests fail. Approved Entra tokens pass authorization.
- Content mount, host startup, restart and code publishing work without public
  access, publishing passwords or validation-skip flags.
- Each real trigger/binding and Durable workflow, if present, works with its
  approved identity roles; test scale-out to approved capacity and zone behavior.
- Application telemetry arrives in the intended Insights/workspace via AMPLS.
  Verify separately approved diagnostics and alerts independently.

Use last-known-good code/configuration for application rollback. For an
infrastructure rollback, review a what-if of the previous approved template and
the same names/IDs; never switch public access on automatically. Retain storage
data, file shares and vault secrets. Vault purge protection deliberately blocks
early permanent deletion. Any cleanup requires separate ownership/dependency
review and approval; never delete shared hub resources.

Local compilation does not validate resource availability, RBAC propagation,
platform DNS, actual storage content validation or runtime acceptance.
The generated ARM file must be regenerated after source changes.

## Sources and API compatibility

This adapts the structure of Microsoft's private Functions/Storage quickstart,
not any DEV export, while removing its VNet/DNS creation and public defaults.
Pinned stable API versions are Web/Network `2025-03-01`, Storage `2025-06-01`,
Vault `2025-05-01`, Insights `2020-02-02` and Authorization `2022-04-01`.
These supported versions are pinned for compatibility with the available
Bicep type bundle rather than selecting newer 2026 schemas blindly.
`outboundVnetRouting.allTraffic` and `contentShareTraffic` are included in the
selected Web schema and checked by local compilation.

- [Microsoft private Functions/Storage example](https://github.com/Azure/azure-quickstart-templates/tree/master/quickstarts/microsoft.web/function-app-private-endpoints-storage-private-endpoints)
- [Secured Functions storage](https://learn.microsoft.com/azure/azure-functions/configure-networking-how-to)
- [Functions connections and identity roles](https://learn.microsoft.com/azure/azure-functions/manage-connections)
- [Outbound application/configuration routing](https://learn.microsoft.com/azure/app-service/configure-vnet-integration-routing)
- [App Service private endpoints and SCM DNS](https://learn.microsoft.com/azure/app-service/overview-private-endpoint)
- [Functions zone redundancy](https://learn.microsoft.com/azure/azure-functions/functions-zone-redundancy)
- [Web sites schema](https://learn.microsoft.com/azure/templates/microsoft.web/2025-03-01/sites)
- [Entra authentication schema](https://learn.microsoft.com/azure/templates/microsoft.web/sites/config-authsettingsv2)
