"""Static checks on the COMPILED template: the secure settings are really there.

Compiles bicep/main.bicep (needs `az bicep` or `bicep` on PATH; no Azure
sign-in, nothing is deployed) and walks every resource, including those inside
modules. Run with pytest, or plainly:  python tests/test_template.py
"""
import json
import shutil
import subprocess
from functools import lru_cache
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
MAIN = ROOT / "bicep" / "main.bicep"

# Parameters that cost money: each must exist and default to off/empty.
BILLABLE = {"enableSentinel": False, "enablePrivateEndpoints": False, "defenderPlans": []}

POLICIES = {
    "e56962a6-4747-49cd-b67b-bf8b01975c4c": "allowed locations",
    "871b6d14-10aa-478d-b590-94f262ecfa99": "require a tag",
    "4fa4b6c0-31ca-4c0d-b10d-24b96f62a751": "no public storage",
    "404c3081-a854-4457-ae30-26a93ef643f9": "secure transfer",
}
INTERNET = {"*", "internet", "0.0.0.0/0", "any"}
UNTAGGABLE = (
    "Microsoft.Resources/deployments", "Microsoft.Insights/diagnosticSettings",
    "Microsoft.Authorization/", "Microsoft.Security/", "Microsoft.Consumption/",
    "Microsoft.SecurityInsights/", "Microsoft.Storage/storageAccounts/blobServices",
    "Microsoft.Network/privateEndpoints/privateDnsZoneGroups",
)


@lru_cache(maxsize=1)
def template():
    az, bicep = shutil.which("az"), shutil.which("bicep")
    cmd = [bicep, "build", str(MAIN), "--stdout"] if bicep else [az, "bicep", "build", "--file", str(MAIN), "--stdout"]
    out = subprocess.run(cmd, capture_output=True, text=True, check=True).stdout
    return json.loads(out)


def resources(t=None):
    """Every resource in the template and its nested module templates."""
    t = t or template()
    rs = t["resources"]
    for r in (rs.values() if isinstance(rs, dict) else rs):
        yield r
        if r["type"] == "Microsoft.Resources/deployments":
            yield from resources(r["properties"]["template"])


def of_type(type_):
    found = [r for r in resources() if r["type"].lower() == type_.lower()]
    assert found, f"no {type_} in template"
    return found


# ------------------------------------------------------------------ storage

def test_storage_is_locked_down():
    for st in of_type("Microsoft.Storage/storageAccounts"):
        p = st["properties"]
        assert p["allowSharedKeyAccess"] is False
        assert p["allowBlobPublicAccess"] is False
        assert p["minimumTlsVersion"] == "TLS1_2"
        assert p["supportsHttpsTrafficOnly"] is True
        assert p["allowCrossTenantReplication"] is False
        assert p["networkAcls"]["defaultAction"] == "Deny"
        assert "Disabled" in p["publicNetworkAccess"]   # disabled unless an IP is listed


# ------------------------------------------------------------------ key vault

def test_key_vault_rbac_soft_delete_default_deny():
    for kv in of_type("Microsoft.KeyVault/vaults"):
        p = kv["properties"]
        assert p["enableRbacAuthorization"] is True
        assert p["enableSoftDelete"] is True
        assert p["networkAcls"]["defaultAction"] == "Deny"
        assert "Disabled" in p["publicNetworkAccess"]
        assert "enablePurgeProtection" in p["enablePurgeProtection"]  # driven by the opt-in param


def test_purge_protection_is_opt_in():
    assert template()["parameters"]["enablePurgeProtection"]["defaultValue"] is False


# ------------------------------------------------------------------ network

def test_every_subnet_has_an_nsg():
    for vnet in of_type("Microsoft.Network/virtualNetworks"):
        props = vnet["properties"]
        # A for-loop property compiles to properties.copy = [{"name": "subnets", "input": {...}}]
        items = props.get("subnets") or [c["input"] for c in props.get("copy", []) if c["name"] == "subnets"]
        assert items
        for s in items:
            assert "networkSecurityGroup" in s["properties"], s


def test_no_nsg_allows_inbound_from_internet():
    for nsg in of_type("Microsoft.Network/networkSecurityGroups"):
        rules = nsg["properties"]["securityRules"]
        for r in rules:
            p = r["properties"]
            src = {str(p.get("sourceAddressPrefix", "")).lower(), *map(str.lower, p.get("sourceAddressPrefixes", []))}
            if p["direction"] == "Inbound" and p["access"] == "Allow":
                assert not (src & INTERNET), r["name"]
        assert any(r["properties"]["access"] == "Deny" and r["properties"]["sourceAddressPrefix"] == "Internet"
                   for r in rules)


def test_no_public_ips_or_vms_in_baseline():
    types = {r["type"] for r in resources()}
    assert "Microsoft.Network/publicIPAddresses" not in types
    assert "Microsoft.Compute/virtualMachines" not in types


# ------------------------------------------------------------------ logging

def test_diagnostics_go_to_the_workspace():
    diags = of_type("Microsoft.Insights/diagnosticSettings")
    assert len(diags) >= 4      # activity log, key vault, blob, NSGs
    for d in diags:
        assert "workspaceId" in d["properties"]
    scoped = " ".join(str(d.get("scope", "")) for d in diags)
    for target in ("Microsoft.KeyVault/vaults", "blobServices", "Microsoft.Network/networkSecurityGroups"):
        assert target in scoped, target


def test_activity_log_exported_at_subscription_scope():
    top = template()["resources"]
    assert any(r["type"] == "Microsoft.Insights/diagnosticSettings" and "scope" not in r for r in top)


def test_workspace_retention_and_cap():
    assert template()["parameters"]["logRetentionDays"]["defaultValue"] >= 90
    law = of_type("Microsoft.OperationalInsights/workspaces")[0]["properties"]
    assert "workspaceCapping" in law
    assert law["features"]["disableLocalAuth"] is True


# ------------------------------------------------------------------ governance and cost

def test_policy_guardrails_assigned():
    assert len(of_type("Microsoft.Authorization/policyAssignments")) >= len(POLICIES)
    ids = json.dumps(template())   # definition IDs live in a module variable
    for pid, what in POLICIES.items():
        assert pid in ids, what


def test_budget_with_alerts():
    b = of_type("Microsoft.Consumption/budgets")[0]["properties"]
    assert b["timeGrain"] == "Monthly"
    assert len(b["notifications"]) >= 2


def test_delete_locks_on_by_default():
    assert template()["parameters"]["enableDeleteLocks"]["defaultValue"] is True
    assert all(l["properties"]["level"] == "CanNotDelete" for l in of_type("Microsoft.Authorization/locks"))


def test_billable_features_default_off():
    params = template()["parameters"]
    for name, off in BILLABLE.items():
        assert params[name]["defaultValue"] == off, name
        assert "BILLABLE" in params[name]["metadata"]["description"], f"{name} must state its cost"


def test_billable_resources_are_conditional():
    for type_ in ("Microsoft.SecurityInsights/onboardingStates",):
        assert all("condition" in r for r in of_type(type_)), type_
    for r in resources():
        if r["type"] == "Microsoft.Resources/deployments" and "private-endpoints" in str(r.get("name")):
            assert "enablePrivateEndpoints" in r["condition"]


def test_managed_identity_has_read_only_roles():
    assert of_type("Microsoft.ManagedIdentity/userAssignedIdentities")
    text = json.dumps(template())   # role IDs live in a module variable
    assert "4633458b-17de-408a-b874-0445c86b69e6" in text   # Key Vault Secrets User
    assert "2a2b9908-6ea1-4ae2-8e65-a410df84e7d1" in text   # Storage Blob Data Reader


def test_taggable_resources_are_tagged():
    for r in resources():
        if r["type"].startswith(UNTAGGABLE):
            continue
        assert "tags" in r, r["type"]


if __name__ == "__main__":
    import sys
    failed = 0
    for name, fn in sorted(globals().items()):
        if name.startswith("test_") and callable(fn):
            try:
                fn()
                print("PASS", name)
            except Exception as e:  # noqa: BLE001
                failed += 1
                print("FAIL", name, e)
    sys.exit(1 if failed else 0)
