# Umgebung: OpenShell-Sandbox

Du arbeitest in einer NVIDIA-OpenShell-Sandbox auf Kubernetes. Diese Regeln gelten
für jedes Projekt hier.

## Dateisystem
- Arbeitsverzeichnis und HOME ist `/sandbox` (persistentes Volume). Nur dort und in
  `/tmp`, `/var/tmp`, `/nix`, `/dev/shm` darf geschrieben werden. `/usr`, `/opt`,
  `/home/agent` sind nur lesbar.
- `CARGO_HOME=/sandbox/.cargo`, `XDG_CACHE_HOME=/sandbox/.cache`,
  `XDG_STATE_HOME=/sandbox/.local/state` (aus `/sandbox/.profile`).
- Die Warnung von Nix „$HOME ('/sandbox') is not owned by you“ ist harmlos.

## Netzwerk
- Alles Ausgehende läuft über einen Proxy mit Freigaben pro **Ziel und Programm**.
  Blockierte Verbindungen enden mit „Permission denied“ oder `policy_denied`.
- Freigaben gelten nur für **unveränderliche Programme aus dem Image** (git, ssh,
  curl, gh, node, cargo, nix …). Selbst kompilierte Programme (alles unter `target/`)
  bekommen nie eine dauerhafte Freigabe: Ihr Hash ändert sich bei jedem Build.
  → Downloads in Build-Skripten oder Tests über `curl` vorab in einen Cache legen.
- Ziele brauchen einen **DNS-Namen**; reine IP-Adressen gehen nicht. Private
  Adressen nur mit `allowed_ips`, und dann müssen **alle** A/AAAA-Adressen des
  Namens darin stehen.
- **Kein ICMP, kein UDP** nach aussen. `ping` funktioniert nicht.
- Verbindungen über `127.0.0.1` innerhalb der Sandbox brauchen keine Freigabe.
- Fehlt eine Freigabe: nicht umgehen, sondern dem Benutzer Host, Port und Programm
  nennen. Er pflegt die Policy.

## Browser / Playwright
- Chromium ohne eigene Sandbox starten (User Namespaces sind gesperrt):
  `chromiumSandbox: process.env.CHROMIUM_SANDBOX !== '0'`, hier `CHROMIUM_SANDBOX=0`.
- Browser liegen unter `/ms-playwright` (passend zur Playwright-Version im Image);
  nicht `npx playwright install` ausführen.
- Screenshots als PNG speichern und mit dem Read-Tool ansehen.

## Git / GitHub
- Push nur auf Feature-Branches; `main` ist geschützt. PRs mit `gh pr create`.
- Einmal pro Sandbox: `gh auth setup-git`.
- Der Token in `GITHUB_TOKEN` ist ein Platzhalter; der Proxy setzt den echten ein.
  Nie einen anderen Token verwenden.

## Ressourcen
- Kein CPU-Limit; Speicher ist begrenzt durch den Node. Für grosse Builds
  `CARGO_TARGET_DIR` nach `/tmp` legen, wenn das Volume knapp wird.
- QEMU läuft ohne KVM (reine Emulation) – CHR-Tests sind langsam, Timeouts grosszügig.