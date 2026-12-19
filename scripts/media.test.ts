// Offline policy and Compose checks. No storage credentials or public ports.
import { expect, test } from "bun:test";
import { resolve } from "node:path";
import application from "../media/identity-policy.json";
import delivery from "../media/cdn-policy.json";
import cors from "../media/cors.json";
import lifecycle from "../media/lifecycle.json";

const cwd = resolve(import.meta.dir, "..");
const config = {
  PATH: process.env.PATH, HOME: process.env.HOME, RBLE_DATA_ROOT: "/fixture/data",
  MEDIA_S3_ENDPOINT: "https://upload.example.org", MEDIA_S3_BUCKET: "rble-media",
  MEDIA_S3_ACCESS_KEY_FILE: "/fixture/application/id", MEDIA_S3_SECRET_KEY_FILE: "/fixture/application/key",
  MEDIA_PUBLIC_BASE_URL: "https://cdn.example.org/images",
  RBLE_STORAGE_ACCESS_FILE: "/fixture/admin/id", RBLE_STORAGE_SECRET_FILE: "/fixture/admin/key",
  RBLE_OBJECTS_ROOT: "/fixture/objects",
};
function compose(overlays: string[], env: NodeJS.ProcessEnv = config) {
  const files = ["managed", "storage", ...overlays].flatMap(name => ["-f", "compose." + name + ".yaml"]);
  return Bun.spawnSync(["docker", "compose", "--env-file", "/dev/null", "-p", "rble-check", ...files,
    "config", "--format", "json"], { cwd, env, stdout: "pipe", stderr: "pipe" });
}

test("storage is opt-in and fails closed without application key paths", () => {
  const base = compose([]);
  expect(base.exitCode).toBe(0);
  const { services } = JSON.parse(base.stdout.toString());
  expect(Object.keys(services).sort()).toEqual(["accounts", "server"]);
  expect(services.accounts.environment.MEDIA_S3_ENDPOINT).toBeUndefined();
  expect(services.accounts.secrets).toBeUndefined();
  for (const name of ["MEDIA_S3_ACCESS_KEY_FILE", "MEDIA_S3_SECRET_KEY_FILE", "MEDIA_S3_ENDPOINT",
    "MEDIA_PUBLIC_BASE_URL", "MEDIA_S3_BUCKET"])
    expect(compose(["media"], { ...config, [name]: "" }).exitCode).not.toBe(0);
});

test("voice has no S3 secrets and storage administration stays isolated", () => {
  const result = compose(["media", "rustfs"]);
  expect(result.exitCode).toBe(0);
  const { services, secrets } = JSON.parse(result.stdout.toString());
  const { accounts, server, storage } = services;
  const sources = (s: { secrets: {source: string}[] }) => s.secrets.map(v => v.source).sort();
  expect(server.secrets).toBeUndefined();
  expect(sources(accounts)).toEqual(["media_access", "media_secret"]);
  expect(sources(storage)).toEqual(["storage_access", "storage_secret"]);
  expect(secrets.media_secret.file).toBe(config.MEDIA_S3_SECRET_KEY_FILE);
  expect(secrets.storage_secret.file).toBe(config.RBLE_STORAGE_SECRET_FILE);
  expect(accounts.environment.MEDIA_S3_ALLOW_HTTP).toBe("0");
  expect(accounts.environment.MEDIA_S3_SECRET_KEY_FILE).toBe("/run/secrets/media_secret");
  expect(storage.user).toBe("10002:10002");
  expect(storage.read_only).toBe(true);
  expect(storage.cap_drop).toEqual(["ALL"]);
  expect(storage.ports).toHaveLength(1);
  expect(storage.ports[0].host_ip).toBe("127.0.0.1");
  expect(storage.environment.RUSTFS_CONSOLE_ENABLE).toBe("false");
  expect(storage.volumes).toHaveLength(1);
  expect(storage.volumes[0].source).toBe(config.RBLE_OBJECTS_ROOT);
  expect(storage.volumes[0].target).toBe("/objects");
});

test("lifecycle, CDN and application identities cannot cross object prefixes", () => {
  const bucket = "arn:aws:s3:::rble-media/";
  expect(delivery.Statement).toEqual([{
    Sid: "ReadOnlyPublishedMedia", Effect: "Allow", Action: "s3:GetObject", Resource: bucket + "media/*",
  }]);
  expect(application.Statement).toHaveLength(3);
  for (const [i, prefix] of ["incoming/", "media/", "private/*/"].entries()) {
    const stmt = application.Statement[i];
    expect(Object.keys(stmt).sort()).toEqual(["Action", "Effect", "Resource", "Sid"]);
    expect(stmt.Resource).toBe(bucket + prefix + "*");
    expect(stmt.Effect).toBe("Allow");
    expect(stmt.Action).toEqual(["s3:PutObject", "s3:GetObject", ...(i ? ["s3:DeleteObject"] : [])]);
  }
  expect(lifecycle.Rules).toHaveLength(1);
  expect(lifecycle.Rules[0].Filter).toEqual({ Prefix: "incoming/" });
  expect(lifecycle.Rules[0].Expiration.Days).toBe(1);
  expect(cors.CORSRules).toHaveLength(1);
  expect(cors.CORSRules[0].AllowedMethods).toEqual(["PUT"]);
  expect(cors.CORSRules[0].AllowedOrigins).toEqual(["https://admin.example.org"]);
  expect(cors.CORSRules[0].AllowedHeaders).toContain("x-amz-checksum-sha256");
});

test("direct TLS loads a dedicated read-only directory without exposing ACME to object storage", () => {
  const overlays = ["rustfs", "rustfs-tls"];
  expect(compose(overlays).exitCode).not.toBe(0);
  const dir = "/fixture/tls/storage";
  const result = compose(overlays, { ...config, RBLE_STORAGE_TLS_DIR: dir });
  expect(result.exitCode).toBe(0);
  const { services } = JSON.parse(result.stdout.toString());
  const { storage } = services;
  const mount = storage.volumes.find((v: { source: string }) => v.source === dir);
  expect(mount.read_only).toBe(true);
  expect(mount.target).toBe("/run/storage-tls");
  expect(storage.environment.RUSTFS_TLS_PATH).toBe(mount.target);
  expect(storage.environment.RUSTFS_TLS_RELOAD_ENABLE).toBe("true");
  expect(storage.environment.RUSTFS_TLS_RELOAD_INTERVAL).toBe("5");
  expect(storage.ports).toHaveLength(1);
  expect(JSON.stringify(services.accounts)).not.toContain(dir);
  expect(JSON.stringify(services.server)).not.toContain(dir);
});
