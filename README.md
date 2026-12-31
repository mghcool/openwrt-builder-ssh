# openwrt-builder-ssh

> 基于 OpenWrt 官方 buildbot worker Dockerfile 精简改编的 OpenWrt 编译镜像，支持用户名密码 SSH 登录。
> 非官方项目，与 OpenWrt 项目没有隶属关系。

## 简介

- 来源：OpenWrt 官方仓库 [openwrt/buildbot](https://github.com/openwrt/buildbot) 的 [`docker/buildworker/Dockerfile`](https://github.com/openwrt/buildbot/blob/main/docker/buildworker/Dockerfile)（Debian 13 / Buildbot 3.11.8 版本）。
- 做法：保留官方 worker 镜像里的 OpenWrt 编译依赖（Debian 13 基础系统），**去掉** buildbot-worker 运行时，加入 `openssh-server`、`sudo`、`tmux`、`nano`，以及 PUID/PGID 和密码/公钥初始化脚本。
- SSH 使用 Debian 安装包自带的**默认 `sshd_config`**（不覆盖、不额外提供配置文件）：支持用户名+密码登录，也支持公钥登录。
- 容器行为类似 linuxserver 的镜像：`PUID` / `PGID` 映射用户，`/builder` 卷持久化源码与产物。

## 特性

- Debian 13 + OpenWrt 编译 host 依赖（`build-essential`、`gcc-multilib`/`g++-multilib`、`libncurses-dev`、`ccache`、`python3`、`qemu-utils`、`zstd` 等，取自官方 worker Dockerfile）。
- 用户名 + 密码登录：用户名固定 `buildbot`，密码通过 `USER_PASSWORD` 或 `USER_PASSWORD_FILE` 提供（容器启动时用 `chpasswd` 写入）。
- 可选公钥登录：`PUBLIC_KEY` / `PUBLIC_KEY_FILE` / `PUBLIC_KEY_URL`。
- `PUID` / `PGID`（默认 1000:1000）映射登录用户的 UID/GID。
- `SUDO_ACCESS`（默认开启）给 `buildbot` 配置免密 sudo；可关闭。
- `/builder` 卷保存 OpenWrt 源码、feeds、ccache、编译产物。

## 与官方 buildworker Dockerfile 的差异

**保留（OpenWrt 编译依赖，逐项取自官方 Dockerfile）**

`build-essential ccache curl file gawk g++-multilib gcc-multilib genisoimage git-core gnupg libdw-dev libelf-dev libncurses-dev locales pv python3 qemu-utils rsync signify-openbsd subversion swig unzip wget zstd`

**去掉（buildbot worker 专用）**

- `/opt/venv`、`buildbot-worker`、`legacy-cgi`、`pyOpenSSL`、`service_identity` 等 pip 包；`python3-venv`、`python3-pip`、`python3-pyelftools`、`python3-cryptography`
- `gosu`、`rclone`、`pwgen`；`/entry.sh`、`/start.sh`；`BUILDWORKER_*` 环境变量与构建参数

**新增**

- apt：`openssh-server`、`sudo`、`tmux`、`ca-certificates`、`tzdata`、`nano`
- `entrypoint.sh`：PUID/PGID 重映射、密码设置、公钥注入、sudo、启动 sshd
- 不提供自定义 `sshd_config`：直接使用 Debian 默认配置

> 如果某个 OpenWrt 目标/软件包编译时提示缺少 host 工具（例如 `python3-pyelftools`），在 Dockerfile 的 apt 列表里加回对应包并重新构建即可。

## 目录结构

```
.
├── Dockerfile           # 镜像定义（debian:13 + 编译依赖 + sshd）
├── docker-compose.yml   # 直接可用的 compose 文件
├── entrypoint.sh        # 容器入口：PUID/PGID、密码、公钥、sshd
├── .gitignore
└── README.md
```

## 环境要求

- Docker 与 Docker Compose（Docker Engine 24+；群晖 Container Manager / Docker Desktop 均可）
- amd64 或 arm64 架构主机（Dockerfile 基于多架构的 `debian:13`，compose 未指定 `platform`；OpenWrt 编译最常在 x86_64 上使用）
- 构建镜像时能访问 Docker Hub（`debian:13`）和 Debian 包源

## 快速开始

### 1. 设置 buildbot 的登录密码

仓库里的 `docker-compose.yml` 默认用一个环境变量设了示例密码：

```yaml
      - USER_PASSWORD=123456
```

这个示例密码只用于快速验证，正式使用前请改掉，或者改用密码文件（推荐，密码不会出现在 `docker inspect` 里）：

```bash
printf '%s\n' '把这里改成你的强密码' > user_password
chmod 600 user_password
```

然后编辑 `docker-compose.yml`：注释或删掉 `- USER_PASSWORD=123456`，取消注释下面两行（设置 `USER_PASSWORD_FILE` 并挂载 `user_password`）：

```yaml
      - USER_PASSWORD_FILE=/run/secrets/user_password
    volumes:
      - openwrt-home:/builder
      - ./user_password:/run/secrets/user_password:ro
```

不想用文件也可以直接改 `USER_PASSWORD` 的值（会出现在 `docker inspect` 的输出里，不推荐）。

### 2. 按需修改 docker-compose.yml 的其他项

当前 compose 默认配置（节选）：

```yaml
services:
  openwrt-build:
    image: ghcr.io/mghcool/openwrt-builder-ssh:latest
    container_name: openwrt-build
    restart: unless-stopped
    ports:
      - "2222:22"
    environment:
      - PUID=1000
      - PGID=1000
      - TZ=Asia/Shanghai
      - USER_PASSWORD=123456
      # - USER_PASSWORD_FILE=/run/secrets/user_password
      - SUDO_ACCESS=true
    volumes:
      - openwrt-home:/builder
```

按需调整 `PUID`/`PGID`/`TZ`。

### 3. 构建并启动

```bash
docker compose up -d --build
docker compose ps
docker logs --tail 20 openwrt-build
```

### 4. 连接（用户名 buildbot + 密码）

```bash
ssh -p 2222 buildbot@<HOST>
# 首次连接确认 host key，然后输入你在 compose 里设置的密码（默认示例为 123456）
```

登录后检查：

```bash
id
sudo -n true && echo sudo-ok
ls -la /builder
gcc --version | head -1; make --version | head -1; python3 --version; qemu-img --version
```

## 环境变量

| 变量 | 默认 | 说明 |
|---|---|---|
| `PUID` | `1000` | 登录用户 `buildbot` 的 UID（正整数，禁止 0） |
| `PGID` | `1000` | 登录用户 `buildbot` 的 GID（正整数，禁止 0） |
| `TZ` | 不设 | 时区，如 `Asia/Shanghai` |
| `USER_PASSWORD` | 空 | 直接设置 login 密码（明文，`docker inspect` 可见，不推荐） |
| `USER_PASSWORD_FILE` | 空 | 密码文件路径（容器内，单行密码）；优先于 `USER_PASSWORD` |
| `PUBLIC_KEY` | 空 | 直接给公钥行 |
| `PUBLIC_KEY_FILE` | 空 | 容器内公钥文件路径 |
| `PUBLIC_KEY_URL` | 空 | 公钥下载 URL |
| `SUDO_ACCESS` | `true` | 是否给 `buildbot` 免密 sudo；`false` 关闭 |

说明：
- `USER_PASSWORD_FILE` / `USER_PASSWORD` 都没给时，不设置密码（账户为无效哈希），此时只能用公钥登录；公钥也没配则无法登录。
- 公钥按 `PUBLIC_KEY_FILE` > `PUBLIC_KEY` > `PUBLIC_KEY_URL` 取一个来源，合并进 `/builder/.ssh/authorized_keys` 并去重。
- 密码每次容器启动时都会用 `chpasswd` 重新写入：改完 compose 里的 `USER_PASSWORD` 或 `user_password` 文件后执行 `docker compose up -d` 重建容器即可生效。

## SSH 配置说明（Debian 默认）

镜像不提供自定义 `sshd_config`，直接使用 `openssh-server` 安装包自带的 `/etc/ssh/sshd_config`。与登录相关的默认行为：

- `PasswordAuthentication`：默认 **yes**（支持用户名密码登录）
- `UsePAM yes`：密码通过 PAM 校验
- `PermitRootLogin prohibit-password`：root 不能用密码登录
- `PubkeyAuthentication yes`：公钥登录也可用
- `Subsystem sftp /usr/lib/openssh/sftp-server`：自带，`scp`/`sftp` 正常
- 未限制 `AllowUsers`：任何系统账户都可尝试登录，但只有 `buildbot` 设置了密码/公钥，其余系统账户处于无密码状态

host key（`/etc/ssh/ssh_host_*`）是构建镜像时由 `openssh-server` postinst 生成的：同一镜像重建容器时不变，**重新构建镜像后会变化**（客户端会提示 host key changed，`ssh-keygen -R "[<HOST>]:2222"` 清掉旧记录即可）。

如需收紧（例如只允许 buildbot），可以不动默认配置，改用 drop-in：容器里 `/etc/ssh/sshd_config` 顶部有 `Include /etc/ssh/sshd_config.d/*.conf`（Debian 13 默认配置自带），把类似下面的内容放到 `/etc/ssh/sshd_config.d/10-local.conf` 并挂载进容器即可：

```
AllowUsers buildbot
PermitRootLogin no
KbdInteractiveAuthentication no
```

## 卷与端口

| 挂载 | 用途 |
|---|---|
| `/builder` | `buildbot` 的 home：OpenWrt 源码、`dl/`、`build_dir/`、ccache、`bin/` 产物、`.ssh/authorized_keys` |
| `2222:22` | 宿主机 2222 → 容器 sshd 22 |

`/builder` 是命名卷：`docker compose down`（不加 `-v`）只删除容器，卷里的源码和产物都保留；`down -v` 会连卷一起删除。

## PUID / PGID 说明

- 入口脚本每次启动时检查 `buildbot` 当前 UID/GID 与 `PUID`/`PGID` 是否一致，不一致时执行 `groupmod -o -g` / `usermod -o -u`，并在变化时对 `/builder` 做一次递归 `chown`（目录很大时首次会慢，之后启动跳过）。
- 默认 1000:1000 与镜像内 `buildbot` 一致，不会触发 chown。
- `PUID=0` 或 `PGID=0` 会被拒绝。
- 群晖上可以用 `id <用户名>` 查到某个用户的 UID/GID 填入。

## 在容器里编译 OpenWrt

```bash
ssh -p 2222 buildbot@<HOST>
cd /builder
git clone --depth 1 -b openwrt-24.10 https://github.com/openwrt/openwrt.git openwrt
cd openwrt
./scripts/feeds update -a
./scripts/feeds install -a
make menuconfig                 # Target/Subtarget/Profile，按需选包
make download -j$(nproc)
make -j4 V=s                    # 建议放进 tmux：tmux new -s build
```

产物在 `bin/targets/<target>/<subtarget>/`。

建议：
- 长命令放进 tmux，SSH 断开不中断：`tmux new -s build`，脱离 `Ctrl-b` 然后 `d`，回来 `tmux attach -t build`。
- 并发先用 `-j4`；内存不足出现 `Killed (program cc1plus)` 改 `-j2` 或 `-j1`。
- 要启用 ccache，在 `menuconfig` → Advanced configuration 打开 Use ccache（缓存目录默认 `/builder/.ccache`）。

### 已验证实例：fanchmwrt x86_64

该镜像依赖列表与官方 worker 一致，之前已用它成功编出 fanchmwrt（分支 `fanchmwrt-25.12.7`）x86_64 固件与 VMDK/VDI/VHDX 虚拟机镜像。要点：

- 目标：`CONFIG_TARGET_x86=y`、`CONFIG_TARGET_x86_64=y`、`CONFIG_TARGET_x86_64_DEVICE_generic=y`。
- 开启虚拟机镜像：在 `.config` 里把 `CONFIG_VDI_IMAGES`、`CONFIG_VMDK_IMAGES`、`CONFIG_VHDX_IMAGES` 设为 `y`，`make defconfig` 后再 `make -j4 V=s`。
- `package/fcm/fullconenat-nft/Makefile` 的 `PKG_MIRROR_HASH` 与构建主机工具（git/tar/zstd）版本有关：同一个 commit `07d93b62`，旧 Debian 11 环境生成 `02b2eba44af51620b782e6e3f0115cd1d1361e139212971409509a056f7132e3`，本镜像的 Debian 13 环境生成 `84d54b5e6091148c31d4eddff2f8ead763c9ef318fdf35098a6f9cea9a29b7c8`（即 fork Makefile 原值，可直接通过）。若报 `Hash mismatch`，按日志里的 `got` 值改 Makefile，或设 `PKG_MIRROR_HASH:=skip`。
- `openssl-3.5.10.tar.gz` 从 openssl.org 下载很慢时，可改为从 GitHub 下载：`curl -fL -o dl/openssl-3.5.10.tar.gz https://github.com/openssl/openssl/releases/download/openssl-3.5.10/openssl-3.5.10.tar.gz`（sha256 `809c73022dfbda5dc7c6c6908cb838d59cbbace61c02f4e6b5cbf0b3c456ca03`）。
- 要加 OpenClash：`feeds.conf` 加 `src-git openclash https://github.com/vernesong/OpenClash.git`（建议锁 commit），`feeds update/install` 后 `.config` 设 `CONFIG_PACKAGE_luci-app-openclash=y`，`make defconfig` 再增量 `make`；内核需首次在 LuCI 里更新或手动放到 `/etc/openclash/core/`。

## 更新镜像 / 重建

- 改了 Dockerfile/entrypoint.sh 后：`docker compose up -d --build --force-recreate`。
- 只改 compose 环境变量或密码文件：`docker compose up -d` 即可（环境变量变更会重建容器），`/builder` 卷不变。
- 清空编译环境重来：`docker compose down -v && docker compose up -d --build`（`-v` 会删掉源码和产物，谨慎）。

## 常见问题（FAQ）

**Q：密码登录失败 / `Permission denied (password,publickey,keyboard-interactive)`**

```bash
docker logs --tail 30 openwrt-build
docker exec openwrt-build passwd -S buildbot     # 看账户是否设置了密码
```

- 确认 `./user_password` 文件存在且非空、没有多余空行/冒号；
- 确认 compose 里 `USER_PASSWORD_FILE` 的路径与挂载目标一致；
- 改完密码文件后要 `docker compose up -d` 重建容器让 entrypoint 重新 `chpasswd`；
- 若日志出现 `account is locked`，说明容器用的还是旧版本的 entrypoint（旧版无条件 `usermod -p '*'` 或没设密码），用最新镜像重建即可。

**Q：没配密码可以直接用公钥登录吗？**

可以。不设 `USER_PASSWORD*` 时账户为无效密码哈希（脚本设成 `*`），仅公钥可用；`PUBLIC_KEY_FILE` 等方式配好公钥即可登录。

**Q：主机指纹变了 / `REMOTE HOST IDENTIFICATION HAS CHANGED`**

host key 在镜像构建时生成，重新 build 镜像后会变。`ssh-keygen -R "[<HOST>]:2222"` 后重连并核对新指纹即可。若希望重建镜像后指纹也不变，可自行把 host key 持久化到卷里并用 drop-in `HostKey` 指向它（本仓库目前已按你要求精简为默认配置，不再做这件事）。

**Q：`docker compose build` 失败**

多为网络问题（Docker Hub / Debian 源），重试；若 Debian 源长期不可达，可在 Dockerfile 里换 Debian 源。

**Q：群晖是 ARM 机型**

Dockerfile 基于多架构的 `debian:13`，compose 没有固定 `platform`，ARM 主机可直接构建对应架构镜像；只是 OpenWrt 交叉编译消耗 CPU/内存较大，速度取决于 ARM 主机性能。

**Q：第一次启动很慢**

只有改了 PUID/PGID 时才会递归 `chown /builder`，目录越大越慢；固定 PUID/PGID 后后续启动很快。

**Q：怎么备份源码和产物**

```bash
docker run --rm -v openwrt-home:/data -v "$(pwd)":/backup alpine tar czf /backup/builder-home.tar.gz -C /data .
```

（卷名以 `docker volume ls` 实际为准，通常是 `<compose项目名>_openwrt-home`）

## 安全说明

- 允许密码登录：请使用强密码，不要把 2222 暴露到公网，远程访问用 VPN / Tailscale。
- `USER_PASSWORD` 会出现在 `docker inspect` 中；优先使用 `USER_PASSWORD_FILE` 并把文件权限设为 600。
- `SUDO_ACCESS=true`（默认）时 `buildbot` 在容器内有免密 root 权限，不需要时设 `false`。
- 如需更严格的 SSH 限制，可使用上文提到的 `/etc/ssh/sshd_config.d/` drop-in（`AllowUsers buildbot`、`PermitRootLogin no` 等）。
- `.gitignore` 已忽略 `user_password`、`authorized_keys`、`.env`、`builder/`，不要把密码/私钥提交进仓库。

## 卸载

```bash
docker compose down          # 删除容器，保留卷
docker compose down -v       # 连同 /builder 卷一起删除（不可恢复）
docker rmi openwrt-builder-ssh:latest
```

## 致谢与来源

- Dockerfile 的编译依赖列表与结构改编自 OpenWrt 官方仓库 [openwrt/buildbot](https://github.com/openwrt/buildbot) 的 [docker/buildworker/Dockerfile](https://github.com/openwrt/buildbot/blob/main/docker/buildworker/Dockerfile)。
- OpenWrt 项目主页：https://openwrt.org/ ；官方编译文档：https://openwrt.org/docs/guide-developer/toolchain
- 本仓库为非官方改编镜像；上游 `openwrt/buildbot` 仓库未包含 LICENSE 文件，本仓库的许可证由仓库所有者自行补充。
