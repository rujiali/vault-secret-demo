# Read-only access to the single static DB secret (KV v2 read path).
path "secret/data/database/app" {
  capabilities = ["read"]
}
