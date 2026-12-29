# 📷 PiGallery2-Proxmox

**PiGallery2 – schlanke, ordnerbasierte Foto-Galerie als Proxmox-LXC per One-Liner.**
[PiGallery2](https://github.com/bpatrik/pigallery2) (MIT) zeigt deine Foto-Ordner so an, wie sie auf der Platte liegen – read-only, ohne Import, ohne Cloud, ausgelegt für schwache Hardware (Raspberry Pi). Dieser Installer bringt die App nativ (Node 26 LTS + offizielles Release-ZIP) in einen gehärteten, unprivilegierten Debian-13-Container.

![Vorschaubild der Web-UI von PiGallery2](docs/preview.png)

<details>
<summary>Mobile Ansicht (390×844)</summary>

![Mobile Ansicht von PiGallery2](docs/preview-mobile.png)

</details>

## Der Einzeiler

Auf dem **Proxmox-Host als root** ausführen (PVE 8/9, Internetzugang für Template/Pakete/Node/Release-ZIP):

```bash
bash -c "$(wget --no-cache --no-cookies -qLO - https://raw.githubusercontent.com/HatchetMan111/PiGallery2-Proxmox/main/install/pigallery2.sh)"
```

Der Installer fragt nach Container-ID, CPU, RAM, Disk, unprivileged, optional statischer IP/Gateway sowie optionalem Root- und Admin-Passwort (leer = sicher generiert). Am Ende stehen **URL, Admin-Benutzer/Passwort (einmalig), CT-ID, Update-/Status-/Entfernen-Befehle**.

**Nicht-interaktiv** (Defaults: 2 vCPU / 2048 MB RAM / 8 GB Disk / Port 8080 / DHCP):

```bash
bash -c "$(wget --no-cache --no-cookies -qLO - https://raw.githubusercontent.com/HatchetMan111/PiGallery2-Proxmox/main/install/pigallery2.sh)" -- --non-interactive
```

Eigene Werte (Beispiele):

```bash
bash -c "$(wget --no-cache --no-cookies -qLO - https://raw.githubusercontent.com/HatchetMan111/PiGallery2-Proxmox/main/install/pigallery2.sh)" \
  -- --non-interactive --id 130 --port 8080 --rootfs 8
```

## Was PiGallery2 kann

- **Ordner-first:** Deine Ordnerstruktur ist die Galerie; Unterordner werden als Alben angezeigt. Vorhandene Fotos werden **nie verändert** (read-only; Uploads sind optional und legen nur neue Dateien an).
- **Schnell & sparsam:** ausgelegt für Low-End-Hardware; SQLite dient nur als Cache (jederzeit löschbar/neu aufbaubar), die Fotos bleiben die Quelle der Wahrheit.
- **Funktionen:** Suche/Filter, Karte mit GPS-Fotos, Sharing-Links, logische Alben (gespeicherte Suchen), Gesichter, Diashow/Lightbox, PWA („Zum Startbildschirm hinzufügen“), Extensions, viele Sprachen (u. a. Deutsch).
- **Formate:** JPEG/PNG/WebP/GIF/SVG/AVIF/HEIC/TIFF/DNG/ARW/JPEG XL u. a. via `sharp` (libvips); Videos via `ffmpeg` (Thumbnails/Konvertierung).

## Was der Container bekommt

| Punkt | Wert |
| --- | --- |
| Typ | LXC, Debian 13, **unprivileged**, `nesting=1,keyctl=1` (keyctl braucht `systemd-journald` in Debian 13), `onboot=1` |
| Standardressourcen | 2 vCPU, 2048 MB RAM, 2048 MB Swap, 8 GB Disk (Storage automatisch nach freiem Platz) |
| Storage-Wahl | Thin-Pool nur wenn nach der Disk mind. 25 % (min. 5 GB) des Pools frei bleiben, sonst `dir`-Storage mit genug Platz; sonst klare Fehlermeldung **vor** dem Anlegen. `--storage NAME` erzwingt einen Storage. |
| Web-Port | `8080` (per `--port`, 1024–65535; Dienst läuft als non-root) |
| Laufzeit | Node **26 LTS** von nodejs.org (SHA256-geprüft, kein NodeSource-Repo), nach `/opt/node` |
| App | PiGallery2-Release-ZIP (neuestes GitHub-Release, Fallback `4.0.0`) nach `/opt/pigallery2`, `npm ci --omit=dev` |
| Daten | `/var/lib/pigallery2/{config,db,images,tmp,extensions}` im CT |
| Admin-Datei | `/root/pigallery2-admin-password.txt` (0600, `pct exec <CTID> -- cat …`) |
| Dienst | `pigallery2.service`, User `pigallery2`, gehärtete Unit (`ProtectSystem=strict`, `NoNewPrivileges`, `PrivateTmp`, `ReadWritePaths=/var/lib/pigallery2`), `Restart=always` |
| Healthcheck | `GET /heartbeat` (HTTP 200) |

## Optionen

Hinter das schließende Anführungszeichen hängen, z. B. `… " --id 130`:

```
--id ID              Container-ID (Default: nächste freie bzw. per Hostname finden)
--hostname NAME      Hostname des Containers (Default: pigallery2)
--port PORT          Web-Port (Default: 8080, 1024–65535)
--admin-password PW  Admin-Passwort für PiGallery2 (Default: generiert; min. 8 Zeichen, A-Za-z0-9._@-)
--version X.Y.Z      PiGallery2-Release-Tag (Default: neuestes GitHub-Release)
--storage NAME       Storage für rootfs (Default: automatisch, Thin-Pool bevorzugt)
--rootfs GB          Disk-Größe in GB (Default: 8)
--cores N            vCPUs (Default: 2)
--memory MB          RAM in MB (Default: 2048)
--swap MB            Swap in MB (Default: 2048)
--bridge BR          Bridge (Default: vmbr0)
--ip CIDR            Statische IP statt DHCP (+ --gateway)
--password PW        Root-Passwort im Container (Default: generiert)
--template-storage S Template-Storage (Default: local)
--update             Vorhandene Installation aktualisieren (config/db/images bleiben)
--status             Zustand der bestehenden Installation anzeigen
--uninstall          Container entfernen (mit --yes ohne Rückfrage)
--force              Bestehenden Container löschen und neu aufsetzen
--non-interactive    Keine Rückfragen, Defaults + Umgebungsvariablen
--yes, -y            Rückfragen automatisch mit ja beantworten
--debug              Bash-Trace (set -x)
```

Env-Alternativen: `CTID CT_NAME APP_PORT ADMIN_PASSWORD CPU RAM SWAP DISK UNPRIV BRIDGE STATIC_IP GATEWAY CT_PASSWORD STORAGE TEMPLATE_STORAGE VERSION`.

## Erste Schritte

1. **URL öffnen:** `http://<CT-IP>:8080` → Login mit `admin` und dem generierten Passwort (steht in der Installations-Zusammenfassung und in `/root/pigallery2-admin-password.txt`).
2. **Passwort ändern:** Einstellungen (Zahnrad/Profil) → Benutzer/Passwort. Das generierte Passwort wird beim ersten Start von PiGallery2 gehasht und im Klartext nur in der Root-Datei im CT abgelegt (0600).
3. **Fotos einspielen** (siehe unten) und in PiGallery2 unter **Einstellungen → Jobs → Indexing → Start** (oder per API) den Index starten. Neue/geänderte Dateien werden danach inkrementell erfasst.

## Fotos einspielen (Bilderordner)

Standardmäßig ist `/var/lib/pigallery2/images` im CT leer (enthält nur eine `README.txt`). Drei Wege:

**A) Host-Ordner per Bind-Mount (empfohlen für große Bibliotheken):**

```bash
pct stop <CTID>
pct set <CTID> -mp0 /pfad/zu/deinen/fotos,mp=/var/lib/pigallery2/images,ro=1
pct start <CTID>
```

- `ro=1` passt zur read-only-Philosophie von PiGallery2; für Uploads über die Web-UI `ro=1` weglassen und Schreibrechte sicherstellen (siehe Rechte-Hinweis).
- **Rechte in unprivileged LXC:** Host-UID/GID werden um `100000` verschoben. Übliche Dateirechte (`644`, Ordner `755`) sind lesbar. Schreiben setzt Besitz `100000 + UID/GID des CT-Users pigallery2` voraus, z. B. (Werte im CT erfragen mit `pct exec <CTID> -- id pigallery2`):
  `chown -R 100999:100991 /pfad/zu/deinen/fotos` (bei uid 999/gid 991).
- Nach dem Mount-Ändern den Indexing-Job in PiGallery2 starten (Einstellungen → Jobs).

**B) In den Container kopieren:**

```bash
tar -C /pfad/zu/fotos -cf - . | pct exec <CTID> -- tar -xf - -C /var/lib/pigallery2/images
pct exec <CTID> -- chown -R pigallery2:pigallery2 /var/lib/pigallery2/images
```

**C) Upload über die PiGallery2-Web-UI:** Einstellungen → Upload aktivieren (Standard-Mindestrolle `Admin`); Uploads legen neue Dateien an und überschreiben nichts. Der Bilderordner muss für User `pigallery2` schreibbar sein.

## Update, Status, Entfernen

Derselbe veröffentlichte One-Liner, nur mit anderem Flag:

```bash
# Update: neuestes GitHub-Release, npm ci, Service-Neustart. config.json, DB, Fotos, tmp, extensions bleiben erhalten.
bash -c "$(wget --no-cache --no-cookies -qLO - https://raw.githubusercontent.com/HatchetMan111/PiGallery2-Proxmox/main/install/pigallery2.sh)" -- --update

# Status (CT, Service, IP, Version, HTTP-Check)
bash -c "$(wget --no-cache --no-cookies -qLO - https://raw.githubusercontent.com/HatchetMan111/PiGallery2-Proxmox/main/install/pigallery2.sh)" -- --status

# Entfernen (Container inkl. aller Daten; interaktiv mit Rückfrage; --yes für Automation)
bash -c "$(wget --no-cache --no-cookies -qLO - https://raw.githubusercontent.com/HatchetMan111/PiGallery2-Proxmox/main/install/pigallery2.sh)" -- --uninstall --yes
```

- Der Installer ist **idempotent**: Ein erneuter Aufruf ohne Flag findet den Container per Hostname und führt ein Update aus (Daten bleiben erhalten); `--force` löscht und setzt neu auf.
- Ein Update erhält das Admin-Passwort und die Konfiguration (Hash-Vergleich vorher/nachher im Live-Test).
- Node wird nur installiert/aktualisiert, wenn Major 26 fehlt; die App-Version kommt aus GitHub Releases (per `--version X.Y.Z` pinbar).

## PWA, Mobil & Offline

- **Manifest:** `/manifest.json` mit `name`, `display: standalone`, `start_url`, `scope`, `theme_color`/`background_color` `#000000`, Icons als SVG (`any` + `maskable`) und PNG **192×192** + **512×512**; dazu `apple-touch-icon` 180×180, `viewport-fit=cover`, `theme-color`, `apple-mobile-web-app-*`-Meta-Tags. „Zum Home-Bildschirm hinzufügen“ ist auf iOS/Android möglich.
- **Getestet in Playwright:** Mobile 320/360/375/390/414/430 px und Desktop 768/1024/1280/1440/1920 px – kein horizontales Scrollen, `scrollX` bleibt 0, Login-Inputs 16 px (kein iOS-Auto-Zoom), Login-Button 48 px hoch. Hinweis: Bei 320/360 px weitet die Upstream-Navbar den Layout-Viewport auf 347/366 px (leichte Skalierung, kein Scrollen); der `/manifest.json` hat upstream kein `short_name`. Beides stammt aus PiGallery2 selbst, nicht aus dem Installer.
- **Offline / Service Worker:** PiGallery2 v4 bringt **keinen Service Worker** mit → die App ist **online-only**; ein Reload ohne Netz zeigt die Browser-Fehlerseite, keine App-Shell. Das ist Upstream-Verhalten und wird nicht weggepatcht.
- **Secure Context:** Manifest, Icons und „Zum Startbildschirm“ funktionieren über `http://<CT-IP>:8080`. Ein Chrome-Install-Prompt bzw. PWA-Vollinstallation erwartet HTTPS (oder `localhost`); für echte PWA-Nutzung im LAN/von außen einen HTTPS-Reverse-Proxy (Caddy/nginx/Traefik) vor `http://<CT-IP>:8080` setzen. PiGallery2 selbst empfiehlt wegen fehlendem Login-Rate-Limit ohnehin einen Reverse Proxy.

## Sicherheit & Datenschutz

- **Kein Cloud-Dienst, keine Telemetrie** im Installer; Fotos, DB und Konfiguration bleiben im CT unter `/var/lib/pigallery2`.
- **Kein Default-Passwort `admin/admin`:** Der Installer erzeugt ein Zufallspasswort und legt es als `Users.enforcedUsers` in `config.json` an; PiGallery2 hasht es beim ersten Start (`encryptedPassword`) und legt den Admin an. Klartext nur in `/root/pigallery2-admin-password.txt` im CT (0600, root).
- **Container-Härtung:** unprivileged, eigener Systemuser `pigallery2` (kein Login), gehärtete systemd-Unit (`ProtectSystem=strict`, `ProtectHome`, `PrivateTmp`, `NoNewPrivileges`, `RestrictSUIDSGID`, `ReadWritePaths=/var/lib/pigallery2`), `keyctl=1/nesting=1` nur für systemd.
- **PiGallery2 drosselt Login-Versuche nicht** (Upstream-Doku): Nicht direkt ins Internet stellen; Reverse Proxy mit Rate-Limit davor. Admin-Passwort nach dem ersten Login ändern.
- **Backups:** `vzdump`/Snapshot des CT. `/var/lib/pigallery2/images` sind die Originale (read-only), `config/` enthält Einstellungen/Benutzer, `db/` ist ein neu aufbaubarer Cache.
- Der Bilderordner ist standardmäßig für `pigallery2` beschreibbar (Uploads/Index-Schreibrechte); mit Bind-Mount `ro=1` wird er read-only eingebunden.

## Stolpersteine & Design-Entscheidungen

- **Native Installation statt Docker:** Upstream unterstützt offiziell Docker, die native Installation ist „possible, not supported“. Für den LXC ist nativ deutlich leichter (kein Docker-in-LXC, kein `nesting`-Overhead): Wir nutzen das offizielle Release-ZIP (`pigallery2-release.zip`) und `npm ci --omit=dev`. Getestet mit 4.0.0.
- **Node 26 LTS:** PiGallery2 4.0 verlangt `^24.15.0 || ^26.12.0`. Der Installer lädt Node 26 LTS direkt von nodejs.org (SHA256 geprüft) – kein NodeSource-Repo, das auf Debian 13 gern mit `trixie`-404 bricht.
- **`pct exec`-PATH:** Proxmox liefert `/sbin:/bin:/usr/sbin:/usr/bin` (ohne `/usr/local/bin`) – das In-Container-Script ergänzt `/usr/local/bin`, sonst wären `node`/`npm` nach der Installation nicht auffindbar.
- **`systemd-journald` braucht `keyctl=1`:** Ohne `--features nesting=1,keyctl=1` startet `systemd-journald` in Debian 13 mit `status=243/CREDENTIALS`, `journalctl -u pigallery2` bleibt leer. Der Installer setzt die Features.
- **`ffmpeg` zieht viele Pakete:** Debian-`ffmpeg` hat harte Abhängigkeiten (u. a. Mesa/Vulkan/GTK-Bibliotheken, ~200 Pakete). Mit `--no-install-recommends` wird es kleiner; der apt-Schritt dauert je nach I/O trotzdem einige Minuten und läuft nur beim ersten Mal (Updates sind schnell).
- **Storage-Reserve:** Wie in den Community-Scripts üblich wählt der Installer den Thin-Pool nur, wenn nach der Disk 25 % des Pools (min. 5 GB) frei bleiben; sonst `dir`-Storage; sonst bricht er vor `pct create` ab. Auf vollem Host `--storage NAME` explizit setzen.
- **Port < 1024:** Nicht erlaubt, weil `pigallery2` als non-root läuft (Default 8080; `--port` ab 1024).
- **Bind-Mount & unprivileged LXC:** Host-Dateien werden UID/GID-umgemappt (Offset 100000); Leserechte genügen für die Galerie, Schreiben braucht passende UID/GID oder `ro=1` mit Uploads aus.
- **DB ist Cache:** PiGallery2 benennt Breaking Changes der DB offen – nach Upgrades ggf. Indexing neu laufen lassen; Fotos/Ordnerstruktur bleiben unberührt.

## Dateien im Repo

| Datei | Zweck |
| --- | --- |
| `install/pigallery2.sh` | One-Liner-Installer (Host-Script + eingebettetes In-Container-Setup) |
| `deploy/pigallery2.service` | systemd-Unit (Quelle der Wahrheit; mit dem eingebetteten Unit per Harness abgeglichen) |
| `harness/run.sh` | Mock-PVE-Harness (190 Checks: Host-CLI, Storage/Template/Arch, ID-Kollision, One-Liner-Formen, Update/Status/Uninstall, Fehlerkette, Inner-Script) |
| `harness/ui_check.py` | Playwright UI-/Responsive-/PWA-QA gegen die laufende Instanz |
| `docs/preview.png`, `docs/preview-mobile.png` | Vorschaubilder der echten Web-UI |

## Live-Test-Nachweis

**Getestet am 2026-12-29 auf ProxSmartHome (`10.120.1.11`, Proxmox VE 9.1.1, Kernel 6.17.2-2-pve) – frischer Default-Install genau wie im README beschrieben.**

| Punkt | Ergebnis |
| --- | --- |
| Getesteter Stand | `6d9ab3c` (Installer-Script; README-Commit danach), GitHub `HatchetMan111/PiGallery2-Proxmox` |
| Installationsbefehl | README-Einzeiler **ohne Flags** (interaktiv am Terminal), alle 8 Abfragen mit Enter = Defaults: vorgeschlagene CT-ID **112**, 2 vCPU, 2048 MB RAM, 8 GB Disk, unprivileged ja, DHCP, Root-/Admin-Passwort leer = generiert → **Exit 0** |
| Container | CT **112** `pigallery2`, IP **10.120.1.209:8080** (DHCP), Debian 13 (`debian-13-standard_13.6-1_amd64`), `unprivileged: 1`, `features: nesting=1,keyctl=1`, `onboot: 1`, `rootfs: local:112/vm-112-disk-0.raw,size=8G` |
| Storage | Auto-Wahl griff korrekt: Thin-Pool ohne 25-%-Reserve (84,7 % belegt), `local` mit 34,8 GB frei → **Fallback `local` (dir)**, ganz ohne `--storage` |
| Laufzeit | Node **v26.15.1** (SHA256-geprüft von nodejs.org), npm 11.21.3, PiGallery2 **4.0.0**, 222 npm-Pakete (`npm ci --omit=dev`) |
| Service | `pigallery2.service` `active`/`enabled`, `systemd-journald` `active`, `journalctl -u pigallery2` zeigt Start, „Saving enforced user: admin“ und „Listening on port 8080“; `GET /heartbeat` → **200**, `GET /` → **200** |
| Reboot-Test | `pct reboot 112` → Service `active`, journald `active`, IP unverändert `10.120.1.209`, `/heartbeat` **200**, `/` **200**, `onboot: 1` |
| Update-Test | `… -- --update --non-interactive` **ohne `--id`** (automatische CT-Suche per Hostname) → **Exit 0**; `config.json`-SHA256 vorher/nachher identisch (`a627bc…`), Bilder-Hash identisch (`8de4b892…`, 10 JPGs), Admin-Passwort erhalten, Service + HTTP grün |
| Status-Test | `… -- --status --non-interactive` (ohne `--id`) → **Exit 0**: CT 112 automatisch gefunden, running, Service active, IP 10.120.1.209, Version 4.0.0, HTTP 200 |
| UI-Check (Playwright) | **112/112 Prüfungen grün**: Login-Seite, Login → Galerie, 4 Ordner, Ordneransicht mit geladenen Thumbnails (4/4), Lightbox, keine unerwarteten Browser-/Konsolenfehler; Mobile 320/360/375/390/414/430 px + Tablet/Desktop 768/1024/1280/1440/1920 px ohne horizontales Scrollen |
| PWA-Check | `/manifest.json` 200 (name, display standalone, start_url/scope, theme/background, Icons SVG any+maskable + PNG 192×192/512×512), `/icon_180.png` 180×180, alle Icon-URLs 200; `viewport-fit=cover`, `theme-color`, `apple-touch-icon`, `apple-mobile-web-app-*` vorhanden |
| Offline/Service Worker | über `localhost`-Tunnel (Secure Context): `navigator.serviceWorker.getRegistrations()` = **0**; Offline-Reload → Browser-Fehlerseite (`net::ERR_INTERNET_DISCONNECTED`) – PiGallery2 v4 ist **online-only** (kein Service Worker im Upstream) |
| Hinweise (Upstream) | `manifest.json` ohne `short_name`; bei 320/360 px weitet die Navbar den Layout-Viewport auf 347/366 px (kein Scrollen, leichte Skalierung) |
| Demo-Daten | 10 generierte Demo-JPGs in 4 Ordnern nur in der Live-Test-Instanz CT 112 (Indexing-Job per API gestartet → `recursiveMediaCount` 10), nicht Teil des Installers. Der frühere Test-CT 129 wurde für diesen frischen Default-Test entfernt/ersetzt. |
| Vorschaubilder | `docs/preview.png` (1440×900, 323 KB) und `docs/preview-mobile.png` (390×844, 113 KB), aufgenommen von der echten Live-UI unter `http://10.120.1.209:8080` |
| Harness | `bash harness/run.sh` → **190/190 grün** (Host- und Inner-Script gegen gemocktes PVE, inkl. interaktivem 8×-Enter-Default-Test; `bash -n` + `shellcheck -S warning` sauber) |

Live-Test-Logauszug (frischer interaktiver Default-Install, gekürzt):

```
[INFO] Nächste freie CT-ID: 112
Container-ID [112]:
CPU-Kerne [2]:
RAM in MB [2048]:
Disk in GB [8]:
Unprivileged Container (empfohlen)? [J/n]:
Statische IP (CIDR, leer = DHCP):
Root-Passwort für den Container (leer = generieren):
Admin-Passwort für PiGallery2 (leer = generieren):
[INFO] Storage automatisch gewählt: local (34.8 GB frei)
[INFO] Hinweis: Thin-Pool hatte nicht genug Platz/Reserve – daher local.
[ OK ] Template: local:vztmpl/debian-13-standard_13.6-1_amd64.tar.zst
[INFO] Erstelle Container 112 (pigallery2): 2 vCPU, 2048 MB RAM, 8 GB Disk, local
[ OK ] Container 112 läuft (Status: running)
[ OK ] Container-IP: 10.120.1.209
[ OK ] DNS im Container funktioniert (3x bestätigt)
[INFO] PiGallery2-Upstream-Version: 4.0.0
  [pigallery2] Installiere Node v26.15.1 (x64) von nodejs.org
  [pigallery2] Node v26.15.1 + npm 11.21.3 installiert
  [pigallery2] Lade PiGallery2 4.0.0: …/releases/download/4.0.0/pigallery2-release.zip
  [pigallery2] Installiere Produktions-Abhängigkeiten (npm ci --omit=dev)
  [pigallery2] Lege config.json mit Admin-Benutzer 'admin' und Datenpfaden an
  [pigallery2] Admin-Login 'admin' verifiziert (HTTP 200)
  [pigallery2] Fertig: PiGallery2 4.0.0 läuft auf Port 8080
[ OK ] Service pigallery2 ist aktiv
[ OK ] HTTP-Check vom Host: http://10.120.1.209:8080/heartbeat -> 200
[ OK ] Web-UI erreichbar (HTTP 200 auf http://10.120.1.209:8080/)
[ OK ] PiGallery2 ist bereit!
```

Hinweis: Der frische Install dauerte auf dem Testhost einige Minuten – der apt-Schritt für `ffmpeg` (viele harte Debian-Abhängigkeiten) dominiert; `npm ci` selbst braucht nur ~10–13 s. Updates sind deutlich schneller (kein Neu-Download von Node, apt nur Abgleich).

Live-CT 112 (Testinstanz auf ProxSmartHome): `http://10.120.1.209:8080`, Admin-Benutzer `admin`, Passwort in `/root/pigallery2-admin-password.txt` im CT (`pct exec 112 -- cat /root/pigallery2-admin-password.txt`).

## Lizenz

- Installer: MIT (`LICENSE`)
- PiGallery2: MIT – Copyright Patrik J. Braun, <https://github.com/bpatrik/pigallery2>
