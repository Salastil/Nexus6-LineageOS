# Build environment for LineageOS on the Motorola Nexus 6 (shamu).
#
# Package list follows the LineageOS "Build for shamu" wiki page, plus the
# tools the factory-image blob extraction needs (simg2img, debugfs, unzip).
# Ubuntu 22.04 is used because it can still build lineage-18.1 (Android 11)
# as well as the newer branches.
FROM ubuntu:22.04

ARG DEBIAN_FRONTEND=noninteractive

RUN apt-get update && apt-get install -y --no-install-recommends \
        android-sdk-libsparse-utils \
        bc \
        bison \
        build-essential \
        ca-certificates \
        ccache \
        curl \
        e2fsprogs \
        flex \
        fontconfig \
        g++-multilib \
        gcc-multilib \
        git \
        git-lfs \
        gnupg \
        gperf \
        imagemagick \
        lib32ncurses5-dev \
        lib32readline-dev \
        lib32z1-dev \
        libelf-dev \
        liblz4-tool \
        libncurses5 \
        libncurses5-dev \
        libsdl1.2-dev \
        libssl-dev \
        libxml2 \
        libxml2-utils \
        locales \
        lzop \
        openssh-client \
        patchelf \
        pngcrush \
        python-is-python3 \
        python3 \
        rsync \
        schedtool \
        squashfs-tools \
        sudo \
        unzip \
        xsltproc \
        xz-utils \
        zip \
        zlib1g-dev \
    && rm -rf /var/lib/apt/lists/*

# Google's repo launcher. The launcher fetches the actual repo tool on
# first `repo init`.
ARG REPO_URL=https://storage.googleapis.com/git-repo-downloads/repo
RUN curl -fsSL "${REPO_URL}" -o /usr/local/bin/repo \
    && chmod 0755 /usr/local/bin/repo \
    && git lfs install --system

RUN locale-gen en_US.UTF-8
ENV LANG=en_US.UTF-8 \
    LC_ALL=en_US.UTF-8 \
    USE_CCACHE=1 \
    CCACHE_EXEC=/usr/bin/ccache \
    NEXUS6_WORKDIR=/work \
    NEXUS6_REPO=/opt/nexus6

# The entrypoint switches to a user matching the host's uid/gid (passed as
# NEXUS6_UID/NEXUS6_GID by ./nexus6). HOME is placed inside the work dir so
# git/repo config persists between runs.
ENV HOME=/work/home
COPY entrypoint.sh /usr/local/bin/nexus6-entrypoint
RUN chmod 0755 /usr/local/bin/nexus6-entrypoint

WORKDIR /work
ENTRYPOINT ["/usr/local/bin/nexus6-entrypoint"]
CMD ["/bin/bash"]
