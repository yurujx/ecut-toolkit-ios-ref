import { describe, it, expect, beforeEach } from "vitest";
import app, { type Env } from "../src/index";

/**
 * Minimal in-memory D1 + R2 mock implementing the exact SQL statements & R2 calls
 * used by src/index.ts, so tests run deterministically in Node without workerd.
 */
function createMockEnv(): Env {
  const vaults = new Map<string, any>();
  const scopes = new Map<string, any>();
  const r2 = new Map<string, string>();

  const BUCKET = {
    async put(key: string, value: string) {
      r2.set(key, value);
    },
    async get(key: string) {
      const val = r2.get(key);
      if (val === undefined) return null;
      return {
        async text() {
          return val;
        }
      };
    },
    async delete(key: string) {
      r2.delete(key);
    }
  } as unknown as R2Bucket;

  const DB = {
    prepare(sql: string) {
      const normalized = sql.replace(/\s+/g, " ").trim();
      let bound: any[] = [];
      const stmt = {
        bind(...args: any[]) {
          bound = args;
          return stmt;
        },
        async first<T = any>(): Promise<T | null> {
          if (normalized.startsWith("SELECT vault_id, auth_token_hash")) {
            return (vaults.get(bound[0]) ?? null) as T | null;
          }
          if (normalized.startsWith("SELECT global_rev, kdf_salt FROM vaults")) {
            return (vaults.get(bound[0]) ?? null) as T | null;
          }
          if (normalized.startsWith("SELECT * FROM scope_entries WHERE vault_id = ? AND scope = ?")) {
            return (scopes.get(`${bound[0]}::${bound[1]}`) ?? null) as T | null;
          }
          throw new Error(`Unhandled first SQL: ${normalized}`);
        },
        async all<T = any>() {
          if (normalized.includes("FROM scope_entries WHERE vault_id = ?")) {
            const vid = bound[0];
            const results = Array.from(scopes.values()).filter((r) => r.vault_id === vid);
            return { results: results as T[] };
          }
          throw new Error(`Unhandled all SQL: ${normalized}`);
        },
        async run() {
          if (normalized.startsWith("INSERT INTO vaults")) {
            const [vault_id, auth_token_hash, kdf_salt, created_at_ms, updated_at_ms] = bound;
            if (!vaults.has(vault_id)) {
              vaults.set(vault_id, {
                vault_id,
                auth_token_hash,
                kdf_salt,
                global_rev: 0,
                created_at_ms,
                updated_at_ms
              });
              return { meta: { changes: 1 } };
            }
            return { meta: { changes: 0 } };
          }
          if (normalized.startsWith("INSERT INTO scope_entries")) {
            const [
              vault_id,
              scope,
              rev,
              r2_key,
              payload_sha256,
              size_bytes,
              cipher,
              kdf,
              iterations,
              salt,
              iv,
              schema_version,
              updated_by_device_id,
              updated_at_ms
            ] = bound;
            const pk = `${vault_id}::${scope}`;
            if (scopes.has(pk)) {
              return { meta: { changes: 0 } };
            }
            scopes.set(pk, {
              vault_id,
              scope,
              rev,
              r2_key,
              payload_sha256,
              size_bytes,
              cipher,
              kdf,
              iterations,
              salt,
              iv,
              schema_version,
              updated_by_device_id,
              updated_at_ms
            });
            return { meta: { changes: 1 } };
          }
          if (normalized.startsWith("UPDATE scope_entries")) {
            const [
              rev,
              r2_key,
              payload_sha256,
              size_bytes,
              cipher,
              kdf,
              iterations,
              salt,
              iv,
              schema_version,
              updated_by_device_id,
              updated_at_ms,
              vault_id,
              scope,
              expectedRev
            ] = bound;
            const pk = `${vault_id}::${scope}`;
            const cur = scopes.get(pk);
            if (!cur || cur.rev !== expectedRev) {
              return { meta: { changes: 0 } };
            }
            scopes.set(pk, {
              vault_id,
              scope,
              rev,
              r2_key,
              payload_sha256,
              size_bytes,
              cipher,
              kdf,
              iterations,
              salt,
              iv,
              schema_version,
              updated_by_device_id,
              updated_at_ms
            });
            return { meta: { changes: 1 } };
          }
          if (normalized.startsWith("UPDATE vaults SET global_rev = global_rev + 1")) {
            const [salt, updated_at_ms, vault_id] = bound;
            const v = vaults.get(vault_id);
            if (!v) return { meta: { changes: 0 } };
            v.global_rev += 1;
            if (!v.kdf_salt) v.kdf_salt = salt;
            v.updated_at_ms = updated_at_ms;
            return { meta: { changes: 1 } };
          }
          if (normalized.startsWith("DELETE FROM scope_entries WHERE vault_id = ?")) {
            const vid = bound[0];
            let changes = 0;
            for (const [k, v] of scopes.entries()) {
              if (v.vault_id === vid) {
                scopes.delete(k);
                changes++;
              }
            }
            return { meta: { changes } };
          }
          if (normalized.startsWith("DELETE FROM vaults WHERE vault_id = ?")) {
            const deleted = vaults.delete(bound[0]) ? 1 : 0;
            return { meta: { changes: deleted } };
          }
          throw new Error(`Unhandled run SQL: ${normalized}`);
        }
      };
      return stmt;
    }
  } as unknown as D1Database;

  return { DB, BUCKET };
}

const mockCtx = {
  waitUntil() {},
  passThroughOnException() {},
  props: {}
} as unknown as ExecutionContext;

// eslint-disable-next-line @typescript-eslint/no-explicit-any
async function readJson(res: Response): Promise<Record<string, any>> {
  return (await res.json()) as Record<string, any>;
}

const VAULT_ID = "0123456789abcdef0123456789abcdef";
const AUTH_TOKEN = "a".repeat(64);
const WRONG_TOKEN = "b".repeat(64);
const SALT_16B = Buffer.from("0123456789abcdef").toString("base64");
const IV_12B = Buffer.from("0123456789ab").toString("base64");
const PAYLOAD_B64 = Buffer.from('{"reminders":[]}').toString("base64");

function authHeaders(token = AUTH_TOKEN, extra: Record<string, string> = {}) {
  return {
    "X-ECUT-Vault-Id": VAULT_ID,
    Authorization: `Bearer ${token}`,
    ...extra
  };
}

describe("ECUT Toolkit Sync Worker", () => {
  let env: Env;

  beforeEach(() => {
    env = createMockEnv();
  });

  it("returns ok on /health", async () => {
    const res = await app.request("/health", {}, env, mockCtx);
    expect(res.status).toBe(200);
    const json = await readJson(res);
    expect(json.ok).toBe(true);
    expect(json.scopes).toEqual(["manual_courses", "reminders", "prefs", "edu_snapshot"]);
  });

  it("handles initial meta, 304 ETag, PUT, GET, 409 conflict, and DELETE", async () => {
    // 1. Initial meta -> exists: false, ETag: "0"
    const m0 = await app.request("/v1/sync/meta", { headers: authHeaders() }, env, mockCtx);
    expect(m0.status).toBe(200);
    expect(m0.headers.get("ETag")).toBe('"0"');
    const m0Body = await readJson(m0);
    expect(m0Body.exists).toBe(false);
    expect(m0Body.globalRev).toBe(0);

    // 2. Meta with If-None-Match: "0" -> 304
    const m304 = await app.request(
      "/v1/sync/meta",
      { headers: authHeaders(AUTH_TOKEN, { "If-None-Match": '"0"' }) },
      env,
      mockCtx
    );
    expect(m304.status).toBe(304);

    // 3. PUT reminders rev 0 -> 1
    const put1 = await app.request(
      "/v1/sync/scopes/reminders",
      {
        method: "PUT",
        headers: authHeaders(AUTH_TOKEN, {
          "If-Match": '"0"',
          "Content-Type": "application/json"
        }),
        body: JSON.stringify({
          cipher: "aes-256-gcm-v1",
          kdf: "pbkdf2-hmac-sha256",
          iterations: 200000,
          salt: SALT_16B,
          iv: IV_12B,
          schemaVersion: 2,
          clientDeviceId: "dev-ios-1",
          payload: PAYLOAD_B64
        })
      },
      env,
      mockCtx
    );
    expect(put1.status).toBe(200);
    expect(put1.headers.get("ETag")).toBe('"1"');
    const put1Body = await readJson(put1);
    expect(put1Body.rev).toBe(1);
    expect(put1Body.globalRev).toBe(1);

    // 4. Wrong token -> 401
    const badAuth = await app.request(
      "/v1/sync/scopes/reminders",
      { headers: authHeaders(WRONG_TOKEN) },
      env,
      mockCtx
    );
    expect(badAuth.status).toBe(401);

    // 5. GET scope -> 200 + ETag "1", and 304 on If-None-Match
    const get1 = await app.request("/v1/sync/scopes/reminders", { headers: authHeaders() }, env, mockCtx);
    expect(get1.status).toBe(200);
    expect(get1.headers.get("ETag")).toBe('"1"');
    const get1Body = await readJson(get1);
    expect(get1Body.payload).toBe(PAYLOAD_B64);
    expect(get1Body.salt).toBe(SALT_16B);

    const get304 = await app.request(
      "/v1/sync/scopes/reminders",
      { headers: authHeaders(AUTH_TOKEN, { "If-None-Match": '"1"' }) },
      env,
      mockCtx
    );
    expect(get304.status).toBe(304);

    // 6. Stale If-Match: "0" -> 409 Conflict with latest envelope
    const conflict = await app.request(
      "/v1/sync/scopes/reminders",
      {
        method: "PUT",
        headers: authHeaders(AUTH_TOKEN, {
          "If-Match": "0",
          "Content-Type": "application/json"
        }),
        body: JSON.stringify({
          cipher: "aes-256-gcm-v1",
          kdf: "pbkdf2-hmac-sha256",
          iterations: 200000,
          salt: SALT_16B,
          iv: IV_12B,
          payload: PAYLOAD_B64
        })
      },
      env,
      mockCtx
    );
    expect(conflict.status).toBe(409);
    const conflictBody = await readJson(conflict);
    expect(conflictBody.currentRev).toBe(1);
    expect(conflictBody.payload).toBe(PAYLOAD_B64);

    // 7. DELETE vault -> clears D1 & R2
    const del = await app.request(
      "/v1/sync/vault",
      { method: "DELETE", headers: authHeaders() },
      env,
      mockCtx
    );
    expect(del.status).toBe(200);

    const mAfter = await app.request("/v1/sync/meta", { headers: authHeaders() }, env, mockCtx);
    const mAfterBody = await readJson(mAfter);
    expect(mAfterBody.exists).toBe(false);
  });

  it("rejects invalid crypto params and invalid scope", async () => {
    const badScope = await app.request("/v1/sync/scopes/unknown", { headers: authHeaders() }, env, mockCtx);
    expect(badScope.status).toBe(400);

    const badIter = await app.request(
      "/v1/sync/scopes/prefs",
      {
        method: "PUT",
        headers: authHeaders(AUTH_TOKEN, { "If-Match": "0", "Content-Type": "application/json" }),
        body: JSON.stringify({
          cipher: "aes-256-gcm-v1",
          kdf: "pbkdf2-hmac-sha256",
          iterations: 1000,
          salt: SALT_16B,
          iv: IV_12B,
          payload: PAYLOAD_B64
        })
      },
      env,
      mockCtx
    );
    expect(badIter.status).toBe(400);
  });
});
