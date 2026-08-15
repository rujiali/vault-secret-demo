# Demo Runbook — Secret Management (security / compliance framing)

A ~12–15 minute live demo. The spine is the maturity ladder: **hardcoded →
Vault KV → Vault dynamic**. Each rung removes a specific, nameable risk, and
you *show* it rather than assert it.

**Terminal layout.** Three panes make the payoff land:
- **Pane A** — your command pane (you drive from here)
- **Pane B** — `make watch` (Postgres roles, live)
- **Pane C** — `make audit` (Vault audit log, live)

Browser on **http://localhost:8080**, projected large.

---

## Act 0 — Setup (before the audience, or narrate while it builds)

> Prep once: `cp .env.example .env` and paste your Vault Enterprise license into
> `VAULT_LICENSE`. Vault runs as **Vault Enterprise (dev mode)** in a local
> container — local on purpose, so its database secrets engine can reach
> Postgres to mint dynamic credentials.

```bash
make up
```

Wait for the app at http://localhost:8080. Open Pane C now:

```bash
make audit
```

> "One web app, one database. The app reads customer billing records. The only
> thing we're going to change all demo is *how the app gets its database
> password* — and watch what that does to our risk."

---

## Act 1 — ① Hardcoded (the status quo most orgs are living in)

```bash
make hardcoded
```

Refresh the browser. Point out the red banner and **`connected as app_static`**.
It works. Now show the cost:

```bash
make leak
```

> "There's your production database password — in the app, in the compose file,
> and baked into the container image we ship. Every developer who cloned this
> repo has it. Every CI runner has it. If we ever committed it, it's in git
> history **forever**, even after we 'remove' it."

Land the three compliance failures explicitly:

- **No attribution / audit.** Look at Pane C — *silence*. The database only ever
  sees `app_static`. Every app, every instance, every human shares one identity.
  You cannot answer "who accessed this data, and when?"
- **No rotation story.** Rotating means editing code, a PR, a rebuild, a
  redeploy — coordinated across everything that copied the password. So in
  practice it never happens.
- **Unbounded blast radius.** A leaked credential is valid until someone
  notices *and* completes that rotation. Days. Weeks. Forever.

> "This is the credential-in-code finding your auditors and your scanners keep
> flagging. Let's climb out of it."

---

## Act 2 — ② Vault KV (managed — but be honest)

```bash
make kv
```

Refresh. Amber banner. Note **`connected as app_static`** — *the same user*.
Look at Pane C (audit): a line appears —

```
14:03:12  identity=approle  READ secret/database/app
```

> "The password is now out of git entirely. The app authenticates with its own
> identity and reads the secret at runtime from a **central, policy-controlled,
> fully audited** path. We just fixed the 'secret in source control' finding,
> and — critically for you — we now have an **audit trail**: who read which
> secret, when."

Then the honesty move — this is what earns credibility with a security team:

> "But be clear about what KV did *not* fix. `current_user` still says
> `app_static`. It's the **same static, long-lived password** a human chose. If
> it leaks, it's still valid until someone rotates it. Vault made it *managed*.
> It did not make it *ephemeral*. That's the next rung — and it's the one that
> actually changes your risk posture."

---

## Act 3 — ③ Vault dynamic (the payoff)

```bash
make dynamic
```

Refresh. Green banner. Now the hero line reads **`connected as
v-approle-app-role-XXXXXXXX-…`** with an **Expires in** countdown.

> "The app didn't get a password from a human. It asked Vault, and Vault
> **created a brand-new Postgres user on the fly**, just for this app, valid for
> two minutes, then handed it over. No person has ever seen this credential."

Switch attention to **Pane B** (`make watch`):

- Refresh the browser a couple of times / hit **Force a fresh dynamic
  credential**. New `v-approle-*` users appear, each with its own `VALID UNTIL`.

> "Every credential is **unique and short-lived**. If `v-approle-…-9f2` ever
> shows up in a breach dump, I know the exact workload and the exact two-minute
> window. That's real attribution — impossible with one shared password."

- Wait ~2 minutes (or keep talking): a user's clock passes and it disappears on
  its own. TTL = automatic rotation, no human, no downtime.

Check **Pane C** (audit): each issuance is logged —

```
14:07:41  identity=approle  READ database/creds/app-role
```

### The breach drill (the closer)

> "Security calls: 'we think a credential leaked, kill it now.' On rung ①, that's
> an incident — code change, redeploy, downtime. Watch this instead."

```bash
make revoke
```

Eyes on **Pane B**: the `v-approle-*` users **vanish instantly** (Vault runs the
revocation SQL and drops them). Now refresh the browser — the app is **already
working again**, connected as a fresh short-lived user.

> "Every leaked credential — revoked in one command, cleaned up at the database,
> zero downtime, zero code change. The app self-healed. *That's* the difference
> between a standing secret and a dynamic one."

### The leaked-credential proof (blast radius, side by side)

The question a security team actually cares about: *when* a credential leaks,
how bad is it? Play it out — an attacker who stole a credential and uses it
**directly against the database, bypassing the app** (the real threat model),
then uses the very same credential again a moment later:

```bash
make stolen
```

What they watch happen, live:

- **Static** (`app_static` — the hardcoded *and* Vault-KV credential): **works
  now, works later.** Nothing expired it. A leaked static credential is a
  standing compromise until a human notices and rotates.
- **Dynamic** (a Vault-minted user): **works now, DEAD moments later.** After one
  `vault lease revoke` (or just the 2-minute TTL), Postgres rejects the exact
  same credential — `FATAL: password authentication failed`.

> "Same leak, two worlds. With a static secret, exfiltration means lasting
> access — the attacker uses it on their schedule, not yours. With dynamic
> secrets, the stolen credential has usually expired before they even get to it.
> Blast radius measured in minutes instead of forever."

(The minted user shows a `v-token-*` prefix here because the script requests it
with an admin token; the app's requests show `v-approle-*`. The prefix records
*which identity asked* — attribution, for free.)

---

## One-slide recap

| Risk dimension | ① Hardcoded | ② Vault KV | ③ Vault dynamic |
|---|---|---|---|
| Secret in git / image | ✗ yes | ✓ no | ✓ no |
| Central control + audit | ✗ none | ✓ yes | ✓ yes |
| Unique per consumer | ✗ shared | ✗ shared | ✓ unique |
| Lifetime | forever | forever | minutes |
| Rotation | manual + redeploy | manual | automatic |
| Revoke on breach | redeploy everything | rotate + refetch | one command, instant |
| Human ever sees it | yes | yes | **never** |

---

## "Secret zero" — pre-empt the question

Someone will ask how the app authenticates to Vault. Answer before they raise it:

> "Fair question — the app uses **AppRole**, not a root token, and that AppRole
> token is itself short-lived and policy-scoped. In production you go one step
> further: the app authenticates with **platform identity** — its Kubernetes
> ServiceAccount, or cloud IAM, or OIDC — so there's **no bootstrap secret to
> copy at all**. The trust is the workload's identity, not a string."

---

## Illustrative control mapping (adapt to the customer's framework)

Use only if the room is compliance-driven; keep it directional, not a
certification claim.

- **Privileged / credential management** — rung ③ eliminates standing shared
  credentials; access is brokered, unique, and time-bound.
- **Event logging & monitoring** — Vault's audit device gives a tamper-evident
  record of every secret access by identity (rungs ② and ③).
- **Restricting administrative privileges / least privilege** — dynamic roles
  grant only the needed DB privileges, only for the lease duration.
- (For an Essential Eight / ISM conversation, tie the audit trail to event
  logging requirements and the ephemeral credentials to privileged-access
  management.)

---

## Reset between runs

```bash
make down     # remove containers + volumes
make up       # fresh stack
```

## Troubleshooting

- **App shows a DB error on first load** — Postgres/Vault still starting, or
  setup still running. Wait ~30s and refresh; check `podman logs sm-vault-setup`.
- **KV/dynamic mode errors** — the setup job may not have finished; re-run
  `make up` (setup is idempotent) and check `podman logs sm-vault-setup`.
- **`make watch` shows nothing** — you're not in dynamic mode, or no request has
  been made yet. Load/refresh the app.
- **Audit pane empty** — audit only records once the setup job enables the
  device; hit the app to generate entries.
