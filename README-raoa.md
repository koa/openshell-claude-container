# raoa-Sandbox

Sandbox für das Foto-Archiv [koa/raoa2](https://github.com/koa/raoa2): Upgrade auf
Spring Boot 4 / Elasticsearch 9, danach schrittweise Migration nach Rust
(Frontend zuerst, Backend komponentenweise, optional Postgres als Index).

## Inhalt

| Datei | Zweck |
|---|---|
| `Dockerfile.raoa` | Image `claude-code-raoa` auf Basis `claude-code-port`: dcraw, ffmpeg, ImageMagick, exiftool, PostgreSQL, Elasticsearch 9 |
| `raoa/es-dev` | Lokales Elasticsearch starten/stoppen (127.0.0.1:9200, ohne Security, Heap 2g) |
| `raoa/pg-dev` | Lokales PostgreSQL starten/stoppen (127.0.0.1:5432, Benutzer `postgres`, trust) |
| `raoa/raoa-setup` | Einmalige Einrichtung in der Sandbox: `.profile`, git über gh, Klonen, wasm-bindgen passend zu `Cargo.lock` |
| `raoa-policy.yaml` | Basis-Policy + Maven, nodejs.org, npm für Maven-Node, Google-JWKs |
| `build.sh` | Neue Stufe `raoa` (bauen, testen, pushen) |

## 1. Image bauen

**`versions.env`** ergänzen (Version von
https://www.elastic.co/downloads/past-releases?product=elasticsearch, 9.x):

```
# --- raoa-Schicht -------------------------------------------------------
# https://www.elastic.co/downloads/past-releases  (9.x.y, ohne "v")
ES_VERSION=9.x.y
```

**Workflow** (`.github/workflows/<deine-datei>.yml`): unter `paths:` ergänzen

```yaml
      - Dockerfile.raoa
      - raoa/**
```

Lokal: `./build.sh all && ./build.sh test`. Der Smoke-Test startet
Elasticsearch und PostgreSQL einmal im Container.

## 2. GitHub vorbereiten

1. **Ruleset** auf `master` von koa/raoa2: Pull Request erforderlich,
   Force-Push und Löschen blockiert, **Bypass-Liste leer**. Jeder Push auf
   `master` löst `mvn deploy` aus (Images, Helm-Chart, Nexus).
2. **Fine-grained Token** (am besten vom Maschinen-Benutzer):
   nur Repo `raoa2`; Contents RW, Pull requests RW, Metadata R;
   **kein** Workflows-Recht.
3. Provider anlegen:

   ```bash
   export GITHUB_TOKEN=<token>
   openshell provider create --name github-raoa --type github --from-existing
   ```

## 3. Sandbox erstellen

```bash
openshell sandbox create --name raoa \
  --from ghcr.io/koa/claude-code-raoa:<tag> \
  --policy raoa-policy.yaml \
  --provider my-claude --provider github-raoa
```

Danach in der Sandbox (neue Shell, damit `.profile` greift):

```bash
raoa-setup
. ~/.profile
cd /sandbox/raoa2 && mvn -q -DskipTests install
```

Der erste Maven-Build lädt viel herunter und kompiliert trunk (`cargo install
trunk` im Rust-Modul); er dauert entsprechend.

Speicherplatz: Maven-Repo, `target/` (Java und Rust), `node_modules`,
Elasticsearch-Daten und Beispielfotos. Mit 50 Gi wird es knapp, 100 Gi sind
für dieses Projekt angemessener.

## 4. Dienste

```bash
es-dev start      # Elasticsearch 9 auf 127.0.0.1:9200
pg-dev start      # PostgreSQL auf 127.0.0.1:5432
es-dev reset      # Index-Daten löschen (für einen Neuaufbau)
```

Daten liegen unter `/sandbox/.local/share/{es-dev,pg-dev}` und überleben
Neustarts. Nach `openshell sandbox stop/start` die Dienste neu starten.

## 5. Testdaten

Claude braucht eine kleine, aber vielfältige Auswahl an Alben (Git-Repos):
verschiedene Kameras, RAW-Dateien, HEIC, Videos, Fotos ohne EXIF, sehr alte
Aufnahmen. Hochladen z. B. als Bundle:

```bash
git -C <album> bundle create /tmp/album.bundle --all
openshell sandbox upload raoa /tmp/album.bundle /sandbox/photos-src/
# in der Sandbox:
git clone /sandbox/photos-src/album.bundle /sandbox/photos/<album>
```

Der echte Neuaufbau mit 1,5 Mio. Fotos läuft im Cluster, nicht in der Sandbox.

## 6. Abschnitt für `CLAUDE.md` im Repo

Ersetzt den bisherigen Abschnitt „Environment“ (Podman):

```markdown
## Environment

- Claude runs in an OpenShell sandbox. `/sandbox` is a persistent volume
  (HOME, repository in `/sandbox/raoa2`); `/usr`, `/opt` are read-only.
- No Docker/Podman and no Testcontainers. Tests use the local services:
  - Elasticsearch: `es-dev start` → `http://127.0.0.1:9200`, no security.
  - PostgreSQL: `pg-dev start` → `postgres://postgres@127.0.0.1:5432/postgres`.
- External tools of the media-processor are installed: `dcraw`, `ffmpeg`,
  `convert`; `exiftool` is available as a reference for metadata.
- Outgoing network is limited to Maven repositories, crates.io, npm, GitHub
  and Google JWKs. Missing access: tell the user host, port and program;
  do not work around it.
- Sample albums (git repos) live in `/sandbox/photos`. The production
  archive has ~1.5M photos; a full reindex takes ~4 days, so changes to
  indexing must be verified on the samples first.
- Elasticsearch is a derived index only: albums, users and groups live in
  git (JSON in the meta directory). Only temporary passwords, access
  requests and running jobs are lost on a rebuild.
```

## Hinweise

- `raoa-policy.yaml` basiert auf `sandbox-policy-base.yaml` **ohne** `/` unter
  `read_only` (das war nur für RustRover nötig). Willst du deine aktuelle
  Basis verwenden, kopiere stattdessen den Abschnitt „raoa“ ans Ende deiner
  Basis-Policy.
- Elasticsearch nutzt sein eigenes JDK und bekommt keine Netzwerk-Freigabe;
  der GeoIP-Download und Machine Learning sind in `es-dev` abgeschaltet.
- VS Code: Wrapper `/sandbox/bin/claude-wrapper` und die Remote-Einstellung
  `claudeCode.claudeProcessWrapper` wie bei den anderen Sandboxes einrichten.
