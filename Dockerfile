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

# GitHub CLI (für Pull Requests), Version aus versions.env, mit Checksummen-Prüfung
ARG GH_VERSION
RUN : "${GH_VERSION:?Build-Arg GH_VERSION fehlt}" \
 && base="https://github.com/cli/cli/releases/download/v${GH_VERSION}" \
 && curl -fsSL -o /tmp/gh.tar.gz "${base}/gh_${GH_VERSION}_linux_amd64.tar.gz" \
 && curl -fsSL -o /tmp/gh_checksums.txt "${base}/gh_${GH_VERSION}_checksums.txt" \
 && sum="$(grep " gh_${GH_VERSION}_linux_amd64.tar.gz\$" /tmp/gh_checksums.txt | cut -d' ' -f1)" \
 && test -n "$sum" \
 && echo "${sum}  /tmp/gh.tar.gz" | sha256sum -c - \
 && tar -xzf /tmp/gh.tar.gz -C /tmp \
 && install -m 0755 "/tmp/gh_${GH_VERSION}_linux_amd64/bin/gh" /usr/local/bin/gh \
 && rm -rf /tmp/gh.tar.gz /tmp/gh_checksums.txt "/tmp/gh_${GH_VERSION}_linux_amd64"

# Non-root-User mit der UID, unter der OpenShell den Workload startet (10001).
# Home in /etc/passwd ist /sandbox (das persistente Volume in OpenShell), damit
# auch Programme, die nicht $HOME, sondern passwd lesen (Java user.home, ssh,
# Maven, JetBrains-Backend), dort schreiben. /home/agent bleibt für den
# Image-Build (Nix-Profil) und als HOME bei lokalen Tests ausserhalb von OpenShell.
RUN userdel -r ubuntu 2>/dev/null || true \
 && useradd -M -d /sandbox -u 10001 -s /bin/bash agent \
 && mkdir -p /home/agent \
 && chown 10001:10001 /home/agent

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