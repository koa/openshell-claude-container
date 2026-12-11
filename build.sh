#!/usr/bin/env bash
# Baut die Sandbox-Images lokal oder in CI – identisch.
#
#   ./build.sh                # alle drei bauen (base -> rust -> port)
#   ./build.sh base|rust|port|mikrotik|raoa # nur eine Stufe (setzt vorherige Stufe voraus)
#   ./build.sh test           # Smoke-Tests gegen die gebauten Images
#   ./build.sh push           # Images pushen (vorher podman login)
#   ./build.sh tags           # zeigt die Image-Referenzen
#
# Umgebungsvariablen (alle optional):
#   IMAGE_PREFIX  Registry/Namespace     Default: localhost
#   TAG           Tag für alle Images    Default: dev
#   PLATFORM      z.B. linux/amd64       Default: leer (= Host-Architektur)
#   ENGINE        podman oder docker     Default: podman
#   VERSIONS_FILE                        Default: versions.env

set -euo pipefail
cd "$(dirname "$0")"

IMAGE_PREFIX="${IMAGE_PREFIX:-localhost}"
TAG="${TAG:-dev}"
PLATFORM="${PLATFORM:-}"
ENGINE="${ENGINE:-podman}"
VERSIONS_FILE="${VERSIONS_FILE:-versions.env}"

BASE_IMG="${IMAGE_PREFIX}/claude-code"
RUST_IMG="${IMAGE_PREFIX}/claude-code-rust"
PORT_IMG="${IMAGE_PREFIX}/claude-code-port"
MIKROTIK_IMG="${IMAGE_PREFIX}/claude-code-mikrotik"
RAOA_IMG="${IMAGE_PREFIX}/claude-code-raoa"

die() { echo "Fehler: $*" >&2; exit 1; }

# --- versions.env einlesen ------------------------------------------------
[[ -f "$VERSIONS_FILE" ]] || die "$VERSIONS_FILE fehlt"
if grep -nE '^[A-Z0-9_]+=.*[<>]' "$VERSIONS_FILE"; then
  die "$VERSIONS_FILE enthält noch Platzhalter <...>"
fi

BUILD_ARGS=()
CLAUDE_VERSION=""
while IFS= read -r line || [[ -n "$line" ]]; do
  line="${line%%#*}"                       # Kommentare entfernen
  line="${line//[[:space:]]/}"             # Leerzeichen entfernen
  [[ -z "$line" ]] && continue
  [[ "$line" == *=* ]] || die "Ungültige Zeile in $VERSIONS_FILE: $line"
  BUILD_ARGS+=(--build-arg "$line")
  [[ "$line" == CLAUDE_VERSION=* ]] && CLAUDE_VERSION="${line#CLAUDE_VERSION=}"
done < "$VERSIONS_FILE"
[[ -n "$CLAUDE_VERSION" ]] || die "CLAUDE_VERSION fehlt in $VERSIONS_FILE"

COMMON=()
[[ -n "$PLATFORM" ]] && COMMON+=(--platform "$PLATFORM")
if [[ -n "${GITHUB_SHA:-}" ]]; then
  COMMON+=(--label "org.opencontainers.image.revision=${GITHUB_SHA}")
  COMMON+=(--label "org.opencontainers.image.source=${GITHUB_SERVER_URL}/${GITHUB_REPOSITORY}")
fi

build() { # $1=Dockerfile $2=Image $3=BASE_IMAGE (optional)
  local args=() declared i name
  # Nur die Build-Args übergeben, die das Dockerfile auch deklariert
  # (vermeidet die Warnung "build args were not consumed").
  declared=" $(sed -nE 's/^[[:space:]]*ARG[[:space:]]+([A-Za-z0-9_]+).*/\1/p' "$1" | tr '\n' ' ') "
  for ((i = 1; i < ${#BUILD_ARGS[@]}; i += 2)); do
    name="${BUILD_ARGS[i]%%=*}"
    [[ "$declared" == *" $name "* ]] && args+=(--build-arg "${BUILD_ARGS[i]}")
  done
  [[ -n "${3:-}" ]] && args+=(--build-arg "BASE_IMAGE=$3")
  echo "==> Baue $2:$TAG aus $1"
  "$ENGINE" build "${COMMON[@]}" "${args[@]}" \
    -f "$1" -t "$2:$TAG" .
}

build_base() {
  build Dockerfile "$BASE_IMG"
  "$ENGINE" tag "$BASE_IMG:$TAG" "$BASE_IMG:$CLAUDE_VERSION"
}
build_rust() { build Dockerfile.rust "$RUST_IMG" "$BASE_IMG:$TAG"; }
build_port() { build Dockerfile.port "$PORT_IMG" "$RUST_IMG:$TAG"; }
build_mikrotik() { build Dockerfile.mikrotik "$MIKROTIK_IMG" "$RUST_IMG:$TAG"; }
build_raoa() { build Dockerfile.raoa "$RAOA_IMG" "$PORT_IMG:$TAG"; }

run_in() { "$ENGINE" run --rm --entrypoint bash "$1" -lc "$2"; }

smoke_test() {
  echo "==> Test base"
  run_in "$BASE_IMG:$TAG" "set -e
    claude --version | grep -q '$CLAUDE_VERSION'
    nix --version
    nix eval --expr '1 + 1' | grep -qx 2
    test \"\$(getent passwd agent | cut -d: -f6)\" = /sandbox
    gh --version | head -n1
    test \"\$(id -u)\" = 10001"

  echo "==> Test rust"
  run_in "$RUST_IMG:$TAG" 'set -e
    claude --version; rustc --version; cargo --version
    rustup target list --installed | grep -qx wasm32-unknown-unknown
    trunk --version; wasm-bindgen --version; wasm-opt --version
    sass --version; python3 --version; command -v ping
    pkg-config --modversion libpq
    node --version; npm --version
    chromium --headless=new --no-sandbox --disable-gpu --dump-dom about:blank >/dev/null
    test "$(id -u)" = 10001'

  echo "==> Test port"
  run_in "$PORT_IMG:$TAG" 'set -e
    claude --version; rustc --version; node --version
    java -version; mvn -version
    test "$(id -u)" = 10001'

  echo "==> Test mikrotik"
  run_in "$MIKROTIK_IMG:$TAG" 'set -e
    claude --version; rustc --version
    qemu-system-x86_64 --version; qemu-img --version
    nix --version
    test "$(id -u)" = 10001'

  echo "==> Test raoa"
  run_in "$RAOA_IMG:$TAG" 'set -e
    claude --version; java -version; mvn -version; trunk --version
    command -v dcraw; ffmpeg -version | head -n1; convert -version | head -n1
    exiftool -ver
    /opt/elasticsearch/bin/elasticsearch --version
    ES_DEV_DIR=/tmp/es-test ES_HEAP=512m es-dev start
    curl -fsS http://127.0.0.1:9200/ | grep -q "\"number\""
    ES_DEV_DIR=/tmp/es-test es-dev stop
    PG_DEV_DIR=/tmp/pg-test pg-dev start
    psql -h 127.0.0.1 -U postgres -tAc "select 1" | grep -qx 1
    PG_DEV_DIR=/tmp/pg-test pg-dev stop
    test "$(id -u)" = 10001'

  echo "==> Alle Smoke-Tests bestanden"
}

push_all() {
  for ref in "$BASE_IMG:$CLAUDE_VERSION" "$BASE_IMG:$TAG" "$RUST_IMG:$TAG" "$PORT_IMG:$TAG" "$MIKROTIK_IMG:$TAG" "$RAOA_IMG:$TAG"; do
    echo "==> Push $ref"
    "$ENGINE" push "$ref"
  done
}

show_tags() {
  echo "base=$BASE_IMG:$TAG"
  echo "rust=$RUST_IMG:$TAG"
  echo "port=$PORT_IMG:$TAG"
  echo "mikrotik=$MIKROTIK_IMG:$TAG"
  echo "raoa=$RAOA_IMG:$TAG"
}

case "${1:-all}" in
  all)  build_base; build_rust; build_port; build_mikrotik; build_raoa ;;
  base) build_base ;;
  rust) build_rust ;;
  port) build_port ;;
  mikrotik) build_mikrotik ;;
  raoa) build_raoa ;;
  test) smoke_test ;;
  push) push_all ;;
  tags) show_tags ;;
  *)    die "Unbekanntes Ziel '$1' (all|base|rust|port|mikrotik|raoa|test|push|tags)" ;;
esac
