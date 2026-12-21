# Rble Docker

[服务端 · Server](https://github.com/isTrih/rble) · [中文部署指南](https://github.com/isTrih/rble-docs/blob/main/guides/zh/managed.md) · [English installation guide](https://github.com/isTrih/rble-docs/blob/main/guides/en/managed.md)

在 Linux 上使用 Docker Engine、BuildKit 和新版 Compose v2。默认仅发布回环端口。两个部署模式独立选择，切换前先完成备份与恢复演练。

| 模式 · Mode | 入口 · Entry | 内容 · Services |
| --- | --- | --- |
| 账号托管 · Managed | [compose.managed.yaml](compose.managed.yaml) + [compose.storage.yaml](compose.storage.yaml) | Rust HTTPS/WSS 64739，语音 TLS/UDP 64738，两套 SQLite |
| 独立语音 · Standalone | [compose.yaml](compose.yaml) | Guest voice only, pinned [legacy relay](https://github.com/isTrih/rble/commit/d9836588a9d5d047acb1d747df42826b5fed721a) |

## 托管模式 · Managed deployment

### 1. 固定源码构建 · Build

In a new directory, check out these two repositories side by side. Use a local Linux Docker context. The [build workflow](.github/workflows/managed.yml) pins the reviewed public core commit. Keep this shell and directory for all managed commands.

```sh
git clone --branch main https://github.com/isTrih/rble-docker.git
git clone --branch feat/community-directory https://github.com/isTrih/rble.git
cd rble-docker
export RBLE_REV=$(sed -n 's/^  RBLE_REV: //p' .github/workflows/managed.yml)
test "${#RBLE_REV}" -eq 40
git -C ../rble switch --detach "$RBLE_REV"
git -C ../rble submodule update --init --recursive
export COMPOSE_PROJECT_NAME=rble-managed
export COMPOSE_FILE=compose.managed.yaml:compose.storage.yaml
export RBLE_DATA_ROOT=/srv/rble-data
docker compose config -q
docker compose build
bash scripts/test-managed.sh
```

测试在独立项目中生成短期证书和临时目录，关闭外部网络与端口，验证证书匹配、空库拒绝、初始化、两端 TLS、容器权限与重建后的持久化。测试不会启动正式项目。

### 2. 全新安装 · Provision once

Supply a valid certificate chain and matching PEM key, with a name or IP that clients will verify. Use a trusted, existing parent directory. The script refuses to replace an existing root. Store secrets outside all checkouts. On Linux with UID remapping, verify the host mappings for container UID 10001.

```sh
sudo bash scripts/prepare-managed.sh "$RBLE_DATA_ROOT" /etc/rble/tls/fullchain.pem /etc/rble/tls/privkey.pem
docker compose run --rm -T --no-deps accounts init
docker compose up -d --wait --no-build --pull never
docker compose ps
docker compose exec -T accounts rble-accounts check
docker compose exec -T server rble-health
```

首次 Owner 邀请保存在受限目录的 `private/first-admin.invite`，仅通过安全渠道交付。完成首次注册后核对引导文件已移除。普通邀请使用管理接口创建。管理台默认关闭，启用时将 `RBLE_ADMIN_ORIGIN` 设为精确的 HTTPS 来源，访问同源 `/admin/`。浏览器跨域许可单独由 `RBLE_CORS_ORIGINS` 控制。

| 持久路径 · Under `RBLE_DATA_ROOT` | 用途 · Contents |
| --- | --- |
| `accounts/registry.sqlite` | Accounts, roles, cosmetics, sessions, channel messages and audit |
| `private/` | Account TLS chain, private key and one-use bootstrap file |
| `voice/` | Voice state `rble.sqlite`, `rble.ini` and the relay's TLS pair |
| `czdb/` | Optional versioned IPv4 and IPv6 databases |

The services share only a restricted Unix socket volume. Both run as UID 10001 with read-only root filesystems and no added capabilities. Accounts must be healthy before voice starts. Loss of the identity service closes admission and expires voice leases. Guest and SuperUser login are disabled in managed mode.

### 3. 可选归属地 · Optional IP regions

追加 `:compose.czdb.yaml` 并指定 `CZDB_KEY_FILE`，使用受保护的宿主机文件和只读数据。自动更新模式再追加 `:compose.czdb-auto.yaml` 并指定 `CZDB_DOWNLOAD_URL_FILE`，只给予 accounts 对数据库目录的写权限。两个文件均须可由服务 UID 读取。禁止把下载链接或密钥放进 Git、日志或命令行。

Automatic mode checks after 15 days and skips downloads at the same version. It validates both files before switching. If an external updater changed `czdb/current` atomically, verify first and signal the identity process. Voice continues running.

```sh
docker compose exec -T accounts rble-accounts check-czdb
docker compose kill -s SIGUSR1 accounts
```

### 4. 更新与恢复 · Upgrade and restore

- Default ports bind to `127.0.0.1`. Before public access, configure `RBLE_BIND_IP`, TLS and network policy. Keep `allowping=true` inside voice for the health check. Keep the managed project name, storage mounts and overlays consistent between commands.
- 托管版语音可用 `docker compose kill -s HUP server` 热更新 `registerName`、`welcometext`、`serverpassword`、`timeout`、`textmessagelength` 和 `bandwidth`（16000–558000 bit/s）。无效批次整批拒绝。访客密码在托管认证中不生效。已配置的语音证书可用 `SIGUSR1` 重读。
- Back up both databases, private files, TLS, configuration and versioned location data at the same quiescent point. Stop writes first. Check both databases for integrity on an isolated restore. Record both previous image IDs and the Compose revision. Never remove persistent volumes from an active deployment.
- 先在隔离目录验证新镜像和迁移。停写并确认频道空闲后使用原项目、原服务名与原挂载替换镜像。若已迁移数据库，回滚时配套恢复升级前的两库、私有文件和两个旧镜像，核对撤销记录后再开放访问。详见[备份与恢复](https://github.com/isTrih/rble-docs/blob/main/guides/zh/backup.md)。

### 可选媒体存储 · Optional direct uploads

[部署与策略模板 · Setup and policies](media/README.md) · [S3 overlay](compose.media.yaml) · [RustFS](compose.rustfs.yaml) · [直连 TLS · Native TLS](compose.rustfs-tls.yaml)

默认关闭。头像、图片与视频由客户端直传对象存储。身份服务只处理凭证与元数据，原语音端口和持久目录保持不变。

Uploads go straight to object storage. The optional service and its administrator credentials are isolated from the voice process.

### 离线包 · Offline bundle

Build the deployment images locally with Docker. For an amd64 server on an Apple Silicon builder, export `DOCKER_DEFAULT_PLATFORM=linux/amd64` before building and verify the output with `docker image inspect`. Pushes and pull requests run validation only. The optional offline workflows build images only when an operator explicitly selects **Run workflow**.

For an independent offline test, download `rble-managed-linux-amd64` from a successful [managed build](https://github.com/isTrih/rble-docker/actions/workflows/managed.yml). Verify the source revisions against the trusted run and compare checksums before importing. Select the two versioned images via `RBLE_MANAGED_IMAGE` and `RBLE_ACCOUNT_IMAGE`. Continue with provisioning only for a new installation.

```sh
sha256sum -c SHA256SUMS
docker image load -i rble-managed-linux-amd64.tar.gz
export RBLE_MANAGED_IMAGE=$(sed -n '1p' images.txt)
export RBLE_ACCOUNT_IMAGE=$(sed -n '2p' images.txt)
docker image inspect --format '{{.Id}} {{.Architecture}}' "$RBLE_MANAGED_IMAGE" "$RBLE_ACCOUNT_IMAGE"
```

镜像加速前缀直接放在完整镜像引用前，保留命名空间、仓库和版本，并校验发布方摘要。带路径的前缀不能用于 Docker 守护进程的 `insecure-registries`。

## 独立语音 · Standalone voice

Use a fresh shell without the managed environment. This mode preserves the original guest relay and named volume. Keep projects and storage separate. The manually dispatched legacy workflow produces a single `rble-docker-linux-amd64` artifact.

```sh
git clone https://github.com/isTrih/rble-docker.git
cd rble-docker
docker compose up -d --build --wait
docker compose ps
```

首次启动在 `state` 持久卷内生成私密 `/data/rble.ini` 与随机访客密码，语音库在 `/data/rble.sqlite`。使用受保护的编辑器与安全渠道管理配置。仅在停服后用标准输入设置 SuperUser 密码。

```sh
docker compose stop server
systemd-ask-password 'Rble SuperUser' | docker compose run --rm -T --no-deps server -readsupw
docker compose up -d --wait
```

The pinned standalone image supports five live settings via `SIGHUP`, covering `registerName`, `welcometext`, `serverpassword`, `timeout` and `textmessagelength`. A bandwidth change on this image requires restart. Existing external certificates can be reloaded via `SIGUSR1`.

`bash scripts/backup.sh` 只适用于独立语音模式，会短暂停服。备份含敏感配置，请离线加密保存。托管模式请使用上面的双库恢复流程。

## 来源 · Attribution

Independent adaptation of [mumble-voip/mumble-docker](https://github.com/mumble-voip/mumble-docker/tree/bdde685b4b6aff730e01014915e248f7efc9c8cb). Preserve the [Docker license](LICENSE) and [server license](https://github.com/isTrih/rble/blob/main/LICENSE).
