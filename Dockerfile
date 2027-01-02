# 改编自 OpenWrt 官方 openwrt/buildbot 仓库 docker/buildworker/Dockerfile（debian:13 版本，buildbot 3.11.8）
# 去掉了 buildbot worker 相关部分（/opt/venv、buildbot-worker 及 pip 包、entry.sh/start.sh、gosu、rclone、pwgen、
# python3-venv/pip/pyelftools/cryptography、BUILDWORKER_* 环境变量），保留 OpenWrt 编译依赖，
# 并加入 sshd + PUID/PGID 入口，做成可通过 SSH 登录的编译环境。
FROM debian:13

LABEL description="OpenWrt builder image derived from openwrt/buildbot buildworker Dockerfile, with sshd"

ARG DEBIAN_FRONTEND=noninteractive

USER root

# OpenWrt 编译依赖：取自官方 buildworker Dockerfile
RUN apt-get update && apt-get install -y --no-install-recommends \
        build-essential \
        ccache \
        curl \
        file \
        gawk \
        g++-multilib \
        gcc-multilib \
        genisoimage \
        git-core \
        gnupg \
        libdw-dev \
        libelf-dev \
        libncurses-dev \
        locales \
        pv \
        python3 \
        qemu-utils \
        rsync \
        signify-openbsd \
        subversion \
        swig \
        unzip \
        wget \
        zstd \
        openssh-server \
        sudo \
        tmux \
        ca-certificates \
        tzdata \
        libssl-dev \
        nano \
    && apt-get clean \
    && rm -rf /var/lib/apt/lists/* \
    && localedef -i en_US -c -f UTF-8 -A /usr/share/locale/locale.alias en_US.UTF-8

ENV LANG=en_US.utf8

# 编译用户（运行时由 entrypoint 按 PUID/PGID 重映射）
RUN groupadd buildbot \
 && useradd --create-home --home-dir /builder --comment "OpenWrt builder" --gid buildbot --shell /bin/bash buildbot \
 && chown buildbot:buildbot /builder

COPY entrypoint.sh /usr/local/bin/entrypoint.sh
RUN chmod 755 /usr/local/bin/entrypoint.sh

EXPOSE 22
VOLUME ["/builder"]
ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
