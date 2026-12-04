FROM nvcr.io/nvidia/base/ubuntu:24.04@sha256:494398fac1b07614c63ba179e3558d84a5a9ce19a6374560ceac04d822462e45

RUN apt-get update && apt-get install -y --no-install-recommends \
      bash ca-certificates curl git ripgrep \
    && rm -rf /var/lib/apt/lists/*

# Claude Code systemweit installieren (Native Installer, Version fixieren)
ARG CLAUDE_VERSION=2.1.336
RUN curl -fsSL https://claude.ai/install.sh | bash -s ${CLAUDE_VERSION} \
    && install -m 0755 "$(readlink -f /root/.local/bin/claude)" /usr/local/bin/claude

# Non-root-User mit numerischer UID
RUN userdel -r ubuntu 2>/dev/null || true \
 && useradd -m -u 1000 -s /bin/bash agent
USER 1000:1000
WORKDIR /home/agent
ENV DISABLE_AUTOUPDATER=1