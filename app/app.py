"""
Secret Management Demo — one app, three ways to get a database credential.

SECRET_MODE selects the strategy:
  hardcoded : password baked into source/env/image      (the sin)
  kv        : same static password, read from Vault KV   (managed, still static)
  dynamic   : unique short-lived user minted by Vault    (the goal)

The whole point of the demo is visible on the page:
  * `current_user` — who the app is to Postgres. app_static in modes 1 & 2,
    a unique v-approle-* user in mode 3.
  * where the credential came from, and how long it lives.
"""
import os
import time

import psycopg2
from flask import Flask, redirect, url_for
from markupsafe import escape

app = Flask(__name__)

MODE = os.environ.get("SECRET_MODE", "hardcoded").lower()
DB_HOST = os.environ.get("DB_HOST", "postgres")
DB_NAME = os.environ.get("DB_NAME", "demoapp")

# --- Mode 1: HARDCODED -------------------------------------------------------
# The original sin. This password lives in source control, in the built image,
# and in the compose file. `grep` finds it; git remembers it forever.
DB_USER_HARDCODED = os.environ.get("DB_USER", "app_static")
DB_PASSWORD_HARDCODED = os.environ.get("DB_PASSWORD", "Sup3rSecretProdDB!")

VAULT_ADDR = os.environ.get("VAULT_ADDR", "http://vault:8200")
CREDS_DIR = "/creds"

# Cache the dynamic lease so we don't mint a new DB user on every page load.
_dynamic = {"username": None, "password": None, "lease_id": None, "expires_at": 0}


def _wait_for_file(path, timeout=60):
    deadline = time.time() + timeout
    while time.time() < deadline:
        try:
            with open(path) as fh:
                val = fh.read().strip()
                if val:
                    return val
        except FileNotFoundError:
            pass
        time.sleep(1)
    raise RuntimeError(f"timed out waiting for {path} — is vault-setup running?")


def _vault_client():
    """Authenticate to Vault as the app's AppRole identity.

    role_id/secret_id are 'secret zero'. In production you'd swap AppRole for
    platform identity (Kubernetes SA, cloud IAM, JWT/OIDC) so there is no
    bootstrap secret to copy at all. See the README.
    """
    import hvac

    role_id = _wait_for_file(os.path.join(CREDS_DIR, "role_id"))
    secret_id = _wait_for_file(os.path.join(CREDS_DIR, "secret_id"))
    client = hvac.Client(url=VAULT_ADDR)
    client.auth.approle.login(role_id=role_id, secret_id=secret_id)
    return client


def get_credentials():
    """Return (username, password, meta) for the active mode."""
    if MODE == "hardcoded":
        return DB_USER_HARDCODED, DB_PASSWORD_HARDCODED, {
            "source": "Hardcoded — app source, container image & compose file",
            "lifetime": "Forever — only a code change + redeploy rotates it",
            "lease": None,
            "ttl": None,
        }

    if MODE == "kv":
        client = _vault_client()
        resp = client.secrets.kv.v2.read_secret_version(
            path="database/app", mount_point="secret", raise_on_deleted_version=True
        )
        data = resp["data"]["data"]
        return data["username"], data["password"], {
            "source": "Vault KV v2 · secret/database/app — read at runtime",
            "lifetime": "Still forever — KV took it out of git, not out of existence",
            "lease": None,
            "ttl": None,
        }

    if MODE == "dynamic":
        now = time.time()
        if _dynamic["password"] and now < _dynamic["expires_at"] - 10:
            return _dynamic["username"], _dynamic["password"], {
                "source": "Vault dynamic · database/creds/app-role — cached lease",
                "lifetime": "Minutes — auto-expires, then Vault drops the DB user",
                "lease": _dynamic["lease_id"],
                "ttl": int(_dynamic["expires_at"] - now),
            }
        client = _vault_client()
        resp = client.secrets.database.generate_credentials(
            name="app-role", mount_point="database"
        )
        _dynamic.update(
            username=resp["data"]["username"],
            password=resp["data"]["password"],
            lease_id=resp["lease_id"],
            expires_at=now + resp["lease_duration"],
        )
        return _dynamic["username"], _dynamic["password"], {
            "source": "Vault dynamic · database/creds/app-role — freshly minted",
            "lifetime": "Minutes — auto-expires, then Vault drops the DB user",
            "lease": _dynamic["lease_id"],
            "ttl": resp["lease_duration"],
        }

    raise RuntimeError(f"unknown SECRET_MODE: {MODE!r}")


THEME = {
    "hardcoded": {"c": "#c0392b", "label": "① HARDCODED SECRET", "emoji": "🔓"},
    "kv":        {"c": "#b7791f", "label": "② VAULT KV · STATIC", "emoji": "🗄️"},
    "dynamic":   {"c": "#2f855a", "label": "③ VAULT DYNAMIC SECRET", "emoji": "🔑"},
}

CSS = """
<style>
  *{box-sizing:border-box}
  body{margin:0;font-family:-apple-system,Segoe UI,Roboto,Helvetica,Arial,sans-serif;background:#f7f8fa;color:#1a202c}
  .bar{padding:22px 28px;color:#fff}
  .bar .badge{font-size:13px;letter-spacing:.14em;opacity:.92}
  .bar .title{font-size:30px;font-weight:700;margin-top:4px}
  .wrap{max-width:940px;margin:24px auto;padding:0 20px}
  .hero{background:#fff;border-radius:12px;padding:22px 24px;box-shadow:0 1px 3px rgba(0,0,0,.08)}
  .hero .lbl{font-size:12px;text-transform:uppercase;letter-spacing:.08em;color:#718096}
  .hero .who{font-family:ui-monospace,SFMono-Regular,Menlo,monospace;font-size:26px;font-weight:700;margin-top:6px;word-break:break-all}
  .facts{display:grid;grid-template-columns:1fr 1fr;gap:14px;margin-top:16px}
  .fact{background:#fff;border-radius:10px;padding:14px 16px;box-shadow:0 1px 3px rgba(0,0,0,.06)}
  .fact .k{font-size:12px;text-transform:uppercase;letter-spacing:.07em;color:#718096}
  .fact .v{font-size:14px;margin-top:5px;font-family:ui-monospace,Menlo,monospace;word-break:break-all}
  table{width:100%;border-collapse:collapse;background:#fff;border-radius:12px;overflow:hidden;box-shadow:0 1px 3px rgba(0,0,0,.06);margin-top:20px}
  th,td{text-align:left;padding:12px 16px;border-bottom:1px solid #edf2f7;font-size:15px}
  th{background:#f7fafc;font-size:12px;text-transform:uppercase;letter-spacing:.06em;color:#718096}
  tr:last-child td{border-bottom:none}
  .num{text-align:right;font-variant-numeric:tabular-nums}
  .err{background:#fff5f5;border:1px solid #feb2b2;color:#c53030;padding:14px 16px;border-radius:10px;margin-top:20px;font-family:ui-monospace,Menlo,monospace;font-size:14px;white-space:pre-wrap}
  .rotate{display:inline-block;margin-top:16px;background:#2f855a;color:#fff;text-decoration:none;padding:10px 16px;border-radius:8px;font-weight:600}
  .foot{color:#718096;font-size:13px;margin:26px 0 44px;line-height:1.7}
  .foot code{background:#edf2f7;padding:2px 6px;border-radius:4px}
</style>
"""


def _mask(pw):
    if not pw:
        return "—"
    if len(pw) <= 6:
        return pw[0] + "•••"
    return pw[:3] + "•" * (len(pw) - 3)


def render_page(username, password, db_user, meta, rows, error):
    t = THEME.get(MODE, THEME["hardcoded"])
    refresh = '<meta http-equiv="refresh" content="5">' if MODE == "dynamic" else ""

    facts = [
        ("Credential source", meta.get("source", "—")),
        ("Lifetime", meta.get("lifetime", "—")),
        ("App-supplied username", escape(username or "—")),
        ("Password", _mask(password)),
    ]
    if meta.get("lease"):
        facts.append(("Vault lease id", escape(meta["lease"])))
    if meta.get("ttl") is not None:
        facts.append(("Expires in", f'{meta["ttl"]}s  (page auto-refreshes)'))

    facts_html = "".join(
        f'<div class="fact"><div class="k">{escape(k)}</div><div class="v">{v}</div></div>'
        for k, v in facts
    )

    if error:
        body = f'<div class="err">Could not read the database:\n\n{escape(error)}</div>'
    else:
        trs = "".join(
            f"<tr><td>{escape(n)}</td><td>{escape(e)}</td><td>{escape(p)}</td>"
            f'<td class="num">${m:,}</td></tr>'
            for (n, e, p, m) in rows
        )
        body = (
            "<table><thead><tr><th>Customer</th><th>Billing email</th>"
            "<th>Plan</th><th class='num'>MRR</th></tr></thead>"
            f"<tbody>{trs}</tbody></table>"
        )

    rotate = (
        '<a class="rotate" href="/rotate">🔁 Force a fresh dynamic credential</a>'
        if MODE == "dynamic" else ""
    )

    who = escape(db_user or "— (no connection)")

    return f"""<!doctype html><html><head><meta charset="utf-8">
<title>{t['label']} — Secret Management Demo</title>{refresh}{CSS}</head>
<body>
  <div class="bar" style="background:{t['c']}">
    <div class="badge">{t['emoji']} SECRET STRATEGY</div>
    <div class="title">{t['label']}</div>
  </div>
  <div class="wrap">
    <div class="hero">
      <div class="lbl">The app is connected to PostgreSQL as</div>
      <div class="who" style="color:{t['c']}">{who}</div>
    </div>
    <div class="facts">{facts_html}</div>
    {rotate}
    {body}
    <div class="foot">
      Same app, one env var (<code>SECRET_MODE={MODE}</code>). Switch with
      <code>make hardcoded</code> · <code>make kv</code> · <code>make dynamic</code>.<br>
      Rung 1 &amp; 2 connect as <code>app_static</code> (one shared, long-lived password).
      Rung 3 connects as a unique <code>v-approle-*</code> user that Vault created
      seconds ago and will delete minutes from now.
    </div>
  </div>
</body></html>"""


@app.route("/rotate")
def rotate():
    _dynamic["expires_at"] = 0  # invalidate cache → next load mints a fresh cred
    return redirect(url_for("index"))


@app.route("/")
def index():
    # Two attempts: in dynamic mode a cached credential may have just been
    # revoked or expired. On failure we drop the cache and refetch once, so a
    # plain refresh after `make revoke` self-heals with a fresh short-lived user.
    for attempt in (1, 2):
        username = password = db_user = None
        meta, rows = {}, []
        try:
            username, password, meta = get_credentials()
            conn = psycopg2.connect(
                host=DB_HOST, dbname=DB_NAME, user=username, password=password,
                connect_timeout=5,
            )
            cur = conn.cursor()
            cur.execute("SELECT current_user")
            db_user = cur.fetchone()[0]
            cur.execute(
                "SELECT name, email, plan, mrr_usd FROM customers ORDER BY mrr_usd DESC"
            )
            rows = cur.fetchall()
            cur.close()
            conn.close()
            return render_page(username, password, db_user, meta, rows, None)
        except Exception as exc:  # noqa: BLE001 — show the failure on the page
            if MODE == "dynamic" and attempt == 1:
                _dynamic["expires_at"] = 0  # force a fresh credential, then retry
                continue
            return render_page(
                username, password, db_user, meta, rows, f"{type(exc).__name__}: {exc}"
            )


if __name__ == "__main__":
    app.run(host="0.0.0.0", port=8080, threaded=True)
