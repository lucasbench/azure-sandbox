# azure-sandbox

A **secure-by-default Azure baseline** for trying things out: one Bicep
deployment builds a small, well-locked-down landing zone in **one tagged
resource group**, so you can deploy it, break it on purpose, scan it, reset it
and tear it down in minutes. Future projects start from here instead of from an
empty, wide-open subscription.

Nothing runs by itself. Every script checks you are in the right subscription,
shows a `what-if` first and asks before changing anything.

> **Status: compiled, not yet deployed.** `bicep build` and the template
> checks pass; no live deployment has been run yet. Expect to fix an API
> version or a property name on the first real deploy.

## What it deploys

All in `rg-sandbox` (tags `env=sandbox`, `managedBy=azure-sandbox`) unless noted.

| Piece | Secure settings | Cost |
|---|---|---|
| Log Analytics workspace | 90-day retention, 0.1 GB/day ingestion cap, Entra-only access (no workspace keys) | cents/month |
| Activity log export *(subscription)* | All categories -> workspace | free |
| VNet `10.20.0.0/16`, 2 subnets | Each subnet has its own NSG; explicit **deny Internet inbound**; no default outbound IP; no public IPs anywhere | free |
| NSG diagnostics | -> workspace | free |
| Key Vault | **Azure RBAC** (no access policies), soft delete (7 days), public network **disabled** (firewall default Deny), audit logs -> workspace, CanNotDelete lock. Purge protection is **opt-in** | free until used |
| Storage account | **No Shared Key**, no anonymous blob access, TLS 1.2, HTTPS only, public network **disabled** (default Deny), no cross-tenant replication, infrastructure encryption, blob + container soft delete, audit logs -> workspace | cents/month |
| User-assigned managed identity | Read-only data roles: *Key Vault Secrets User*, *Storage Blob Data Reader* | free |
| Your account (optional) | *Key Vault Administrator*, *Storage Blob Data Contributor* on these two resources only | free |
| Azure Policy (on the group) | Allowed locations, require `env` tag, no public storage, storage HTTPS only (Deny by default, `policyEffect=Audit` to only report) | free |
| Delete locks | Key Vault and VNet (`enableDeleteLocks`) | free |
| Budget *(subscription)* | Monthly, default 5; alerts at 50% and 100% actual, 100% forecast, to subscription Owners (+ optional e-mail) | free |

### Off by default (billable)

| Parameter | What | Approximate cost |
|---|---|---|
| `enableSentinel=true` | Microsoft Sentinel on the workspace | free 31-day trial, then ~$4-5/GB analysed |
| `enablePrivateEndpoints=true` | Private endpoints for Key Vault + blob, private DNS zones linked to the VNet | ~$16/month |
| `defenderPlans='["KeyVaults","StorageAccounts"]'` | Defender for Cloud plans, **subscription-wide**, not removed by teardown | Key Vault ~$0.02/10k ops; Storage ~$10/account/month |
| `enablePurgeProtection=true` | Key Vault purge protection (free, but **irreversible**: the vault can't be purged for 7 days and its name stays taken) | free |

Not included at all: VMs, Bastion, Azure Firewall, App Service, SQL. If a
project adds them, add them as off-by-default parameters with the cost in the
`@description`, like the ones above (the tests check that convention).

**Expected cost with defaults: well under $1/month** (a few MB of logs, an
empty storage account, an unused vault).

## Setup

You need: Azure CLI with Bicep (`az bicep install`), Git Bash, and an account
that is **Owner** on the sandbox subscription (role assignments, locks and
policy need it; see `docs/IDENTITY.md` for doing that without standing Owner).

1. Do the Entra checklist in [`docs/IDENTITY.md`](docs/IDENTITY.md) once per tenant.
2. Copy the config and fill it in. It is gitignored: it names your
   subscription and maybe your e-mail and IP, none of which belong in the repo.

   ```powershell
   Copy-Item sandbox.local.example.json sandbox.local.json
   ```

   | Key | Meaning |
   |---|---|
   | `subscription` | **Required.** Subscription name or ID. Scripts refuse to run anywhere else. |
   | `location` | Region (default `eastus`); the allowed-locations policy pins the group to it |
   | `resourceGroup` | Default `rg-sandbox` |
   | `budgetAmount` | Monthly budget for the subscription (default 5) |
   | `alertEmail` | Optional extra budget-alert address |
   | `myIp` | Optional: your public IPv4, to open the Key Vault/storage firewalls to you only. Empty = fully private |

3. Sign in and pick the subscription:

   ```powershell
   az login
   ```

   ```powershell
   az account set --subscription "<name from sandbox.local.json>"
   ```

## Deploy, break, reset, tear down

Run the scripts with Git Bash (from PowerShell):

```powershell
& "C:\Program Files\Git\bin\bash.exe" ./scripts/whatif.sh
```

```powershell
& "C:\Program Files\Git\bin\bash.exe" ./scripts/deploy.sh
```

```powershell
& "C:\Program Files\Git\bin\bash.exe" ./scripts/teardown.sh
```

- **whatif.sh**: compiles and shows what would change. Changes nothing.
- **deploy.sh**: what-if, asks, deploys. Extra parameters via `EXTRA_PARAMS`, e.g.
  `EXTRA_PARAMS="enableSentinel=true policyEffect=Audit"` (set it in Git Bash).
- **Reset**: after breaking something by hand, run `deploy.sh` again. The
  deployment puts every setting it manages back. It does *not* delete things
  you added (an extra secret, a new resource): tear down and redeploy for a
  truly clean slate.
- **teardown.sh**: lists the resource groups tagged `env=sandbox` *and*
  `managedBy=azure-sandbox`, asks you to type `DELETE`, removes their locks,
  deletes them (waits), removes the subscription activity-log setting, offers
  to **purge** the soft-deleted vault, then lists leftovers: soft-deleted
  vaults, Defender plans still on, budgets (kept on purpose so they keep
  watching), and the auto-created `NetworkWatcherRG` (free).

### Break it (on purpose)

Ideas for testing a scanner, a policy or your own understanding. Each is
undone by re-running `deploy.sh` (or blocked outright by the policies, which is
itself the lesson):

| Break | How | What should notice |
|---|---|---|
| Shared Key back on | `az storage account update -n <st> -g rg-sandbox --allow-shared-key-access true` | ai-readiness AZ-ST-01 |
| Open the vault | `az keyvault update -n <kv> --public-network-access Enabled --default-action Allow` | AZ-KV-04 |
| RDP from the internet | add an Allow 3389 rule from `*` to an NSG | AZ-NW-01 |
| Public blob access | `--allow-blob-public-access true` | **Denied** by the `sandbox-no-public-storage` policy |
| Wrong region / no tag | create any resource in another region or without `env` | **Denied** by policy |
| Remove a lock | `az lock delete ...` | AZ-GV-05 |

For a full set of deliberately weak resources (one per scanner check, with
expected findings and a checker), use the separate `sc500-lab` repo's
`scan-target/`. Keep the two apart: this repo is the *good* baseline.

## Scan it with ai-readiness

With the sandbox deployed, run the
[`ai-readiness`](https://github.com/lucasbench/ai-readiness) scanner with
`--azure` (its README's "Add Azure" section covers the app permission and
the Reader role):

```powershell
.venv\Scripts\python.exe -m aiready scan --tenant <tenant> --client-id <app id> --azure
```

The sandbox resources should come back **near-clean**. With default
parameters, expect only these, all by design:

| Finding | Why | Clear it with |
|---|---|---|
| AZ-KV-02 Key Vault without purge protection | Off so teardown can purge | `enablePurgeProtection=true` (irreversible) |
| AZ-LOG-01 No Microsoft Sentinel | Billable | `enableSentinel=true` |
| AZ-DF-01 / AZ-DF-02 Defender for Storage / Key Vault off | Billable, subscription-wide | `defenderPlans='["StorageAccounts","KeyVaults"]'` |
| AZ-GV-02 Owners without PIM | Entra ID P2; skipped quietly without it | PIM, see `docs/IDENTITY.md` |

Anything else (storage, Key Vault network/RBAC, NSGs, subnets, locks, policy,
retention, activity log) showing up means the baseline drifted or a check
disagrees with it: worth a look either way. Tenant-level findings (MFA,
admins, app registrations) come from Entra, not from this repo:
`docs/IDENTITY.md` covers those.

## Checks

```powershell
az bicep build --file bicep/main.bicep --stdout > $null
```

```powershell
python tests/test_template.py
```

`tests/test_template.py` compiles the template (no sign-in) and checks the
secure settings are really in it: storage and Key Vault locked down, every
subnet has an NSG, no NSG allows inbound from the internet, no public IPs or
VMs, diagnostics and activity log go to the workspace, the four policies,
budget and locks are there, purge protection and every billable feature
default to off and state their cost, every taggable resource is tagged.
It also runs under `pytest`; GitHub Actions runs both on every push.

## Layout

```
bicep/
  main.bicep                  subscription scope: group, budget, activity log, Defender, modules
  modules/
    monitoring.bicep          Log Analytics (+ optional Sentinel)
    network.bicep             VNet, subnets, NSGs, NSG diagnostics
    keyvault.bicep            Key Vault + diagnostics
    storage.bicep             storage account, blob soft delete + diagnostics
    identity.bicep            user-assigned managed identity
    rbac.bicep                least-privilege data-plane roles
    policy.bicep              built-in policy assignments on the group
    locks.bicep               CanNotDelete locks
    private-endpoints.bicep   optional, billable
scripts/
  common.sh                   reads sandbox.local.json, refuses the wrong subscription
  whatif.sh  deploy.sh  teardown.sh
docs/IDENTITY.md              Entra checklist (by hand)
tests/test_template.py        compiled-template checks
sandbox.local.example.json    copy to sandbox.local.json (gitignored)
```
