import json
from pathlib import Path
import re
import tempfile
import unittest

from test_templates import nested_template, parameter_value, run_bicep, template_resources


ROOT = Path(__file__).resolve().parents[1]
INFRA = ROOT / "infra"


def resource(template, resource_type):
    return next(r for r in template_resources(template) if r["type"] == resource_type)


def all_resources(template):
    for item in template_resources(template):
        yield item
        child = item.get("properties", {}).get("template")
        if child:
            yield from all_resources(child)


class FunctionInfrastructureTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        result = run_bicep("build", INFRA / "main.bicep", "--stdout")
        if result.returncode:
            raise AssertionError(result.stderr)
        cls.template = json.loads(result.stdout)
        cls.app = nested_template(cls.template, "functionApp")
        cls.storage = nested_template(cls.template, "storage")
        cls.vault = nested_template(cls.template, "vault")
        cls.endpoint = nested_template(cls.template, "functionEndpoint")

    def test_existing_hub_resources_are_not_modified(self):
        prohibited = {
            "Microsoft.Network/virtualNetworks",
            "Microsoft.Network/virtualNetworks/subnets",
            "Microsoft.Network/privateDnsZones",
            "Microsoft.Network/privateDnsZones/virtualNetworkLinks",
            "Microsoft.Network/routeTables",
            "Microsoft.Network/networkSecurityGroups",
            "Microsoft.Insights/privateLinkScopes",
            "Microsoft.Insights/components",
            "Microsoft.OperationalInsights/workspaces",
        }
        for item in all_resources(self.template):
            if not item.get("existing", False):
                self.assertNotIn(item["type"], prohibited)

    def test_public_access_and_publishing_cannot_be_enabled_by_parameters(self):
        for template, kind in (
            (self.app, "Microsoft.Web/sites"),
            (self.storage, "Microsoft.Storage/storageAccounts"),
            (self.vault, "Microsoft.KeyVault/vaults"),
        ):
            with self.subTest(kind=kind):
                self.assertEqual(resource(template, kind)["properties"]["publicNetworkAccess"], "Disabled")
        app = resource(self.app, "Microsoft.Web/sites")
        self.assertTrue(app["properties"]["httpsOnly"])
        self.assertEqual(app["identity"]["type"], "SystemAssigned")
        config = app["properties"]["siteConfig"]
        self.assertEqual(config["ftpsState"], "Disabled")
        self.assertEqual(config["minTlsVersion"], "1.2")
        self.assertEqual(config["scmMinTlsVersion"], "1.2")
        policies = [r for r in template_resources(self.app) if r["type"].endswith("/basicPublishingCredentialsPolicies")]
        self.assertEqual(len(policies), 2)
        self.assertTrue(all(r["properties"]["allow"] is False for r in policies))

    def test_incoming_authentication_is_managed_separately(self):
        for template in (self.template, self.app):
            for name in (
                "authenticationClientId", "authenticationTenantId",
                "allowedAudiences", "allowedCallerApplicationIds",
            ):
                self.assertNotIn(name, template["parameters"])
        self.assertFalse(any(
            item["type"] == "Microsoft.Web/sites/config"
            and "authsettings" in item["name"].lower()
            for item in all_resources(self.template)
        ))
        inputs = self.template["resources"]["functionApp"]["properties"]["parameters"]
        self.assertNotIn("authenticationClientId", inputs)
        self.assertNotIn("allowedCallerApplicationIds", inputs)

    def test_key_free_blob_package_and_private_storage(self):
        app = resource(self.app, "Microsoft.Web/sites")["properties"]
        self.assertEqual(app["outboundVnetRouting"], {
            "allTraffic": "[parameters('routeAllOutboundTraffic')]",
        })
        settings = json.dumps(app["siteConfig"]["appSettings"])
        for setting in (
            "AzureWebJobsStorage__credential", "managedidentity",
            "AzureWebJobsStorage__blobServiceUri", "AzureWebJobsStorage__queueServiceUri",
            "AzureWebJobsStorage__tableServiceUri", "WEBSITE_RUN_FROM_PACKAGE",
            "WEBSITE_RUN_FROM_PACKAGE_BLOB_MI_RESOURCE_ID", "SystemAssigned",
        ):
            self.assertIn(setting, settings)
        self.assertNotIn("WEBSITE_SKIP_CONTENTSHARE_VALIDATION", settings)
        self.assertNotIn("WEBSITE_CONTENT", settings)
        serialized = json.dumps(self.template)
        self.assertNotIn("listKeys", serialized)
        self.assertNotIn("AccountKey=", serialized)
        self.assertFalse(any("/fileServices" in item["type"] for item in all_resources(self.template)))
        for name in ("privateDnsZoneResourceIds", "privateEndpointNames"):
            self.assertNotIn("file", self.template["parameters"][name]["properties"])
        self.assertNotIn("contentShareName", self.template["parameters"])
        self.assertNotIn("contentShareResourceId", self.template["outputs"])
        self.assertIn("deploymentPackageUrl", self.template["outputs"])
        package = self.template["resources"]["functionApp"]["properties"]["parameters"]["deploymentPackageUrl"]["value"]
        self.assertIn("deploymentPackageUrl", package)
        account = resource(self.storage, "Microsoft.Storage/storageAccounts")
        self.assertEqual(account["condition"], "[not(parameters('useExisting'))]")
        self.assertFalse(account["properties"]["allowSharedKeyAccess"])
        self.assertFalse(account["properties"]["allowBlobPublicAccess"])
        container = resource(self.storage, "Microsoft.Storage/storageAccounts/blobServices/containers")
        self.assertIn(".allowSharedKeyAccess, false()", container["properties"]["publicAccess"])
        self.assertIn("'None'", container["properties"]["publicAccess"])
        self.assertIn("fail(", container["properties"]["publicAccess"])
        self.assertIn("Microsoft.Storage/storageAccounts", json.dumps(container["dependsOn"]))
        roles = nested_template(self.template, "storageRoles")["variables"]["roles"]
        self.assertEqual(set(roles), {
            "Storage Blob Data Owner", "Storage Queue Data Contributor", "Storage Table Data Contributor",
        })
        for item in (self.template, self.app, self.storage):
            for output in item.get("outputs", {}).values():
                self.assertNotIn("listKeys", json.dumps(output))
                self.assertNotIn("ConnectionString", json.dumps(output))

    def test_existing_storage_encryption_flag_can_be_absent(self):
        container = resource(self.storage, "Microsoft.Storage/storageAccounts/blobServices/containers")
        for expression in (
            container["properties"]["publicAccess"],
            self.storage["outputs"]["resourceId"]["value"],
        ):
            with self.subTest(expression=expression):
                self.assertNotIn(".encryption.requireInfrastructureEncryption", expression)
                self.assertIn(
                    "or(not(parameters('requireInfrastructureEncryption')), coalesce(tryGet("
                    "reference(resourceId('Microsoft.Storage/storageAccounts', parameters('name')), "
                    "'2025-06-01').encryption, 'requireInfrastructureEncryption'), false()))",
                    expression,
                )

    def test_cross_subscription_endpoints_and_dns_ownership(self):
        for name in ("storageEndpoints", "vaultEndpoint", "functionEndpoint"):
            module = self.template["resources"][name]
            self.assertEqual(module["subscriptionId"], "[variables('endpointParts')[2]]")
            self.assertEqual(module["resourceGroup"], "[parameters('privateEndpointResourceGroupName')]")
            self.assertEqual(module["properties"]["parameters"]["createDnsZoneGroup"]["value"], "[parameters('createPrivateDnsZoneGroups')]")
        storage = self.template["resources"]["storage"]
        self.assertEqual(storage["subscriptionId"], "[variables('storageSubscription')]")
        self.assertEqual(storage["resourceGroup"], "[variables('storageResourceGroup')]")
        endpoint = resource(self.endpoint, "Microsoft.Network/privateEndpoints")
        self.assertIn("manualApproval", endpoint["properties"]["manualPrivateLinkServiceConnections"])
        dns_group = resource(self.endpoint, "Microsoft.Network/privateEndpoints/privateDnsZoneGroups")
        self.assertEqual(dns_group["condition"], "[parameters('createDnsZoneGroup')]")

    def test_preparation_pass_and_private_storage_order(self):
        for name in ("functionApp", "functionEndpoint", "storageRoles"):
            self.assertEqual(self.template["resources"][name]["condition"], "[parameters('deployFunctionApp')]")
        dependencies = self.template["resources"]["functionApp"]["dependsOn"]
        self.assertIn("storageEndpoints", dependencies)
        self.assertIn("vaultEndpoint", dependencies)
        self.assertIn("functionApp", self.template["resources"]["storageRoles"]["dependsOn"])
        self.assertNotIn("condition", self.template["resources"]["storage"])

    def test_subnets_share_one_case_insensitive_vnet_reference_collection(self):
        vnets = [r for r in template_resources(self.template)
                 if r["type"] == "Microsoft.Network/virtualNetworks"]
        self.assertEqual(len(vnets), 1)
        self.assertTrue(vnets[0]["existing"])
        self.assertEqual(vnets[0]["copy"]["count"], "[length(variables('vnetResourceIds'))]")
        self.assertEqual(self.template["variables"]["vnetResourceIds"],
                         "[union(createArray(toLower(join(take(variables('integrationParts'), 9), '/'))), "
                         "createArray(toLower(join(take(variables('endpointParts'), 9), '/'))))]")
        for field, part in (("subscriptionId", 2), ("resourceGroup", 4), ("name", 8)):
            self.assertEqual(vnets[0][field],
                             f"[split(variables('vnetResourceIds')[copyIndex()], '/')[{part}]]")
        subnet = self.template["resources"]["integrationSubnet"]
        self.assertIn("variables('vnetResourceIds')[0]", subnet["name"])
        for name in ("storageEndpoints", "vaultEndpoint", "functionEndpoint"):
            location = self.template["resources"][name]["properties"]["parameters"]["location"]["value"]
            self.assertEqual(location,
                             "[reference(format('vnets[{0}]', sub(length(variables('vnetResourceIds')), 1)), "
                             "'2025-03-01', 'full').location]")

    def test_only_optional_inputs_have_defaults(self):
        defaults = {k: v["defaultValue"] for k, v in self.template["parameters"].items() if "defaultValue" in v}
        self.assertEqual(defaults, {
            "tags": {},
            "storagePrivateEndpointServices": ["blob", "queue", "table"],
            "existingStorageAccountResourceId": "",
            "storageAccountName": "",
            "storageSkuName": "",
            "existingApplicationInsightsResourceId": "",
        })

    def test_storage_sku_and_package_container(self):
        subscription = "00000000-0000-0000-0000-000000000003"
        existing = f"/subscriptions/{subscription}/resourceGroups/reuse-rg/providers/Microsoft.Storage/storageAccounts/reusedstorage"
        example = (INFRA / "main.prod.bicepparam").read_text(encoding="utf-8").replace("using './main.bicep'", "using '../main.bicep'")
        for placeholder in ("<networkSubscriptionId>", "<dnsSubscriptionId>"):
            example = example.replace(placeholder, subscription)
        new_storage = "param storageAccountName = 'replacefunctionstorage'\nparam storageSkuName = 'Standard_ZRS'\n"
        cases = (
            ("reuse", f"param existingStorageAccountResourceId = '{existing}'\n", None),
            ("missing-sku", "param storageAccountName = 'replacefunctionstorage'\n", "Select storageSkuName"),
        )
        with tempfile.TemporaryDirectory(prefix=".test-", dir=INFRA) as folder:
            for name, storage, error in cases:
                with self.subTest(name=name):
                    path = Path(folder) / f"{name}.bicepparam"
                    path.write_text(example.replace(new_storage, storage), encoding="utf-8")
                    result = run_bicep(
                        "snapshot", path,
                        "--subscription-id", "00000000-0000-0000-0000-000000000001",
                        "--tenant-id", "00000000-0000-0000-0000-000000000002",
                        "--resource-group", "rg-offline", "--location", "swedencentral",
                        "--deployment-name", "offline-check",
                    )
                    if error:
                        self.assertNotEqual(result.returncode, 0)
                        self.assertIn(error, result.stderr)
                        continue
                    self.assertEqual(result.returncode, 0, result.stderr)
                    ids = [r["id"] for r in json.loads(path.with_suffix(".snapshot.json").read_text(encoding="utf-8"))["predictedResources"]]
                    self.assertNotIn(existing, ids)
                    self.assertFalse(any(i.endswith("/storageAccounts/replacefunctionstorage") for i in ids))
                    self.assertIn(f"{existing}/blobServices/default/containers/function-packages", ids)
                    self.assertFalse(any("/fileServices/" in i for i in ids))
                    for service in ("blob", "queue", "table"):
                        self.assertTrue(any(i.endswith(f"/privateEndpoints/replace-pe-{service}") for i in ids))

    def test_selective_storage_endpoints_and_required_inputs(self):
        parameter = self.template["parameters"]["storagePrivateEndpointServices"]
        self.assertEqual(parameter["type"], "array")
        # Top-level allowedValues makes the portal submit a scalar dropdown value.
        self.assertNotIn("allowedValues", parameter)
        cases = (
            ("skip-all", [], None, None),
            ("table-only", ["table"], None, None),
            ("unsupported-service", ["file"], None, "supports only blob, queue and table"),
            ("mixed-unsupported-service", ["blob", "invalid"], None, "supports only blob, queue and table"),
            ("missing-zone", ["table"], "zone", "Supply the existing private DNS zone ARM ID"),
            ("missing-name", ["table"], "name", "privateEndpointNames.table"),
            ("duplicate-service", ["table", "table"], None, "must not contain duplicate services"),
            ("duplicate-name", ["table"], "duplicate-name", "must be distinct"),
        )
        self._check_storage_endpoint_cases(cases)

    def test_storage_endpoint_review_regressions(self):
        self._check_storage_endpoint_cases((
            ("skip-all-with-app", [], "deploy-app", None),
            ("missing-multiple-names", ["blob", "queue"], "multiple-names", "requires an explicit resource name"),
            ("duplicate-name", ["table"], "duplicate-name", "must be distinct"),
        ))

    def _check_storage_endpoint_cases(self, cases):
        example = (INFRA / "main.prod.bicepparam").read_text(encoding="utf-8").replace(
            "using './main.bicep'", "using '../main.bicep'"
        )
        for placeholder in ("<networkSubscriptionId>", "<dnsSubscriptionId>"):
            example = example.replace(placeholder, "00000000-0000-0000-0000-000000000003")
        with tempfile.TemporaryDirectory(prefix=".test-", dir=INFRA) as folder:
            for name, services, mutation, error in cases:
                with self.subTest(name=name):
                    parameters = example.replace(
                        "param storagePrivateEndpointServices = ['blob', 'queue', 'table']",
                        "param storagePrivateEndpointServices = [" + ", ".join(f"'{s}'" for s in services) + "]",
                    )
                    parameters = re.sub(
                        r"^  (blob|queue|table):.*\n",
                        lambda match: match.group(0) if match.group(1) in services else "",
                        parameters,
                        flags=re.MULTILINE,
                    )
                    if mutation == "zone":
                        parameters = re.sub(r"^  table: '/subscriptions/.*\n", "", parameters, flags=re.MULTILINE)
                        # Snapshot leaves environment().suffixes.storage unresolved.
                        probe = dict(self.template, variables=dict(
                            self.template["variables"], storageSuffix="core.windows.net",
                        ), resources={
                            "zoneProbe": {
                                "type": "Microsoft.Network/privateDnsZones",
                                "apiVersion": "2024-06-01",
                                "name": "[last(split(variables('zones').table, '/'))]",
                                "location": "global",
                            },
                        }, outputs={})
                        (Path(folder) / "zones.json").write_text(json.dumps(probe), encoding="utf-8")
                        parameters = parameters.replace("using '../main.bicep'", "using './zones.json'")
                    elif mutation == "name":
                        parameters = parameters.replace("  table: 'replace-pe-table'\n", "")
                    elif mutation == "duplicate-name":
                        parameters = parameters.replace("table: 'replace-pe-table'", "table: 'REPLACE-PE-VAULT'")
                    elif mutation == "multiple-names":
                        parameters = re.sub(r"^  (blob|queue): 'replace-pe-.*\n", "", parameters, flags=re.MULTILINE)
                    elif mutation == "deploy-app":
                        parameters = parameters.replace("param deployFunctionApp = false", "param deployFunctionApp = true")
                    path = Path(folder) / f"{name}.bicepparam"
                    path.write_text(parameters, encoding="utf-8")
                    result = run_bicep(
                        "snapshot", path,
                        "--subscription-id", "00000000-0000-0000-0000-000000000001",
                        "--tenant-id", "00000000-0000-0000-0000-000000000002",
                        "--resource-group", "rg-offline", "--location", "swedencentral",
                        "--deployment-name", "offline-check",
                    )
                    if error:
                        self.assertNotEqual(result.returncode, 0)
                        self.assertIn(error, result.stderr)
                        continue
                    self.assertEqual(result.returncode, 0, result.stderr)
                    snapshot = json.loads(path.with_suffix(".snapshot.json").read_text(encoding="utf-8"))
                    resources = snapshot["predictedResources"]
                    endpoint_ids = [r["id"] for r in resources if "/privateEndpoints/" in r["id"]
                                    and "/privateDnsZoneGroups/" not in r["id"]]
                    expected = {"replace-pe-vault"} | {f"replace-pe-{s}" for s in services}
                    if mutation == "deploy-app":
                        expected.add("replace-pe-function")
                        self.assertTrue(any(r["type"] == "Microsoft.Web/sites" for r in resources))
                        self.assertEqual(snapshot["outputs"]["storagePrivateEndpointResourceIds"], [])
                    self.assertEqual({i.rsplit("/", 1)[-1] for i in endpoint_ids}, expected)
                    for item in resources:
                        if "/privateEndpoints/" in item["id"]:
                            self.assertIn("/subscriptions/00000000-0000-0000-0000-000000000003/", item["id"])
                    for service in {"blob", "queue", "table"} - set(services):
                        self.assertNotIn(f"privatelink.{service}.", json.dumps(resources))

    def test_package_path_validation_rejects_urls_and_credentials(self):
        cases = (
            ("function-packages/releases/App-1.0.zip", True),
            ("Bad_Container/app.zip", False),
            ("function-packages", False),
            ("function-packages/app.zip?sig=not-a-real-token", False),
            ("function-packages/../app.zip", False),
            ("https://example.blob.core.windows.net/packages/app.zip", False),
        )
        with tempfile.TemporaryDirectory(prefix=".test-", dir=INFRA) as folder:
            path = Path(folder) / "package.bicepparam"
            for value, valid in cases:
                with self.subTest(value=value):
                    path.write_text(
                        "using none\n"
                        "import { checkedPackageBlobPath } from '../modules/input-validation.bicep'\n"
                        f"param result = checkedPackageBlobPath('{value}')\n",
                        encoding="utf-8",
                    )
                    result = run_bicep("build-params", path, "--stdout")
                    if valid:
                        self.assertEqual(result.returncode, 0, result.stderr)
                        self.assertEqual(parameter_value(result), value)
                    else:
                        self.assertNotEqual(result.returncode, 0)
                        self.assertIn("Supply deploymentPackageBlobPath", result.stderr)

    def test_portal_runtime_choices_match_validated_worker_versions(self):
        with tempfile.TemporaryDirectory(prefix=".test-", dir=INFRA) as folder:
            path = Path(folder) / "runtime.bicepparam"
            prefix = "using none\nimport { workerVersions, checkedRuntimeVersion } from '../modules/input-validation.bicep'\n"
            path.write_text(prefix + "param result = flatten(map(items(workerVersions), w => "
                            "map(w.value, v => checkedRuntimeVersion('Linux', w.key, v))))\n", encoding="utf-8")
            result = run_bicep("build-params", path, "--stdout")
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertEqual(set(parameter_value(result)), set(self.template["parameters"]["runtimeVersion"]["allowedValues"]))
            for args, message in (
                ("'Windows', 'python', '3.12'", "Python Functions require Linux"),
                ("'Linux', 'node', '3.12'", "Invalid runtimeVersion for node"),
            ):
                with self.subTest(args=args):
                    path.write_text(prefix + f"param result = checkedRuntimeVersion({args})\n", encoding="utf-8")
                    result = run_bicep("build-params", path, "--stdout")
                    self.assertNotEqual(result.returncode, 0)
                    self.assertIn(message, result.stderr)

    def test_subnet_and_dns_id_validation(self):
        vnet = "/subscriptions/<networkSub>/resourceGroups/<networkRg>/providers/Microsoft.Network/virtualNetworks/hub"
        zone = "/subscriptions/<dnsSub>/resourceGroups/<dnsRg>/providers/Microsoft.Network/privateDnsZones/privatelink.azurewebsites.net"
        cases = (
            (f"subnetId('{vnet}/subnets/functions')", f"{vnet}/subnets/functions"),
            (f"zoneId('{zone}', 'privatelink.azurewebsites.net')", zone),
            ("subnetId('')", None),
            (f"subnetId('{vnet}')", None),
            (f"subnetId('{vnet}/subnets/')", None),
            (f"zoneId('{zone}', 'privatelink.vaultcore.azure.net')", None),
        )
        with tempfile.TemporaryDirectory(prefix=".test-", dir=INFRA) as folder:
            path = Path(folder) / "case.bicepparam"
            for expression, expected in cases:
                with self.subTest(expression=expression):
                    path.write_text(
                        "using none\n"
                        "import { subnetId, zoneId } from '../modules/input-validation.bicep'\n"
                        f"param result = {expression}\n",
                        encoding="utf-8",
                    )
                    result = run_bicep("build-params", path, "--stdout")
                    if expected is None:
                        self.assertNotEqual(result.returncode, 0)
                    else:
                        self.assertEqual(result.returncode, 0, result.stderr)
                        self.assertEqual(parameter_value(result), expected)

    def test_parameter_example_and_generated_artifact(self):
        result = run_bicep("build-params", INFRA / "main.prod.bicepparam", "--stdout")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.template, json.loads((INFRA / "azuredeploy.json").read_text(encoding="utf-8")))


if __name__ == "__main__":
    unittest.main()
