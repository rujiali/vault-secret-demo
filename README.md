# Secret Management Demo — Hardcoded vs. Vault KV vs. Vault Dynamic

One small web app + one Postgres database, shown three ways. The same app gets
its database credential by three different strategies, toggled with a single
environment variable, so a customer can *see* the security maturity ladder
instead of hearing about it.

| Rung | Strategy | What the app connects as | Lifetime | Blast radius if leaked |
|------|----------|--------------------------|----------|------------------------|
| ①    | **Hardcoded** | `app_static` (shared) | Forever | Total, permanent |
| ②    | **Vault KV (static)** | `app_static` (shared) | Forever | Total until manually rotated |
| ③    | **Vault dynamic** | `v-approle-…` (unique) | Minutes (TTL) | Tiny, self-expiring |

The honest through-line: **KV gets the secret out of git, but it's the same
long-lived password.** Only **dynamic** secrets remove the standing credential
entirely — unique per consumer, short-lived, auto-revoked, never seen by a
human.

---

## Architecture

```
        AppRole (role_id + secret_id = "secret zero")
                        │
   ┌──────────┐   auth  ▼        ┌─────────────────────────────┐
   │  Flask   │──────────────────▶│           Vault             │
   │  web app │   KV read  ───────▶  secret/database/app  (rung ②)
   │  :8080   │   DB creds ───────▶  database/creds/app-role (rung ③)
   └────┬─────┘                    └──────────────┬──────────────┘
        │ connect as                              │ as vault_admin, mints/drops
        │ app_static  (rungs ①②)                  │ v-approle-* users on demand
        │ v-approle-* (rung ③)                    ▼
        ▼                                  ┌──────────────┐
   ┌──────────────┐  ◀──────────────────── │   Postgres   │
   │  customers   │                        │    :5432     │
   └──────────────┘                        └──────────────┘
```

Everything runs locally in Podman. Vault is **Vault Enterprise** in **dev mode**
(in-memory, auto-unsealed, root token `root`), licensed via `VAULT_LICENSE`.
Running Vault locally — on the same network as Postgres — is exactly what lets
its database secrets engine reach the DB to mint dynamic credentials. Dev mode
is perfect for a demo, never for production.

---

## Prerequisites

- `podman` and `podman-compose`
- A **Vault Enterprise license** (dev mode still requires one)
- `make` (optional but convenient)
- `jq` (optional — makes the audit stream readable)

Podman machine must be running:

```bash
podman machine start
```

Add your license (gitignored — never committed):

```bash
cp .env.example .env      # then paste your license into VAULT_LICENSE=
```

> **No Enterprise license handy?** Run license-free on the community build: in
> `podman-compose.yml` set both the `vault` and `vault-setup` images to
> `docker.io/hashicorp/vault:1.21`, then bring it up bypassing the license
> preflight with `SECRET_MODE=hardcoded podman-compose up -d --build`.
> Everything works identically except Enterprise-only talking points.

---

## Quick start

```bash
cp .env.example .env    # paste your Vault Enterprise license into VAULT_LICENSE
make up                 # build + start everything (defaults to hardcoded mode)
```

Open **http://localhost:8080**. First run pulls images and builds the app —
give it 30–60s, then refresh. Vault UI is at **http://localhost:8200** (token
`root`) if you want to poke around.

Flip the app between strategies at any time:

```bash
make hardcoded     # ① password baked into the app
make kv            # ② same password, read from Vault KV
make dynamic       # ③ unique short-lived user minted by Vault
```

Supporting views (run each in its own terminal pane):

```bash
make leak          # grep the repo — there's the prod DB password
make audit         # stream Vault's audit log (who read which secret, when)
make watch         # watch Postgres roles appear and expire live
make revoke        # revoke all dynamic leases (breach drill)
make stolen        # leaked-credential side-by-side: static works / dynamic dead
```

Tear down (removes containers **and** volumes):

```bash
make down
```

> Follow **[DEMO_SCRIPT.md](DEMO_SCRIPT.md)** for the full narrated run.

---

## What each mode proves

**① Hardcoded.** The app works — and the production DB password is sitting in
`app/app.py`, in `podman-compose.yml`, and in the built image. `make leak`
shows it. There's no audit of who used it, rotation means a code change +
redeploy, and a leak is valid forever.

**② Vault KV.** The secret now lives in Vault, fetched at runtime over an
authenticated, policy-gated, **audited** path — out of git entirely. But
`current_user` still reads `app_static`: it's the *same static password*.
Vault made it *managed*, not *ephemeral*. Say this out loud — it's what earns
trust with a security audience.

**③ Vault dynamic.** The app asks Vault; Vault creates a brand-new Postgres
user with a short TTL, hands it over, and will drop it automatically. The page
shows `current_user` = `v-approle-…`, unique every time. `make watch` shows the
users appear and expire; `make revoke` drops them instantly while the app
self-heals on the next request. No human ever sees the password.

---

## "Secret zero" — how does the app authenticate to Vault?

The most common customer question. Here the app uses **AppRole**
(`role_id` + `secret_id`, dropped into a shared volume by the setup job) rather
than a root token — already far better than a hardcoded DB password, because
the AppRole token is itself short-lived and policy-scoped.

In production you'd go one step further and replace AppRole with **platform
identity** — a Kubernetes ServiceAccount JWT, cloud IAM (AWS/Azure/GCP auth),
or JWT/OIDC — so there is **no bootstrap secret to copy at all**. Worth
stating explicitly; it closes the "you just moved the problem" objection.

---

## Hardening notes (what's simplified for the demo)

- **Vault Enterprise dev mode** → real deployment: HA storage, proper
  auto-unseal, TLS, namespaces, no root token in the environment.
- **`vault_admin` is a Postgres superuser** for reliability. In production,
  scope Vault's DB user to the minimum (`CREATEROLE` plus the specific grants
  it hands out).
- **TTLs are deliberately tiny** (`default_ttl=2m`, `max_ttl=10m`) so the
  expiry is visible live. Tune to your workload.
- **Secrets in `db/init.sql` / compose** are demo values. That is, of course,
  exactly the anti-pattern rung ① exists to illustrate.

---

## Layout

```
secret-management-demo/
├── podman-compose.yml     # postgres + vault (dev) + one-shot setup + app
├── Makefile               # the friendly front door
├── DEMO_SCRIPT.md         # narrated, security/compliance-focused runbook
├── app/                   # Flask app (app.py) — 3 modes via SECRET_MODE
├── db/init.sql            # customers table + app_static + vault_admin roles
├── vault/
│   ├── setup.sh           # KV secret, DB engine, roles, policies, AppRole
│   └── policies/          # kv-read.hcl, dynamic-read.hcl
└── scripts/               # preflight / mode / watch / audit / revoke / leak / stolen
```
