# Basis: Ubuntu + Claude Code + Nix (Single-User)
# Digest ermitteln: skopeo inspect --raw docker://nvcr.io/nvidia/base/ubuntu:24.04 | sha256sum
FROM nvcr.io/nvidia/base/ubuntu:24.04@sha256:494398fac1b07614c63ba179e3558d84a5a9ce19a6374560ceac04d822462e45

RUN apt-get update && apt-get install -y --no-install-recommends \
      bash ca-certificates curl git ripgrep xz-utils \
    && rm -rf /var/lib/apt/lists/*

# Claude Code systemweit installieren (Native Installer, Version fixieren).
# Kein Default: die Version kommt aus versions.env (über build.sh).
ARG CLAUDE_VERSION
RUN : "${CLAUDE_VERSION:?Build-Arg CLAUDE_VERSION fehlt}" \
 && curl -fsSL -o /tmp/claude-install.sh https://claude.ai/install.sh \
 && bash /tmp/claude-install.sh "${CLAUDE_VERSION}" \
 && rm -f /tmp/claude-install.sh \
 && install -m 0755 "$(readlink -f /root/.local/bin/claude)" /usr/local/bin/claude \
 && /usr/local/bin/claude --version | grep -q "${CLAUDE_VERSION}"

# Non-root-User mit der UID, unter der OpenShell den Workload startet (10001)
RUN userdel -r ubuntu 2>/dev/null || true \
 && useradd -m -u 10001 -s /bin/bash agent

# --- Nix (Single-User) -------------------------------------------------------
# /nix gehört UID 10001. sandbox = false: Nix' eigene Build-Sandbox braucht
# User Namespaces, die in der OpenShell-Sandbox nicht verfügbar sind.
ARG NIX_VERSION
RUN : "${NIX_VERSION:?Build-Arg NIX_VERSION fehlt}" \
 && mkdir -m 0755 /nix /etc/nix \
 && chown 10001:10001 /nix \
 && printf '%s\n' \
      'experimental-features = nix-command flakes' \
      'sandbox = false' \
      'build-users-group =' \
    > /etc/nix/nix.conf

USER 10001:10001
ENV USER=agent \
    HOME=/home/agent \
    NIX_SSL_CERT_FILE=/etc/ssl/certs/ca-certificates.crt

RUN curl -fsSL -o /tmp/nix-install "https://releases.nixos.org/nix/nix-${NIX_VERSION}/install" \
 && sh /tmp/nix-install --no-daemon --no-channel-add --no-modify-profile \
 && rm -f /tmp/nix-install \
 && /home/agent/.nix-profile/bin/nix --version

ENV PATH=/home/agent/.nix-profile/bin:$PATH \
    DISABLE_AUTOUPDATER=1
WORKDIR /home/agent
