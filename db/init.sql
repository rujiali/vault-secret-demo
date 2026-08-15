-- Runs once on first Postgres start (docker-entrypoint-initdb.d) inside the
-- `demoapp` database, as the postgres superuser.

-- The data the web app displays --------------------------------------------
CREATE TABLE IF NOT EXISTS customers (
    id      SERIAL PRIMARY KEY,
    name    TEXT    NOT NULL,
    email   TEXT    NOT NULL,
    plan    TEXT    NOT NULL,
    mrr_usd INTEGER NOT NULL
);

INSERT INTO customers (name, email, plan, mrr_usd) VALUES
    ('Acme Corp',       'billing@acme.example',      'Enterprise', 12000),
    ('Umbrella Health', 'accounts@umbrella.example', 'Enterprise', 15400),
    ('Globex',          'ap@globex.example',         'Business',    3200),
    ('Initech',         'finance@initech.example',   'Business',    2800),
    ('Hooli',           'billing@hooli.example',     'Startup',      499);

-- === Modes 1 & 2 both use THIS one static, long-lived credential ===========
-- Hardcoded mode reads it from the app's env/source.
-- Vault-KV mode reads the very same user+password back out of Vault.
-- The point: KV takes the secret out of git, it does NOT make it dynamic.
-- In both modes the app connects to Postgres as `app_static`.
CREATE ROLE app_static WITH LOGIN PASSWORD 'Sup3rSecretProdDB!';
GRANT SELECT ON ALL TABLES IN SCHEMA public TO app_static;
ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT SELECT ON TABLES TO app_static;

-- === Mode 3: Vault connects as this admin to mint short-lived users ========
-- SUPERUSER keeps the demo bulletproof. For production you would scope this
-- down to a role with just CREATEROLE + the grants it needs to hand out
-- (see README, "Hardening notes").
CREATE ROLE vault_admin WITH LOGIN SUPERUSER PASSWORD 'vaultadminpass';
