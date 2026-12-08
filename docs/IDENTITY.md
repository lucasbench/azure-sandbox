# Identity checklist (Microsoft Entra, done by hand)

The Bicep in this repo secures the **resources**. Who can reach them is
decided in Microsoft Entra ID, which Bicep cannot configure. Work through this
once per tenant, before deploying anything. Tick items as you go; none of it
needs to be committed anywhere.

Licences: everything marked **(free)** works on the Entra ID Free tier.
**(P1)** / **(P2)** need Entra ID P1/P2 (a free 30-day P2 trial is available
from the Entra admin center under *Billing > Licenses > All products > Try / Buy*).

## 1. Break-glass (emergency access) account (free)

- [ ] Create one cloud-only account, e.g. `breakglass01@<tenant>.onmicrosoft.com`
      (not synced, not tied to a person, no mailbox needed).
- [ ] Give it **Global Administrator** permanently (the one standing exception).
- [ ] Long random password (password manager), stored offline as well; or a
      FIDO2 security key as its MFA method.
- [ ] **Exclude it** from every Conditional Access policy (and nothing else).
- [ ] Don't use it day to day. Check its sign-in log monthly; any sign-in
      should be you, testing it.
- [ ] Optional (P1 + Log Analytics): alert on any sign-in by this account
      (Entra diagnostic settings -> workspace, then a log alert).

## 2. MFA for everyone

Pick **one**:

- [ ] **Security defaults** (free): *Entra admin center > Overview >
      Properties > Manage security defaults > Enabled*. Requires MFA
      registration for all users, MFA for admins, blocks legacy auth.
      Can't exclude the break-glass account, so its MFA method must be one you
      always have.
- [ ] **Conditional Access** (P1), with security defaults turned **off**:
  - [ ] Require MFA for all users, all cloud apps (exclude break-glass).
  - [ ] Block legacy authentication.
  - [ ] Require phishing-resistant MFA (authentication strength) for admin roles.
  - [ ] Start every new policy in **Report-only**, check the sign-in log, then turn it on.

## 3. No standing Owner

- [ ] On the sandbox subscription, your day-to-day account has **Reader** or
      **Contributor**, not Owner. (Owner is only needed to create role
      assignments, locks and policy, i.e. to run `deploy.sh`.)
- [ ] With **PIM** (P2): make Owner and User Access Administrator **eligible**,
      not active. Activation: max 1-2 hours, require MFA and a reason.
      Activate Owner just before `deploy.sh` / `teardown.sh`.
- [ ] Without P2: keep a separate admin account for Owner, sign in with it
      only to deploy, and keep the number of Owners at 3 or fewer
      (ai-readiness check AZ-GV-01).
- [ ] Review *Subscriptions > Access control (IAM) > Role assignments* after
      every lab: remove anything you added "just to test".

## 4. A separate test user (free)

- [ ] Create `sandbox-tester@<tenant>.onmicrosoft.com`, no admin roles.
- [ ] Give it only what a test needs, scoped to `rg-sandbox`
      (e.g. *Key Vault Secrets User* on the vault), then remove it.
- [ ] Use it to prove least privilege: what it *can't* do matters as much as
      what it can.
- [ ] Never reuse your own or the break-glass account for tests.

## 5. App registration hygiene (free)

- [ ] **Users can register applications: No** (*Entra admin center > Users >
      User settings*). Admins create app registrations on purpose.
- [ ] **User consent: do not allow** (or only verified publishers, low-risk
      permissions) under *Enterprise apps > Consent and permissions*; turn on
      the admin consent workflow.
- [ ] Prefer **managed identities** (this baseline creates one) or **workload
      identity federation** (e.g. GitHub Actions OIDC) over client secrets.
- [ ] If a secret is unavoidable: shortest lifetime that works (<= 90 days),
      stored in Key Vault, never in a repo or `.env` file.
- [ ] Every app has at least **two owners** (you + break-glass, or a group).
- [ ] Grant the minimum Graph permissions; prefer delegated over application.
- [ ] Quarterly: delete unused app registrations and expired credentials.
      The ai-readiness scanner reports stale apps and long-lived secrets.

## 6. Logs (P1 for sign-in logs)

- [ ] *Entra admin center > Monitoring > Diagnostic settings*: send
      `AuditLogs` (free tier OK) and `SignInLogs` (P1) to the sandbox Log
      Analytics workspace. The workspace is deleted by `teardown.sh`; point
      this setting somewhere permanent if you want to keep the history.

## Want a completely separate tenant or subscription?

You do these yourself (they need your sign-in and, for subscriptions, payment
details):

- **New tenant**: *Entra admin center > Overview > Manage tenants > Create >
  Microsoft Entra ID*. You become its Global Admin. It starts with no
  subscription and no licences; redo sections 1-6 there.
- **New subscription**: in the tenant you want it in, *Subscriptions > Add >
  Pay-As-You-Go* (credit card), or move an existing subscription into the
  tenant (*Subscription > Change directory*; this removes all existing role
  assignments). Set a budget on day one: `deploy.sh` creates one.
- Then put the new subscription's **name** in `sandbox.local.json` and
  `az login --tenant <new tenant>` before running the scripts.
