import { Hono } from "hono";
import type { Context } from "hono";

export const VALID_SCOPES = ["manual_courses", "reminders", "prefs", "edu_snapshot"] as const;
export type SyncScope = (typeof VALID_SCOPES)[number];

const MAX_PAYLOAD_BASE64_BYTES = 3 * 1024 * 1024; // ~2.25 MB raw ciphertext
const MIN_PBKDF2_ITERATIONS = 200_000;
const VAULT_ID_RE = /^[0-9a-f]{32}$/;
const AUTH_TOKEN_RE = /^[0-9a-f]{64}$/;

export interface Env {
  DB: D1Database;
  BUCKET: R2Bucket;
}

interface VaultRow {
  vault_id: string;
  auth_token_hash: string;
  kdf_salt: string | null;
  global_rev: number;
  created_at_ms: number;
  updated_at_ms: number;
}

interface ScopeRow {
  vault_id: string;
  scope: string;
  rev: number;
  r2_key: string;
  payload_sha256: string;
  size_bytes: number;
  cipher: string;
  kdf: string;
  iterations: number;
  salt: string;
  iv: string;
  schema_version: number;
  updated_by_device_id: string;
  updated_at_ms: number;
}

interface PutEnvelopeBody {
  cipher?: unknown;
  kdf?: unknown;
  iterations?: unknown;
  salt?: unknown;
  iv?: unknown;
  payload?: unknown;
  schemaVersion?: unknown;
  clientDeviceId?: unknown;
}

function isValidScope(s: string): s is SyncScope {
  return (VALID_SCOPES as readonly string[]).includes(s);
}

function parseEtagRevision(raw: string | undefined | null): number | null {
  if (!raw) return null;
  const cleaned = raw.trim().replace(/^W\//i, "").replace(/^"+|"+$/g, "");
  if (!/^\d+$/.test(cleaned)) return null;
  const n = Number(cleaned);
  return Number.isSafeInteger(n) && n >= 0 ? n : null;
}

function isValidBase64(str: string, exactDecodedBytes?: number): boolean {
  if (!str || str.length % 4 !== 0 || !/^[A-Za-z0-9+/]+={0,2}$/.test(str)) {
    return false;
  }
  try {
    const bin = atob(str);
    if (exactDecodedBytes !== undefined && bin.length !== exactDecodedBytes) {
      return false;
    }
    return bin.length > 0;
  } catch {
    return false;
  }
}

async function sha256Hex(input: string): Promise<string> {
  const bytes = new TextEncoder().encode(input);
  const digest = await crypto.subtle.digest("SHA-256", bytes);
  return Array.from(new Uint8Array(digest))
    .map((b) => b.toString(16).padStart(2, "0"))
    .join("");
}

function extractAuthCredentials(c: Context<{ Bindings: Env }>): { vaultId: string; authToken: string } | null {
  const vaultId = (c.req.header("X-ECUT-Vault-Id") ?? "").trim().toLowerCase();
  const authHeader = (c.req.header("Authorization") ?? "").trim();
  if (!VAULT_ID_RE.test(vaultId)) return null;
  const match = /^Bearer\s+([0-9a-fA-F]{64})$/.exec(authHeader);
  if (!match) return null;
  const authToken = match[1].toLowerCase();
  if (!AUTH_TOKEN_RE.test(authToken)) return null;
  return { vaultId, authToken };
}

async function buildScopeEnvelopeResponse(env: Env, row: ScopeRow) {
  const obj = await env.BUCKET.get(row.r2_key);
  if (!obj) {
    return null;
  }
  const payload = await obj.text();
  return {
    scope: row.scope,
    rev: row.rev,
    cipher: row.cipher,
    kdf: row.kdf,
    iterations: row.iterations,
    salt: row.salt,
    iv: row.iv,
    schemaVersion: row.schema_version,
    updatedByDeviceId: row.updated_by_device_id,
    updatedAtMillis: row.updated_at_ms,
    payloadSha256: row.payload_sha256,
    payload
  };
}

const app = new Hono<{ Bindings: Env }>();

app.get("/health", (c) => {
  return c.json({
    ok: true,
    service: "ecut-toolkit-sync",
    version: "1.0.0",
    scopes: VALID_SCOPES
  });
});

app.get("/v1/sync/meta", async (c) => {
  const creds = extractAuthCredentials(c);
  if (!creds) {
    return c.json({ error: "INVALID_AUTH_HEADERS" }, 401);
  }
  const tokenHash = await sha256Hex(creds.authToken);

  const vault = await c.env.DB.prepare(
    "SELECT vault_id, auth_token_hash, kdf_salt, global_rev, created_at_ms, updated_at_ms FROM vaults WHERE vault_id = ?"
  )
    .bind(creds.vaultId)
    .first<VaultRow>();

  if (!vault) {
    const ifNoneMatch = parseEtagRevision(c.req.header("If-None-Match"));
    if (ifNoneMatch === 0) {
      return c.body(null, 304, { ETag: '"0"' });
    }
    return c.json(
      {
        vaultId: creds.vaultId,
        exists: false,
        globalRev: 0,
        kdfSalt: null,
        scopes: {}
      },
      200,
      { ETag: '"0"' }
    );
  }

  if (vault.auth_token_hash !== tokenHash) {
    return c.json({ error: "UNAUTHORIZED" }, 401);
  }

  const ifNoneMatch = parseEtagRevision(c.req.header("If-None-Match"));
  if (ifNoneMatch !== null && ifNoneMatch === vault.global_rev) {
    return c.body(null, 304, { ETag: `"${vault.global_rev}"` });
  }

  const rows = await c.env.DB.prepare(
    "SELECT scope, rev, payload_sha256, size_bytes, updated_by_device_id, updated_at_ms FROM scope_entries WHERE vault_id = ?"
  )
    .bind(creds.vaultId)
    .all<Pick<ScopeRow, "scope" | "rev" | "payload_sha256" | "size_bytes" | "updated_by_device_id" | "updated_at_ms">>();

  const scopes: Record<string, unknown> = {};
  for (const r of rows.results) {
    scopes[r.scope] = {
      rev: r.rev,
      sha256: r.payload_sha256,
      sizeBytes: r.size_bytes,
      updatedByDeviceId: r.updated_by_device_id,
      updatedAtMillis: r.updated_at_ms
    };
  }

  return c.json(
    {
      vaultId: creds.vaultId,
      exists: true,
      globalRev: vault.global_rev,
      kdfSalt: vault.kdf_salt,
      updatedAtMillis: vault.updated_at_ms,
      scopes
    },
    200,
    { ETag: `"${vault.global_rev}"` }
  );
});

app.get("/v1/sync/scopes/:scope", async (c) => {
  const scope = c.req.param("scope");
  if (!isValidScope(scope)) {
    return c.json({ error: "INVALID_SCOPE" }, 400);
  }

  const creds = extractAuthCredentials(c);
  if (!creds) {
    return c.json({ error: "INVALID_AUTH_HEADERS" }, 401);
  }
  const tokenHash = await sha256Hex(creds.authToken);

  const vault = await c.env.DB.prepare(
    "SELECT vault_id, auth_token_hash, kdf_salt, global_rev FROM vaults WHERE vault_id = ?"
  )
    .bind(creds.vaultId)
    .first<VaultRow>();

  if (!vault) {
    return c.json({ error: "SCOPE_NOT_FOUND", scope, rev: 0 }, 404);
  }
  if (vault.auth_token_hash !== tokenHash) {
    return c.json({ error: "UNAUTHORIZED" }, 401);
  }

  const row = await c.env.DB.prepare(
    "SELECT * FROM scope_entries WHERE vault_id = ? AND scope = ?"
  )
    .bind(creds.vaultId, scope)
    .first<ScopeRow>();

  if (!row) {
    return c.json({ error: "SCOPE_NOT_FOUND", scope, rev: 0, kdfSalt: vault.kdf_salt }, 404);
  }

  const ifNoneMatch = parseEtagRevision(c.req.header("If-None-Match"));
  if (ifNoneMatch !== null && ifNoneMatch === row.rev) {
    return c.body(null, 304, { ETag: `"${row.rev}"` });
  }

  const envelope = await buildScopeEnvelopeResponse(c.env, row);
  if (!envelope) {
    return c.json({ error: "BLOB_MISSING", scope, rev: row.rev }, 500);
  }

  return c.json(envelope, 200, { ETag: `"${row.rev}"` });
});

app.put("/v1/sync/scopes/:scope", async (c) => {
  const scope = c.req.param("scope");
  if (!isValidScope(scope)) {
    return c.json({ error: "INVALID_SCOPE" }, 400);
  }

  const creds = extractAuthCredentials(c);
  if (!creds) {
    return c.json({ error: "INVALID_AUTH_HEADERS" }, 401);
  }
  const expectedRev = parseEtagRevision(c.req.header("If-Match"));
  if (expectedRev === null) {
    return c.json({ error: "MISSING_OR_INVALID_IF_MATCH" }, 428);
  }

  let body: PutEnvelopeBody;
  try {
    body = await c.req.json<PutEnvelopeBody>();
  } catch {
    return c.json({ error: "INVALID_JSON_BODY" }, 400);
  }

  const cipher = typeof body.cipher === "string" ? body.cipher.trim() : "";
  const kdf = typeof body.kdf === "string" ? body.kdf.trim() : "";
  const iterations = typeof body.iterations === "number" ? Math.trunc(body.iterations) : 0;
  const salt = typeof body.salt === "string" ? body.salt.trim() : "";
  const iv = typeof body.iv === "string" ? body.iv.trim() : "";
  const payload = typeof body.payload === "string" ? body.payload.trim() : "";
  const schemaVersion = typeof body.schemaVersion === "number" ? Math.trunc(body.schemaVersion) : 2;
  const clientDeviceId =
    typeof body.clientDeviceId === "string" ? body.clientDeviceId.trim().toLowerCase().slice(0, 64) : "";

  if (cipher !== "aes-256-gcm-v1" || kdf !== "pbkdf2-hmac-sha256" || iterations < MIN_PBKDF2_ITERATIONS) {
    return c.json({ error: "UNSUPPORTED_CRYPTO_PARAMS" }, 400);
  }
  if (!isValidBase64(salt, 16) || !isValidBase64(iv, 12) || !isValidBase64(payload)) {
    return c.json({ error: "INVALID_ENVELOPE_ENCODING" }, 400);
  }
  if (payload.length > MAX_PAYLOAD_BASE64_BYTES) {
    return c.json({ error: "PAYLOAD_TOO_LARGE" }, 413);
  }

  const tokenHash = await sha256Hex(creds.authToken);
  const nowMs = Date.now();

  // Ensure vault exists (or verify ownership)
  let vault = await c.env.DB.prepare(
    "SELECT vault_id, auth_token_hash, kdf_salt, global_rev FROM vaults WHERE vault_id = ?"
  )
    .bind(creds.vaultId)
    .first<VaultRow>();

  if (!vault) {
    if (expectedRev !== 0) {
      return c.json({ error: "VAULT_NOT_FOUND", currentRev: 0 }, 404);
    }
    await c.env.DB.prepare(
      "INSERT INTO vaults (vault_id, auth_token_hash, kdf_salt, global_rev, created_at_ms, updated_at_ms) VALUES (?, ?, ?, 0, ?, ?) ON CONFLICT(vault_id) DO NOTHING"
    )
      .bind(creds.vaultId, tokenHash, salt, nowMs, nowMs)
      .run();

    vault = await c.env.DB.prepare(
      "SELECT vault_id, auth_token_hash, kdf_salt, global_rev FROM vaults WHERE vault_id = ?"
    )
      .bind(creds.vaultId)
      .first<VaultRow>();
    if (!vault) {
      return c.json({ error: "VAULT_INIT_FAILED" }, 500);
    }
  }

  if (vault.auth_token_hash !== tokenHash) {
    return c.json({ error: "UNAUTHORIZED" }, 401);
  }

  const existing = await c.env.DB.prepare(
    "SELECT * FROM scope_entries WHERE vault_id = ? AND scope = ?"
  )
    .bind(creds.vaultId, scope)
    .first<ScopeRow>();

  const currentRev = existing?.rev ?? 0;
  if (expectedRev !== currentRev) {
    if (existing) {
      const latestEnvelope = await buildScopeEnvelopeResponse(c.env, existing);
      return c.json(
        {
          error: "CONFLICT",
          currentRev,
          ...(latestEnvelope ?? {})
        },
        409,
        { ETag: `"${currentRev}"` }
      );
    }
    return c.json({ error: "CONFLICT", currentRev: 0 }, 409, { ETag: '"0"' });
  }

  const nextRev = currentRev + 1;
  const payloadSha256 = await sha256Hex(payload);
  const newR2Key = `${creds.vaultId}/${scope}.v${nextRev}.${crypto.randomUUID()}.enc`;

  await c.env.BUCKET.put(newR2Key, payload, {
    httpMetadata: { contentType: "text/plain; charset=utf-8" }
  });

  let committed = false;
  if (expectedRev === 0) {
    const res = await c.env.DB.prepare(
      `INSERT INTO scope_entries (
         vault_id, scope, rev, r2_key, payload_sha256, size_bytes,
         cipher, kdf, iterations, salt, iv, schema_version, updated_by_device_id, updated_at_ms
       ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
       ON CONFLICT(vault_id, scope) DO NOTHING`
    )
      .bind(
        creds.vaultId,
        scope,
        nextRev,
        newR2Key,
        payloadSha256,
        payload.length,
        cipher,
        kdf,
        iterations,
        salt,
        iv,
        schemaVersion,
        clientDeviceId,
        nowMs
      )
      .run();
    committed = (res.meta.changes ?? 0) === 1;
  } else {
    const res = await c.env.DB.prepare(
      `UPDATE scope_entries
       SET rev = ?, r2_key = ?, payload_sha256 = ?, size_bytes = ?,
           cipher = ?, kdf = ?, iterations = ?, salt = ?, iv = ?,
           schema_version = ?, updated_by_device_id = ?, updated_at_ms = ?
       WHERE vault_id = ? AND scope = ? AND rev = ?`
    )
      .bind(
        nextRev,
        newR2Key,
        payloadSha256,
        payload.length,
        cipher,
        kdf,
        iterations,
        salt,
        iv,
        schemaVersion,
        clientDeviceId,
        nowMs,
        creds.vaultId,
        scope,
        expectedRev
      )
      .run();
    committed = (res.meta.changes ?? 0) === 1;
  }

  if (!committed) {
    // Lost concurrent race: clean up orphaned R2 object and return latest state
    c.executionCtx.waitUntil(c.env.BUCKET.delete(newR2Key));
    const winner = await c.env.DB.prepare(
      "SELECT * FROM scope_entries WHERE vault_id = ? AND scope = ?"
    )
      .bind(creds.vaultId, scope)
      .first<ScopeRow>();
    if (winner) {
      const latestEnvelope = await buildScopeEnvelopeResponse(c.env, winner);
      return c.json(
        {
          error: "CONFLICT",
          currentRev: winner.rev,
          ...(latestEnvelope ?? {})
        },
        409,
        { ETag: `"${winner.rev}"` }
      );
    }
    return c.json({ error: "CONFLICT", currentRev: 0 }, 409);
  }

  await c.env.DB.prepare(
    "UPDATE vaults SET global_rev = global_rev + 1, kdf_salt = COALESCE(kdf_salt, ?), updated_at_ms = ? WHERE vault_id = ?"
  )
    .bind(salt, nowMs, creds.vaultId)
    .run();

  if (existing?.r2_key && existing.r2_key !== newR2Key) {
    c.executionCtx.waitUntil(c.env.BUCKET.delete(existing.r2_key));
  }

  const updatedVault = await c.env.DB.prepare("SELECT global_rev, kdf_salt FROM vaults WHERE vault_id = ?")
    .bind(creds.vaultId)
    .first<{ global_rev: number; kdf_salt: string | null }>();

  return c.json(
    {
      scope,
      rev: nextRev,
      globalRev: updatedVault?.global_rev ?? nextRev,
      salt: updatedVault?.kdf_salt ?? salt,
      payloadSha256,
      updatedAtMillis: nowMs
    },
    200,
    { ETag: `"${nextRev}"` }
  );
});

app.delete("/v1/sync/vault", async (c) => {
  const creds = extractAuthCredentials(c);
  if (!creds) {
    return c.json({ error: "INVALID_AUTH_HEADERS" }, 401);
  }
  const tokenHash = await sha256Hex(creds.authToken);

  const vault = await c.env.DB.prepare(
    "SELECT vault_id, auth_token_hash FROM vaults WHERE vault_id = ?"
  )
    .bind(creds.vaultId)
    .first<VaultRow>();

  if (!vault) {
    return c.json({ deleted: true, vaultId: creds.vaultId });
  }
  if (vault.auth_token_hash !== tokenHash) {
    return c.json({ error: "UNAUTHORIZED" }, 401);
  }

  const rows = await c.env.DB.prepare(
    "SELECT r2_key FROM scope_entries WHERE vault_id = ?"
  )
    .bind(creds.vaultId)
    .all<{ r2_key: string }>();

  const keys = rows.results.map((r) => r.r2_key).filter(Boolean);
  if (keys.length > 0) {
    await Promise.all(keys.map((k) => c.env.BUCKET.delete(k)));
  }

  await c.env.DB.prepare("DELETE FROM scope_entries WHERE vault_id = ?").bind(creds.vaultId).run();
  await c.env.DB.prepare("DELETE FROM vaults WHERE vault_id = ?").bind(creds.vaultId).run();

  return c.json({ deleted: true, vaultId: creds.vaultId });
});

export default app;
