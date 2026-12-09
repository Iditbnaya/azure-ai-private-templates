import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest
from uuid import UUID


ROOT = Path(__file__).resolve().parents[1]
BICEP = ROOT / "bicep"
OUTPUTS = {
    "existingVnetResourceId",
    "vnetAddressPrefix",
    "agentSubnetPrefix",
    "peSubnetPrefix",
    "aiSearchResourceId",
    "azureStorageAccountResourceId",
    "azureCosmosDBAccountResourceId",
    "dnsZonesSubscriptionId",
}


def bicep_cli():
    executable = shutil.which("bicep")
    if executable:
        return executable
    config = Path(os.environ.get("AZURE_CONFIG_DIR", Path.home() / ".azure"))
    executable = config / "bin" / ("bicep.exe" if os.name == "nt" else "bicep")
    if not executable.is_file():
        raise RuntimeError("Install Bicep CLI or run 'az bicep install' first.")
    return str(executable)


def run_bicep(*args):
    return subprocess.run(
        [bicep_cli(), *map(str, args)],
        capture_output=True,
        text=True,
        check=False,
        cwd=ROOT,
        timeout=120,
    )


def template_resources(template):
    resources = template["resources"]
    return resources.values() if isinstance(resources, dict) else resources


def nested_template(template, name):
    resources = template["resources"]
    if isinstance(resources, dict) and name in resources:
        deployment = resources[name]
    else:
        deployments = [r for r in template_resources(template) if r["type"] == "Microsoft.Resources/deployments"]
        deployment = deployments[0] if len(deployments) == 1 else next(r for r in deployments if r["name"] == name)
    return deployment["properties"]["template"]


def parameter_value(result):
    return json.loads(json.loads(result.stdout)["parametersJson"])["parameters"]["result"]["value"]


class TemplateTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.templates = {}
        for name in ("prerequisites", "main"):
            result = run_bicep("build", BICEP / f"{name}.bicep", "--stdout")
            if result.returncode:
                raise AssertionError(result.stderr)
            cls.templates[name] = json.loads(result.stdout)

    def evaluate(self, expression):
        with tempfile.TemporaryDirectory(prefix=".test-", dir=BICEP) as folder:
            path = Path(folder) / "case.bicepparam"
            path.write_text(
                "using none\n"
                "import { checkedNetwork, checkedResourceName, dnsZoneId, checkedResourceId, "
                "checkedSearchName, checkedStorageName, checkedCosmosName, checkedFoundryAccountName, "
                "checkedProjectName, checkedCapabilityHostName, checkedNetworkName } "
                "from '../modules-network-secured/deployment-functions.bicep'\n"
                f"param result = {expression}\n",
                encoding="utf-8",
            )
            return run_bicep("build-params", path, "--stdout")

    def snapshot(self, overrides="", example="prerequisites.prod.bicepparam", source="prerequisites.bicep", expected_error=None):
        with tempfile.TemporaryDirectory(prefix=".test-", dir=BICEP) as folder:
            path = Path(folder) / "case.bicepparam"
            inheritance = f"extends '../{example}'\n" if example else ""
            path.write_text(
                f"using '../{source}'\n{inheritance}{overrides}\n",
                encoding="utf-8",
            )
            result = run_bicep(
                "snapshot", path,
                "--subscription-id", str(UUID(int=0)),
                "--tenant-id", str(UUID(int=0)),
                "--resource-group", "rg-offline",
                "--location", "swedencentral",
                "--deployment-name", "offline-check",
            )
            snapshot_path = path.with_suffix(".snapshot.json")
            if expected_error:
                evidence = result.stderr
                if snapshot_path.is_file():
                    evidence += snapshot_path.read_text(encoding="utf-8")
                    self.assertTrue(result.returncode or json.loads(snapshot_path.read_text(encoding="utf-8"))["diagnostics"])
                else:
                    self.assertNotEqual(result.returncode, 0, evidence)
                self.assertIn(expected_error, evidence)
                return
            self.assertEqual(result.returncode, 0, result.stderr)
            snapshot = json.loads(snapshot_path.read_text(encoding="utf-8"))
            self.assertEqual(snapshot["diagnostics"], [])
            return snapshot

    def test_network_validation(self):
        result = self.evaluate("checkedNetwork('10.77.0.0/23', '10.77.0.0/24', '10.77.1.0/26')")
        self.assertEqual(result.returncode, 0, result.stderr)
        value = parameter_value(result)
        self.assertEqual(value["agent"], "10.77.0.0/24")
        for vnet, agent, pe in (
            ("10.77.0.0/23", "10.77.0.0/24", "10.77.0.64/26"),
            ("10.77.0.0/23", "10.78.0.0/24", "10.77.1.0/26"),
            ("10.77.0.0/23", "10.77.0.1/24", "10.77.1.0/26"),
            ("10.77.0.0/23", "10.77.0.0/28", "10.77.1.0/26"),
            ("fd00::/48", "fd00::/64", "fd00:0:0:1::/64"),
        ):
            with self.subTest(agent=agent, pe=pe):
                result = self.evaluate(f"checkedNetwork('{vnet}', '{agent}', '{pe}')")
                self.assertNotEqual(result.returncode, 0, result.stdout)
                self.assertIn("Error", result.stderr)

    def test_dns_scope_and_mapping_validation(self):
        zone = "privatelink.search.windows.net"
        zone_id = f"/subscriptions/<subscriptionId>/resourceGroups/<dnsResourceGroup>/providers/Microsoft.Network/privateDnsZones/{zone}"
        result = self.evaluate(f"dnsZoneId('{zone}', '{zone_id}', '', '<subscriptionId>', '<resourceGroup>')")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(parameter_value(result), zone_id)
        for zone_name, subscription, legacy_rg in (
            ("privatelink.documents.azure.com", "<subscriptionId>", ""),
            (zone, "<differentSubscription>", ""),
            (zone, "<subscriptionId>", "<differentResourceGroup>"),
        ):
            with self.subTest(zone=zone_name, subscription=subscription):
                result = self.evaluate(
                    f"dnsZoneId('{zone_name}', '{zone_id}', '{legacy_rg}', '{subscription}', '<resourceGroup>')"
                )
                self.assertNotEqual(result.returncode, 0, result.stdout)
                self.assertIn("DNS zone ID must match", result.stderr)

    def test_explicit_names_and_invalid_ids(self):
        result = self.evaluate("checkedResourceName('My-Custom_VNet.01', 'vnetName')")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(parameter_value(result), "My-Custom_VNet.01")
        for expression in (
            "checkedResourceName('', 'accountName')",
            "checkedResourceName('   ', 'projectName')",
            "checkedResourceName(' name ', 'vnetName')",
            "checkedResourceId('not-an-arm-id', 'Microsoft.Network/virtualNetworks')",
        ):
            with self.subTest(expression=expression):
                result = self.evaluate(expression)
                self.assertNotEqual(result.returncode, 0, result.stdout)
                self.assertIn("Error", result.stderr)

    def test_service_name_rules(self):
        valid = [
            ("checkedSearchName", "ab"),
            ("checkedSearchName", "a" * 60),
            ("checkedSearchName", "ai-search-demo"),
            ("checkedStorageName", "a12"),
            ("checkedStorageName", "a" * 24),
            ("checkedCosmosName", "abc"),
            ("checkedCosmosName", "a" * 44),
            ("checkedFoundryAccountName", "Ab"),
            ("checkedFoundryAccountName", "A" * 64),
            ("checkedProjectName", "P1"),
            ("checkedProjectName", "P" * 64),
            ("checkedCapabilityHostName", "a"),
            ("checkedCapabilityHostName", "a" * 255),
        ]
        expressions = [f"{function}('{value}')" for function, value in valid]
        expressions += [
            "checkedNetworkName('My.Custom-VNet_', 'vnetName', 2, 64)",
            "checkedNetworkName('a', 'agentSubnetName', 1, 80)",
            f"checkedNetworkName('{'a' * 80}', 'routeTableName', 1, 80)",
        ]
        result = self.evaluate("[" + ", ".join(expressions) + "]")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(parameter_value(result), [value for _, value in valid] + ["My.Custom-VNet_", "a", "a" * 80])

        invalid = [
            ("checkedSearchName", name)
            for name in ("AI-Search-demo", "a", "a" * 61, "-search", "a-search", "search-", "search--demo", "search_demo")
        ] + [
            ("checkedStorageName", "Storage123"),
            ("checkedStorageName", "st-demo"),
            ("checkedCosmosName", "Cosmos-demo"),
            ("checkedFoundryAccountName", "foundry_name"),
            ("checkedProjectName", "_project"),
            ("checkedCapabilityHostName", "agent.host"),
        ]
        for function, name in invalid:
            with self.subTest(function=function, name=name):
                result = self.evaluate(f"{function}('{name}')")
                self.assertNotEqual(result.returncode, 0, result.stdout)
                self.assertIn("must be", result.stderr)
        for name in ("-VNet", "VNet.", "a" * 65):
            with self.subTest(network_name=name):
                result = self.evaluate(f"checkedNetworkName('{name}', 'vnetName', 2, 64)")
                self.assertNotEqual(result.returncode, 0, result.stdout)
                self.assertIn("vnetName must be 2-64", result.stderr)

    def test_exact_outputs_and_private_subnets(self):
        for name, template in self.templates.items():
            with self.subTest(stage=name):
                self.assertEqual(set(template["outputs"]), OUTPUTS)
                network = nested_template(nested_template(template, "vnet"), "vnet-deployment")
                subnets = network["resources"]["virtualNetwork"]["properties"]["subnets"]
                self.assertEqual(len(subnets), 2)
                self.assertEqual(
                    subnets[0]["properties"]["delegations"][0]["properties"]["serviceName"],
                    "Microsoft.App/environments",
                )
                self.assertTrue(all(not s["properties"]["defaultOutboundAccess"] for s in subnets))
                self.assertEqual(subnets[1]["properties"]["privateEndpointNetworkPolicies"], "Disabled")

    def test_symbolic_dependencies_resolve(self):
        def check(template, path):
            resources = template["resources"]
            entries = resources.items() if isinstance(resources, dict) else enumerate(resources)
            for name, resource in entries:
                if isinstance(resources, dict):
                    for dependency in resource.get("dependsOn", []):
                        if not dependency.startswith("["):
                            with self.subTest(template=path, resource=name, dependency=dependency):
                                self.assertIn(dependency, set(resources))
                if resource["type"] == "Microsoft.Resources/deployments" and "template" in resource["properties"]:
                    check(resource["properties"]["template"], f"{path}/{name}")

        for stage, template in self.templates.items():
            check(template, stage)

    def test_stage_two_dependency_order(self):
        resources = self.templates["main"]["resources"]
        required = {
            "aiDependencies": {"validateExistingResources"},
            "privateEndpointAndDNS": {"aiAccount", "aiDependencies", "vnet"},
            "aiProject": {"aiAccount", "aiDependencies", "privateEndpointAndDNS"},
            "storageAccountRoleAssignment": {"aiDependencies", "aiProject", "privateEndpointAndDNS"},
            "cosmosAccountRoleAssignments": {"aiDependencies", "aiProject", "privateEndpointAndDNS"},
            "aiSearchRoleAssignments": {"aiDependencies", "aiProject", "privateEndpointAndDNS"},
            "addProjectCapabilityHost": {
                "aiProject", "privateEndpointAndDNS", "cosmosAccountRoleAssignments",
                "storageAccountRoleAssignment", "aiSearchRoleAssignments",
            },
            "storageContainersRoleAssignment": {"addProjectCapabilityHost", "formatProjectWorkspaceId"},
            "cosmosContainerRoleAssignments": {
                "addProjectCapabilityHost", "storageContainersRoleAssignment", "formatProjectWorkspaceId",
            },
        }
        for module, dependencies in required.items():
            with self.subTest(module=module):
                self.assertLessEqual(dependencies, set(resources[module].get("dependsOn", [])))

    def test_shared_baseline_and_dns_links(self):
        for name, template in self.templates.items():
            with self.subTest(stage=name):
                data = nested_template(template, "data" if name == "prerequisites" else "aiDependencies")
                resources = data["resources"]
                self.assertEqual(resources["storage"]["properties"]["publicNetworkAccess"], "Disabled")
                self.assertFalse(resources["storage"]["properties"]["allowBlobPublicAccess"])
                self.assertEqual(resources["cosmosDB"]["properties"]["minimalTlsVersion"], "Tls12")
                self.assertEqual(resources["cosmosDB"]["properties"]["backupPolicy"]["type"], "Periodic")
                self.assertTrue(data["parameters"]["searchDisableLocalAuth"]["defaultValue"].startswith("["))
                self.assertFalse(data["parameters"]["storageAllowSharedKeyAccess"]["defaultValue"])
                self.assertEqual(data["parameters"]["cosmosDisableLocalAuth"]["defaultValue"], True)
                dns = nested_template(
                    template if name == "prerequisites" else nested_template(template, "privateEndpointAndDNS"),
                    "dns",
                )
                zone = nested_template(dns, "zones")
                link = next(r for r in zone["resources"] if r["type"] == "Microsoft.Network/privateDnsZones/virtualNetworkLinks")
                self.assertNotIn("condition", link)
                self.assertFalse(link["properties"]["registrationEnabled"])

    def test_storage_infrastructure_encryption_wiring(self):
        parameter = "storageRequireInfrastructureEncryption"
        expression = f"[parameters('{parameter}')]"
        for stage, module in (("prerequisites", "data"), ("main", "aiDependencies")):
            with self.subTest(stage=stage):
                template = self.templates[stage]
                self.assertTrue(template["parameters"][parameter]["defaultValue"])
                deployment = template["resources"][module]
                self.assertEqual(deployment["properties"]["parameters"][parameter]["value"], expression)
                data = nested_template(template, module)
                self.assertTrue(data["parameters"][parameter]["defaultValue"])
                encryption = data["resources"]["storage"]["properties"]["encryption"]
                self.assertEqual(encryption["keySource"], "Microsoft.Storage")
                self.assertEqual(encryption["requireInfrastructureEncryption"], expression)

    def test_storage_infrastructure_encryption_values(self):
        for enabled in (True, False):
            with self.subTest(enabled=enabled):
                snapshot = self.snapshot(f"param storageRequireInfrastructureEncryption = {str(enabled).lower()}")
                storage = next(
                    r for r in snapshot["predictedResources"]
                    if r["type"] == "Microsoft.Storage/storageAccounts"
                )
                self.assertEqual(storage["properties"]["encryption"]["requireInfrastructureEncryption"], enabled)
                self.assertEqual(storage["properties"]["publicNetworkAccess"], "Disabled")
                self.assertFalse(storage["properties"]["allowSharedKeyAccess"])

    def test_examples_compile(self):
        examples = (p for p in BICEP.glob("*.bicepparam") if not p.name.endswith(".local.bicepparam"))
        for path in sorted(examples):
            with self.subTest(example=path.name):
                result = run_bicep("build-params", path, "--stdout")
                self.assertEqual(result.returncode, 0, result.stderr)

    def test_portal_region_choices_and_name_fields(self):
        regions = self.templates["prerequisites"]["parameters"]["location"]["allowedValues"]
        self.assertGreater(len(regions), 1)
        template = self.templates["main"]
        self.assertEqual(template["parameters"]["location"]["allowedValues"], regions)
        for stage in self.templates.values():
            for removed in ("namingMode", "regionCode", "instance"):
                self.assertNotIn(removed, stage["parameters"])
        for field, module, resolved in (
            ("accountName", "aiAccount", "resolvedAccountName"),
            ("projectName", "aiProject", "resolvedProjectName"),
        ):
            with self.subTest(field=field):
                self.assertNotIn(f"{field}Override", template["parameters"])
                parameter = template["parameters"][field]
                self.assertNotIn("defaultValue", parameter)
                self.assertIn("Exact name", parameter["metadata"]["description"])
                self.assertIn(f"parameters('{field}')", template["variables"][resolved])
                deployment = template["resources"][module]
                self.assertEqual(
                    deployment["properties"]["parameters"][field]["value"],
                    f"[variables('{resolved}')]",
                )

        endpoints = nested_template(template, "privateEndpointAndDNS")
        endpoint_names = {
            r["name"] for r in template_resources(endpoints) if r["type"] == "Microsoft.Network/privateEndpoints"
        }
        for parameter in (
            "aiAccountPrivateEndpointName",
            "aiSearchPrivateEndpointName",
            "storagePrivateEndpointName",
            "cosmosDBPrivateEndpointName",
        ):
            self.assertNotIn("defaultValue", template["parameters"][parameter])
            self.assertIn(
                f"parameters('{parameter}')",
                template["resources"]["privateEndpointAndDNS"]["properties"]["parameters"][parameter]["value"],
            )
            self.assertIn(f"[parameters('{parameter}')]", endpoint_names)
        account = nested_template(template, "aiAccount")
        model = next(r for r in template_resources(account) if r["type"] == "Microsoft.CognitiveServices/accounts/deployments")
        self.assertIn("parameters('modelDeploymentName')", model["name"])
        self.assertEqual(model["properties"]["model"]["name"], "[parameters('modelName')]")

    def test_resolved_handoff_and_reused_dns_scope(self):
        zone = "privatelink.search.windows.net"
        dns_subscription = str(UUID(int=1))
        dns_rg = "rg-dns-offline"
        zone_id = f"/subscriptions/{dns_subscription}/resourceGroups/{dns_rg}/providers/Microsoft.Network/privateDnsZones/{zone}"
        snapshot = self.snapshot(
            "param vnetName = 'Custom-VNet.01'\n"
            "param agentSubnetName = 'Custom-Agents'\n"
            "param peSubnetName = 'Custom-Endpoints'\n"
            "param aiSearchName = 'custom-search-name'\n"
            "param azureStorageName = 'customstorage123'\n"
            "param cosmosDBName = 'custom-cosmos-name'\n"
            "param routeTableName = 'Custom-Route-Table'\n"
            "param firewallPrivateIp = '10.99.0.4'\n"
            "param dnsZoneLinkName = 'Custom-Link'\n"
            f"param dnsZonesSubscriptionId = '{dns_subscription}'\n"
            f"param dnsZoneResourceGroupName = '{dns_rg}'\n"
            f"param existingDnsZoneResourceIds = {{ '{zone}': '{zone_id}' }}\n"
            f"param dnsZoneLinkNames = {{ '{zone}': 'existing-link' }}\n"
            "param searchDisableLocalAuth = false\n"
            "param searchSemanticSearch = 'standard'\n"
            "param storageAllowSharedKeyAccess = true\n"
            "param storageNetworkAclBypass = 'Logging, Metrics'\n"
            "param cosmosDisableLocalAuth = false\n"
            "param cosmosZoneRedundant = true\n"
            "param cosmosBackupRetentionInHours = 48\n"
            "param cosmosBackupStorageRedundancy = 'Local'"
        )
        outputs = snapshot["outputs"]
        self.assertEqual(set(outputs), OUTPUTS)
        self.assertEqual(outputs["dnsZonesSubscriptionId"], dns_subscription)
        self.assertEqual(outputs["vnetAddressPrefix"], "10.77.0.0/23")
        for key, resource_type, name in (
            ("existingVnetResourceId", "Microsoft.Network/virtualNetworks", "Custom-VNet.01"),
            ("aiSearchResourceId", "Microsoft.Search/searchServices", "custom-search-name"),
            ("azureStorageAccountResourceId", "Microsoft.Storage/storageAccounts", "customstorage123"),
            ("azureCosmosDBAccountResourceId", "Microsoft.DocumentDB/databaseAccounts", "custom-cosmos-name"),
        ):
            self.assertEqual(
                outputs[key],
                f"/subscriptions/{UUID(int=0)}/resourceGroups/rg-offline/providers/{resource_type}/{name}",
            )
        resources = snapshot["predictedResources"]
        vnet = next(r for r in resources if r["type"] == "Microsoft.Network/virtualNetworks")
        self.assertEqual([s["name"] for s in vnet["properties"]["subnets"]], ["Custom-Agents", "Custom-Endpoints"])
        route = next(r for r in resources if r["type"] == "Microsoft.Network/routeTables")
        self.assertTrue(route["id"].endswith("/Custom-Route-Table"))
        self.assertEqual(vnet["properties"]["subnets"][0]["properties"]["routeTable"]["id"], route["id"])
        links = [r for r in resources if r["type"] == "Microsoft.Network/privateDnsZones/virtualNetworkLinks"]
        self.assertEqual(len(links), 3)
        # Offline snapshots cannot resolve environment().suffixes.storage for the Blob zone.
        cosmos_link = next(r for r in links if r["name"] == "privatelink.documents.azure.com/Custom-Link")
        self.assertEqual(cosmos_link["properties"]["virtualNetwork"]["id"], outputs["existingVnetResourceId"])
        self.assertFalse(any(r["id"] == zone_id for r in resources))
        link = next(r for r in resources if r["id"] == f"{zone_id}/virtualNetworkLinks/existing-link")
        self.assertEqual(link["properties"]["virtualNetwork"]["id"], outputs["existingVnetResourceId"])
        self.assertFalse(link["properties"]["registrationEnabled"])
        search = next(r for r in resources if r["type"] == "Microsoft.Search/searchServices")
        self.assertFalse(search["properties"]["disableLocalAuth"])
        self.assertEqual(search["properties"]["semanticSearch"], "standard")
        self.assertEqual(search["properties"]["authOptions"]["aadOrApiKey"]["aadAuthFailureMode"], "http401WithBearerChallenge")
        self.assertEqual(search["properties"]["publicNetworkAccess"], "disabled")
        storage = next(r for r in resources if r["type"] == "Microsoft.Storage/storageAccounts")
        self.assertTrue(storage["properties"]["allowSharedKeyAccess"])
        self.assertEqual(storage["properties"]["networkAcls"]["bypass"], "Logging, Metrics")
        self.assertEqual(storage["properties"]["publicNetworkAccess"], "Disabled")
        cosmos = next(r for r in resources if r["type"] == "Microsoft.DocumentDB/databaseAccounts")
        self.assertFalse(cosmos["properties"]["disableLocalAuth"])
        self.assertTrue(cosmos["properties"]["locations"][0]["isZoneRedundant"])
        backup = cosmos["properties"]["backupPolicy"]["periodicModeProperties"]
        self.assertEqual(backup["backupRetentionIntervalInHours"], 48)
        self.assertEqual(backup["backupStorageRedundancy"], "Local")

    def test_portal_artifacts_match_sources(self):
        for name, artifact in (("prerequisites", "prerequisites.json"), ("main", "azuredeploy.json")):
            with self.subTest(stage=name):
                self.assertEqual(self.templates[name], json.loads((BICEP / artifact).read_text(encoding="utf-8")))

    def test_missing_new_resource_name_fails(self):
        self.snapshot("param aiSearchName = ''", expected_error="aiSearchName must be 2-60")

    def test_invalid_search_name_rejected_in_template_inputs(self):
        self.snapshot("param aiSearchName = 'AI-Search-demo'", expected_error="aiSearchName must be 2-60 lowercase")
        for stage, module in (("prerequisites", "data"), ("main", "aiDependencies")):
            template = self.templates[stage]
            inputs = template["resources"][module]["properties"]["parameters"]
            for field, validator, maximum in (
                ("aiSearchName", "checkedSearchName", 60),
                ("azureStorageName", "checkedStorageName", 24),
                ("cosmosDBName", "checkedCosmosName", 44),
            ):
                self.assertIn(validator, json.dumps(inputs[field]))
                self.assertEqual(template["parameters"][field]["maxLength"], maximum)
                self.assertIn("lowercase", template["parameters"][field]["metadata"]["description"])

    def test_reused_data_resources_need_no_new_names(self):
        scope = f"/subscriptions/{UUID(int=1)}/resourceGroups/rg-existing/providers"
        ids = {
            "aiSearchID": f"{scope}/Microsoft.Search/searchServices/existing-search",
            "azureStorageId": f"{scope}/Microsoft.Storage/storageAccounts/existingstorage",
            "cosmosDBId": f"{scope}/Microsoft.DocumentDB/databaseAccounts/existing-cosmos",
        }
        snapshot = self.snapshot(
            "param location = 'swedencentral'\n"
            "param aiSearchName = ''\n"
            "param azureStorageName = ''\n"
            "param cosmosDBName = ''\n"
            "param aiSearchExists = true\n"
            "param azureStorageExists = true\n"
            "param cosmosDBExists = true\n"
            f"param aiSearchResourceId = '{ids['aiSearchID']}'\n"
            f"param azureStorageAccountResourceId = '{ids['azureStorageId']}'\n"
            f"param cosmosDBResourceId = '{ids['cosmosDBId']}'",
            example=None,
            source="modules-network-secured/standard-dependent-resources.bicep",
        )
        self.assertEqual(snapshot["predictedResources"], [])
        for output, resource_id in ids.items():
            self.assertEqual(snapshot["outputs"][output], resource_id)


if __name__ == "__main__":
    unittest.main()
