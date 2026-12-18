# Rble Docker

[服务端 · Server](https://github.com/isTrih/rble) · [中文文档](https://istrih.github.io/rble-docs/) · [English documentation](https://istrih.github.io/rble-docs/en/)

在 Linux 上使用 Docker Engine 和 Compose v2 构建 Rble。多阶段构建固定 [Rble 提交](https://github.com/isTrih/rble/commit/d9836588a9d5d047acb1d747df42826b5fed721a)，只复制服务端、配置模板及许可文件。镜像以非 root 用户运行，默认仅在宿主机回环地址发布端口。

Build the [pinned Rble server](https://github.com/isTrih/rble/commit/d9836588a9d5d047acb1d747df42826b5fed721a) on Linux with Docker Engine and Compose v2. The runtime operates as UID 10001 with a read-only root filesystem. No client, build tools or source tree are shipped.

## 启动 · Start

```sh
git clone https://github.com/isTrih/rble-docker.git
cd rble-docker
docker compose up -d --build --wait
docker compose ps
docker compose logs --tail 30 server
```

- 默认映射 `127.0.0.1:64738` 的 TCP 和 UDP。容器内监听 `0.0.0.0:64738`。同一 Docker 网络内也可访问服务，请隔离不受信任的容器。
- Host ports default to TCP and UDP on `127.0.0.1:64738`. The process listens on `0.0.0.0:64738` inside the container. Isolate untrusted containers on other networks.
- 首次启动在持久卷 `state` 中生成 `/data/rble.ini` 和随机访客密码。数据库在 `/data/rble.sqlite`。勿公开配置、私钥、数据库或备份。
- First boot writes a private configuration with a random guest password to `/data/rble.ini` on volume `state`. SQLite data lives in `/data/rble.sqlite`. Protect the whole volume and its backups.

在私密终端查看访客密码。Use a private terminal to read the guest password.

```sh
docker compose exec -T server sed -n 's/^serverpassword=//p' /data/rble.ini
```

## 管理员 · SuperUser

首次启动禁用管理员密码登录。停服后使用标准输入设置。SuperUser password login starts disabled. Stop the server before writing to the same database. The following command uses systemd's hidden prompt.

```sh
docker compose stop server
systemd-ask-password 'Rble SuperUser' | docker compose run --rm -T --no-deps server -readsupw
docker compose up -d --wait
```

## 配置 · Configure

保留容器内端口和 `allowping=true` 以便健康检查。对外提供服务前请配置可信证书、限制防火墙来源并检查访客密码。在 `.env` 中用 `RBLE_BIND_IP` 指定宿主机实际地址，用 `RBLE_PORT` 指定宿主机端口，再执行 `docker compose up -d --wait`。

Keep the internal port and `allowping=true` for the health check. Before publishing, install a trusted certificate, restrict network access and verify the guest password. Set `RBLE_BIND_IP` to the intended host IPv4 address and `RBLE_PORT` to the external port in `.env`, then run `docker compose up -d --wait`.

```sh
umask 077
docker compose exec -T server cat /data/rble.ini > rble.ini
# Edit rble.ini privately. 在本机编辑 rble.ini。
docker compose exec -T server sh -ec 'umask 077; cat > /data/rble.ini.new; test -s /data/rble.ini.new; mv /data/rble.ini.new /data/rble.ini' < rble.ini
docker compose kill -s HUP server
docker compose logs --tail 10 server
```

`SIGHUP` 热更新非空的 `registerName`、`welcometext`、`serverpassword`、`timeout` 和 `textmessagelength`。看到 `Rble live settings applied` 表示校验通过。出错时修正磁盘文件再重试。其他设置需要重启，更新已配置的外部证书文件可用 `SIGUSR1`。

SIGHUP reloads non-empty values for the five settings above. Confirm `Rble live settings applied` in the log. If validation fails, fix the file and try again. See [limits and behavior](https://github.com/isTrih/rble#热更新--live-reload). Use SIGUSR1 to refresh existing external certificate files. Restart for other changes.

### 离线镜像 · Offline image

在 [Actions](https://github.com/isTrih/rble-docker/actions/workflows/container.yml) 的成功主分支运行中下载 `rble-docker-linux-amd64`，解压并在目标主机执行下列命令。归档包含运行镜像，不含任何服务器凭据或运行数据。

Download and unzip the artifact from a successful main branch run. Verify it before loading on the destination Linux amd64 host. The image contains no site configuration or persistent data.

```sh
sha256sum -c SHA256SUMS
docker load -i rble-linux-amd64.tar.gz
docker image inspect "$(cat image.txt)" --format '{{.Id}}'
```

## 备份 · Backup

```sh
bash scripts/backup.sh
```

脚本会短暂停服。备份含密码和证书，请离线加密保存。不要对正在使用的项目执行 `docker compose down -v`，它会删除持久卷。

The script briefly stops a running server and restarts it on exit. Encrypt the archive at rest. Avoid `docker compose down -v` on a live project because it removes the state volume.

## 来源 · Attribution

Independent adaptation of [mumble-voip/mumble-docker](https://github.com/mumble-voip/mumble-docker/tree/bdde685b4b6aff730e01014915e248f7efc9c8cb). See [LICENSE](LICENSE) and the [server license](https://github.com/isTrih/rble/blob/main/LICENSE).
