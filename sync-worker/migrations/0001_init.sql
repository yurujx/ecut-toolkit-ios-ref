-- ECUT Toolkit Sync Metadata Schema (D1 / SQLite)

CREATE TABLE IF NOT EXISTS vaults (
  vault_id TEXT PRIMARY KEY,
  auth_token_hash TEXT NOT NULL,
  kdf_salt TEXT,
  global_rev INTEGER NOT NULL DEFAULT 0,
  created_at_ms INTEGER NOT NULL,
  updated_at_ms INTEGER NOT NULL
);

CREATE TABLE IF NOT EXISTS scope_entries (
  vault_id TEXT NOT NULL,
  scope TEXT NOT NULL,
  rev INTEGER NOT NULL DEFAULT 0,
  r2_key TEXT NOT NULL,
  payload_sha256 TEXT NOT NULL,
  size_bytes INTEGER NOT NULL,
  cipher TEXT NOT NULL,
  kdf TEXT NOT NULL,
  iterations INTEGER NOT NULL DEFAULT 200000,
  salt TEXT NOT NULL,
  iv TEXT NOT NULL,
  schema_version INTEGER NOT NULL DEFAULT 2,
  updated_by_device_id TEXT NOT NULL DEFAULT '',
  updated_at_ms INTEGER NOT NULL,
  PRIMARY KEY (vault_id, scope),
  FOREIGN KEY (vault_id) REFERENCES vaults(vault_id) ON DELETE CASCADE
);

CREATE INDEX IF NOT EXISTS idx_scope_entries_vault ON scope_entries(vault_id);
