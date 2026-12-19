# S3 直传与 CDN · Direct media storage

默认关闭。客户端向身份服务申请短时凭证后，直接 PUT 到 S3。应用只交换 JSON 和存储控制请求。S3 在桶内把校验过的文件从 `incoming/` 复制到独立随机的 `media/` 并复查，客户端从未获得成品写权限。复制会产生存储请求和临时双份容量。媒体故障不影响既有语音通话。

Disabled by default. Clients PUT directly to S3. The application handles JSON metadata, HEAD, in-bucket CopyObject and deletion. It never downloads, proxies, transcodes or buffers uploaded files. Copying has a request cost and temporarily doubles storage. The write grant cannot overwrite published objects.

## 1. 私有桶 · Private bucket

- 单独建桶。示例以 `rble-media` 为桶名。把两个 IAM 策略中的桶名替换成实际名称，使用两个独立主体。应用使用 [identity-policy.json](identity-policy.json)，CDN 回源使用 [cdn-policy.json](cdn-policy.json)。保持禁止公开列举和匿名写入。仅使成品前缀能经 CDN 读取。
- 把 [lifecycle.json](lifecycle.json) 合并到现有生命周期规则中，仅回收 `incoming/`。版本化桶需配置删除标记及历史版本保留策略。清理违规内容时，还需清除 CDN 缓存及检查历史版本。
- 原生客户端不需要 CORS。为受信浏览器管理工具启用直传时，先将 [cors.json](cors.json) 中的示例来源替换为管理工具的精确 HTTPS 来源。账号服务仍使用自己的 CORS 白名单。
- 成品地址应使用独立来源。可先用同一域名的独立 HTTPS 端口，后续再迁移至 CDN。给 CDN 配置正确的 Content-Type、`X-Content-Type-Options: nosniff` 和限制脚本的 CSP。客户端提交的 MIME、宽高、时长无法证明文件内容可信。下载后仍需在客户端做类型、解码资源上限与摘要校验。

Use separate, scoped IAM identities for the application and CDN. The sample policies target the bucket named above. Keep staging private. Merge the lifecycle rule only for staging. For versioned buckets, review retention and delete markers. Invalidate the CDN on takedown. Native apps require no CORS configuration. For browser-based upload tooling, set an exact origin. Serve media on a separate origin with nosniff and restrictive CSP. Treat metadata as untrusted and enforce client decoding budgets.

频道文件和私聊附件使用 `private/<随机标识>/<对象类型>`。仅给应用身份增加 [identity-policy.json](identity-policy.json) 中的私有对象权限。升级现有桶时保留原有密钥，先核对策略差异。禁止将 `private/` 加入 CDN 或匿名策略。验证匿名读取被拒绝，已授权的签名 Range 请求按段返回 206。下载签名在 60 秒后失效。

Keep channel files and private message attachments under `private/`. Update only the scoped application identity. Keep the same credentials and preserve the existing CDN policy. Test that anonymous GET fails and that an authorized signed range returns 206. Never log presigned URLs.

## 2. 接入服务 · Account service

在安全的 Compose 配置中设置下列项目，保留现有数据库持久化及证书挂载。应用密钥只用两个单独的 0600 文件传入，文件需由容器 UID 10001 可读。不要将密钥内容写入环境文件、命令行或构建上下文。

| 变量 · Setting | 作用 · Meaning |
| --- | --- |
| `MEDIA_S3_ENDPOINT` | 客户端与账号容器都能直达的 HTTPS 根地址。无路径、查询参数或认证信息。Same origin used for signing, PUT and verification. |
| `MEDIA_S3_REGION`, `MEDIA_S3_BUCKET`, `MEDIA_S3_STYLE` | 区域、专用桶与 `path` 或 `virtual` 寻址。Use the provider's exact region. |
| `MEDIA_S3_ACCESS_KEY_FILE`, `MEDIA_S3_SECRET_KEY_FILE` | 应用主体的私有文件绝对路径。Use absolute file paths, separate from storage administrator credentials. |
| `MEDIA_PUBLIC_BASE_URL` | 公开地址基址，可带路径。原生用户可用 HTTP 或 HTTPS，推荐独立 HTTPS CDN。Only relative object keys enter SQLite. |
| `MEDIA_USER_QUOTA_BYTES` | 每成员总容量，默认 2 GiB。Reservations and confirmed bytes both count. |
| `MEDIA_TOTAL_QUOTA_BYTES` | 可选全站上限。包含已确认、未过期的申请及待删除文件。An optional server cap for published, reserved and pending deletion bytes. Reserve additional disk for staging, backups and object metadata. |

```sh
# Start from the managed installation environment. Keep existing overlays.
export COMPOSE_FILE="${COMPOSE_FILE}:compose.media.yaml"
docker compose config -q
```

确认新版配套镜像、备份和迁移演练后再按托管模式部署。不要用旧身份镜像直接读取已迁移的数据库。管理员在角色页开放第 11 位上传权限，或按频道覆写。第 21 位用于管理存储与撤下。第 23 位独立控制频道文件上传。可见成员下载无需上传权限。默认普通成员权限保持不变。

Private communities can set `RBLE_UNMETERED_MEMBERS=1` on the account service. Members with live sessions share the server's `MEDIA_TOTAL_QUOTA_BYTES` without a per-user quota, upload frequency cap or per-IP request budget. This also applies to chat and private conversations. Login protection and channel authorization remain active. Leave this off to keep the standard multi-user limits.

私有社区可设置 `RBLE_UNMETERED_MEMBERS=1`。已认证的成员共享全站存储空间，不单设个人额度、上传频率和请求次数。登录防护、角色及频道权限、单个对象的格式与大小校验仍然生效。第三方 S3 使用同一套预签名直传流程，应用服务无需做流量整形。

Roll out the matching images after testing backup and restore. Grant upload bit 11 explicitly, optionally per channel. Bit 21 controls the moderation view. Channel file uploads require bit 23. Downloads inherit channel visibility. The dashboard shows logical quota usage, not backend billing. No grants or storage credentials are logged.

S3 compatibility requires SigV4 PUT with signed length, type, SHA-256 checksum and If-None-Match, checksum-enabled HEAD, conditional CopyObject with metadata replacement and DELETE. Check provider support before enabling uploads. AWS S3, R2, OSS, COS and MinIO may differ by version, region or policy. A failed check prevents publication. An unauthorised HEAD for a missing key may return HTTP 403 instead of 404. Keep the restricted policy and retry after uploading every part. `MEDIA_S3_ALLOW_HTTP=1` is restricted to disposable local tests.

## 3. 自建存储 · Self-hosting

可独立部署已有 MinIO，或使用本仓库的 RustFS 1.1.0 编排。RustFS 经真实联调。独立主机优先，尤其要避免与 UDP 语音共用拥塞链路。单节点示例没有冗余，必须另行备份。不要把存储写入容器可写层。

```sh
# Build on a trusted Mac or Linux machine with Docker, Bun, curl and unzip.
bun --no-env-file scripts/build-storage.ts amd64
# arm64 is available too. Optional second argument is a local official ZIP.
docker compose --env-file /dev/null -p rble-storage -f compose.rustfs.yaml config -q
docker compose --env-file /dev/null -p rble-storage -f compose.rustfs.yaml up -d
```

在执行两条 Compose 命令前，将 `RBLE_OBJECTS_ROOT` 指向已创建、可迁移的 0700 数据目录，`RBLE_STORAGE_ACCESS_FILE` 与 `RBLE_STORAGE_SECRET_FILE` 指向两份单独的 0600 管理凭据文件，均由 UID 10002 持有。不要授予账号服务访问这些文件的权限。若导入了带不同标签的镜像，将 `RBLE_STORAGE_IMAGE` 指向本机已核验的标签。构建脚本校验官方压缩包及许可证的 SHA-256。服务默认仅在回环端口 9000 监听，控制台关闭，限制 1 CPU 和 768 MiB。配置专用 HTTPS 入口，保留签名 Host、路径、请求头和查询参数，关闭请求体缓存和包含签名的访问日志。通过存储管理工具创建桶并应用上述策略。

Set the three paths before running Compose. Use a separate 0700 directory and two 0600 administrator files owned by UID 10002. Never grant the application access to them. Verify the imported image and set `RBLE_STORAGE_IMAGE` when re-tagged. The builder verifies the release ZIP and license. By default the store binds to loopback port 9000 with the console off and limits of 1 CPU and 768 MiB. Terminate TLS at a dedicated storage endpoint and preserve signed host, headers, path and query. Disable request buffering and sensitive query logging. Create the bucket with storage administration tools. This single-node example needs independent backups. Prefer a separate host and bandwidth budget from voice.

### RustFS 原生 HTTPS · Direct TLS

如需直连，在 storage 项目同时使用 `-f compose.rustfs.yaml -f compose.rustfs-tls.yaml`。设置 `RBLE_STORAGE_TLS_DIR` 指向只含存储服务证书链 `rustfs_cert.pem` 与私钥 `rustfs_key.pem` 的独立目录，属主保留为 root，通过组 10002 只读。使用相对链接时，目标必须位于挂载内。先在回环地址完成桶策略、生命周期和受限应用账号配置。验证证书，再按需设置 `RBLE_STORAGE_BIND_IP` 与 `RBLE_STORAGE_PORT`。客户端、签名服务及 S3 校验必须使用相同的主机名和端口。生产 TLS 的私钥与 ACME 账户严禁加入构建目录。

RustFS reloads its TLS pair every five seconds. Use a dedicated read-only directory with the two filenames above, readable by group 10002. Keep the ACME store outside the mount. Test over loopback before publishing a port. For example, a path-style endpoint `https://chat.example.org:64740` delivers published objects under `https://chat.example.org:64740/rble-media/media/`. Permit anonymous GET for the published prefix only if intentionally serving public assets directly.

跨架构构建会附加目标后缀，如 `rble-rustfs:1.1.0-amd64`。可选 `RBLE_LLVM_STRIP` 指向可信的 llvm-strip 降低调试段占用。Cross builds append the target architecture to the image tag. The optional strip tool only runs after the upstream archive passes verification.
