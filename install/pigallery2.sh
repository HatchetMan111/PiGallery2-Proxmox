#!/usr/bin/env bash
# =============================================================================
#  PiGallery2-Proxmox – Proxmox VE One-Liner Installer (Community-Scripts-Stil)
#  Upstream: https://github.com/bpatrik/pigallery2 (MIT)
#  Zweck:    Erstellt einen unprivilegierten Debian-13-LXC, installiert
#            PiGallery2 nativ (Node 26 LTS + offizielles Release-ZIP) als
#            systemd-Service und verifiziert die Web-UI.
#  Aufruf (auf dem Proxmox-Host, als root):
#      bash -c "$(wget --no-cache --no-cookies -qLO - https://raw.githubusercontent.com/HatchetMan111/PiGallery2-Proxmox/main/install/pigallery2.sh)"
#  Optionen:
#      --update | --status | --uninstall | --yes | --force | --non-interactive
#      --id N --hostname NAME --port PORT --admin-password PW --version X.Y.Z
#      --storage NAME --rootfs GB --cores N --memory MB --swap MB --bridge BR
#      --ip CIDR --gateway IP --password PW --template-storage NAME --debug
#  Env-Alternativen: CTID CT_NAME APP_PORT ADMIN_PASSWORD CPU RAM SWAP DISK
#                    UNPRIV BRIDGE STATIC_IP GATEWAY CT_PASSWORD STORAGE
#                    TEMPLATE_STORAGE VERSION
# =============================================================================
set -Eeuo pipefail

# ── Konstanten ──────────────────────────────────────────────────────────────
APP_NAME="PiGallery2"
REPO_URL="https://github.com/HatchetMan111/PiGallery2-Proxmox"
RAW_URL="https://raw.githubusercontent.com/HatchetMan111/PiGallery2-Proxmox/main/install/pigallery2.sh"
GH_OWNER="bpatrik"
GH_REPO="pigallery2"
FALLBACK_VERSION="4.0.0"
INSTALL_DIR="/opt/pigallery2"
DATA_DIR="/var/lib/pigallery2"
SERVICE_NAME="pigallery2"
HEALTH_PATH="/heartbeat"
LOG_FILE="/tmp/pigallery2-install.log"
ONE_LINER="bash -c \"\$(wget --no-cache --no-cookies -qLO - ${RAW_URL})\""

# ── Defaults (per Umgebungsvariable/CLI überschreibbar) ─────────────────────
DEFAULT_CPU=2
DEFAULT_RAM=2048
DEFAULT_SWAP=2048
DEFAULT_DISK=8
DEFAULT_BRIDGE="vmbr0"
DEFAULT_OS="debian"
DEFAULT_OS_VERSION="13"
DEFAULT_PORT=8080

CTID="${CTID:-}"
CT_NAME="${CT_NAME:-pigallery2}"
APP_PORT="${APP_PORT:-$DEFAULT_PORT}"
ADMIN_PASSWORD="${ADMIN_PASSWORD:-}"
VERSION="${VERSION:-}"
CPU="${CPU:-$DEFAULT_CPU}"
RAM="${RAM:-$DEFAULT_RAM}"
SWAP="${SWAP:-$DEFAULT_SWAP}"
DISK="${DISK:-$DEFAULT_DISK}"
UNPRIV="${UNPRIV:-1}"
BRIDGE="${BRIDGE:-$DEFAULT_BRIDGE}"
STATIC_IP="${STATIC_IP:-}"
GATEWAY="${GATEWAY:-}"
CT_PASSWORD="${CT_PASSWORD:-}"
STORAGE="${STORAGE:-}"
TEMPLATE_STORAGE="${TEMPLATE_STORAGE:-local}"

TEMPLATE_VOLID=""
CT_IP=""
REF_VERSION=""
NON_INTERACTIVE=0
ASSUME_YES=0
FORCE=0
ACTION="install"
CURRENT_STAGE="Initialisierung"
TMP_DIR=""

# ── Ausgabe ─────────────────────────────────────────────────────────────────
if [[ -t 1 ]]; then
  GN=$'\033[1;32m'; YW=$'\033[1;33m'; RD=$'\033[1;31m'
  BL=$'\033[1;34m'; CL=$'\033[0m'
else
  GN=""; YW=""; RD=""; BL=""; CL=""
fi
msg_info() { printf '%s[INFO]%s %s\n' "$BL" "$CL" "$*"; }
msg_ok()   { printf '%s[ OK ]%s %s\n' "$GN" "$CL" "$*"; }
msg_warn() { printf '%s[WARN]%s %s\n' "$YW" "$CL" "$*"; }
msg_err()  { printf '%s[FAIL]%s %s\n' "$RD" "$CL" "$*" >&2; }

usage() {
  cat <<EOF
${APP_NAME}-Installer für Proxmox VE

  ${ONE_LINER}

Optionen (hinter das schließende Anführungszeichen hängen, z. B. ... " --id 130):
  --update             Vorhandene Installation aktualisieren (config/db/images bleiben)
  --status             Zustand der bestehenden Installation anzeigen
  --uninstall          Container entfernen (mit --yes ohne Rückfrage)
  --id ID              Container-ID (Default: nächste freie bzw. per Hostname finden)
  --hostname NAME      Hostname des Containers (Default: pigallery2)
  --port PORT          Web-Port (Default: 8080, erlaubt: 1024-65535)
  --admin-password PW  Admin-Passwort für PiGallery2 (Default: generiert; min. 8 Zeichen)
  --version X.Y.Z      PiGallery2-Release-Tag (Default: neuestes GitHub-Release)
  --storage NAME       Storage für rootfs (Default: automatisch, Thin-Pool bevorzugt)
  --rootfs GB          Disk-Größe in GB (Default: 8)
  --cores N            vCPUs (Default: 2)
  --memory MB          RAM in MB (Default: 2048)
  --swap MB            Swap in MB (Default: 2048)
  --bridge BR          Bridge (Default: vmbr0)
  --ip CIDR            Statische IP statt DHCP (z. B. 192.168.1.50/24) + --gateway
  --gateway IP         Gateway für statische IP
  --password PW        Root-Passwort im Container (Default: generiert)
  --template-storage S Template-Storage (Default: local)
  --force              Bestehenden Container löschen und neu aufsetzen
  --yes, -y            Rückfragen automatisch mit ja beantworten
  --non-interactive    Keine Rückfragen, Defaults + Umgebungsvariablen verwenden
  --debug              Bash-Trace (set -x)
  -h, --help           Diese Hilfe

Env-Variablen: CTID CT_NAME APP_PORT ADMIN_PASSWORD CPU RAM SWAP DISK UNPRIV
               BRIDGE STATIC_IP GATEWAY CT_PASSWORD STORAGE TEMPLATE_STORAGE VERSION
EOF
}

# ── Fehlerkette + Log ───────────────────────────────────────────────────────
cleanup() {
  if [[ -n "${TMP_DIR:-}" && -d "$TMP_DIR" ]]; then
    rm -rf "$TMP_DIR" 2>/dev/null || true
  fi
}

on_error() {
  local ec=$1 line=$2 cmd=$3
  {
    printf '\n==================== FEHLER ====================\n'
    printf 'Exit-Code : %s\n' "$ec"
    printf 'Zeile     : %s\n' "$line"
    printf 'Befehl    : %s\n' "$cmd"
    printf 'Phase     : %s\n' "$CURRENT_STAGE"
    printf 'CTID      : %s\n' "${CTID:-<noch nicht gesetzt>}"
    printf '================================================\n'
  } >&2
  if [[ -f "$LOG_FILE" ]]; then
    printf 'Letzte Logzeilen (%s):\n' "$LOG_FILE" >&2
    tail -n 15 "$LOG_FILE" 2>/dev/null | sed 's/^/    /' >&2 || true
  fi
  if [[ -n "${CTID:-}" ]] && pct status "$CTID" &>/dev/null; then
    printf 'Container-Diagnose (CT %s):\n' "$CTID" >&2
    pct exec "$CTID" -- sh -c '
      echo "--- systemctl is-active ---"; systemctl is-active pigallery2 2>/dev/null || true
      echo "--- systemctl status ---"; systemctl status pigallery2 --no-pager -l 2>/dev/null | tail -n 25 || true
      echo "--- journalctl -u pigallery2 (letzte 60) ---"; journalctl -u pigallery2 -n 60 --no-pager 2>/dev/null || true
      echo "--- ss -ltnp ---"; ss -ltnp 2>/dev/null || true
    ' 2>/dev/null | sed 's/^/    /' >&2 || true
    printf 'Container %s wurde NICHT gelöscht – Inspektion: pct enter %s\n' "$CTID" "$CTID" >&2
    printf 'Aufräumen: pct stop %s && pct destroy %s --purge\n' "$CTID" "$CTID" >&2
  fi
  printf 'Vollständiges Log: %s\n' "$LOG_FILE" >&2
  exit "$ec"
}

# ── Argumente ───────────────────────────────────────────────────────────────
parse_args() {
  local -a args=("$@")
  # `bash -c "$(wget …)" --id 150` setzt $0 auf "--id" (und $1 auf "150")
  if [[ "$0" == -* && "$0" != "--" ]]; then
    args=("$0" "${args[@]}")
  fi
  local arg
  local -a clean=()
  for arg in "${args[@]}"; do
    # Copy-Paste-Anführungszeichen tolerieren
    arg="${arg#\"}"; arg="${arg%\"}"; arg="${arg#\'}"; arg="${arg%\'}"
    [[ -n "$arg" ]] && clean+=("$arg")
  done
  local i=0 n=${#clean[@]} val
  while (( i < n )); do
    arg="${clean[$i]}"
    val=""
    if [[ "$arg" == --*=* ]]; then
      val="${arg#*=}"
      arg="${arg%%=*}"
    fi
    case "$arg" in
      --update)          ACTION="update" ;;
      --status)          ACTION="status" ;;
      --uninstall)       ACTION="uninstall" ;;
      --yes|-y)          ASSUME_YES=1 ;;
      --force)           FORCE=1 ;;
      --debug|-x)        set -x ;;
      --non-interactive) NON_INTERACTIVE=1 ;;
      -h|--help)         usage; exit 0 ;;
      --id|--hostname|--storage|--rootfs|--cores|--memory|--swap|--bridge|\
      --ip|--gateway|--password|--port|--admin-password|--version|--template-storage)
        if [[ -z "$val" ]]; then
          i=$((i+1))
          (( i < n )) || { msg_err "Wert fehlt für $arg"; exit 1; }
          val="${clean[$i]}"
        fi
        case "$arg" in
          --id)               CTID="$val" ;;
          --hostname)         CT_NAME="$val" ;;
          --storage)          STORAGE="$val" ;;
          --rootfs)           DISK="$val" ;;
          --cores)            CPU="$val" ;;
          --memory)           RAM="$val" ;;
          --swap)             SWAP="$val" ;;
          --bridge)           BRIDGE="$val" ;;
          --ip)               STATIC_IP="$val" ;;
          --gateway)          GATEWAY="$val" ;;
          --password)         CT_PASSWORD="$val" ;;
          --port)             APP_PORT="$val" ;;
          --admin-password)   ADMIN_PASSWORD="$val" ;;
          --version)          VERSION="$val" ;;
          --template-storage) TEMPLATE_STORAGE="$val" ;;
        esac
        ;;
      *) msg_err "Unbekannte Option: $arg"; usage; exit 1 ;;
    esac
    i=$((i+1))
  done
}

require_root() {
  [[ ${EUID:-$(id -u)} -eq 0 ]] || {
    msg_err "Bitte als root ausführen (Proxmox-Shell oder sudo -i)."
    exit 1
  }
  command -v pct >/dev/null 2>&1 || {
    msg_err "pct nicht gefunden – läuft das auf einem Proxmox-VE-Host?"
    exit 1
  }
}

setup_logging() {
  TMP_DIR=$(mktemp -d /tmp/pigallery2-install.XXXXXX) || TMP_DIR="/tmp/pigallery2-install.$$"
  mkdir -p "$TMP_DIR"
  trap cleanup EXIT
  trap 'on_error $? $LINENO "$BASH_COMMAND"' ERR
  if [[ -w "$(dirname "$LOG_FILE")" ]]; then
    # shellcheck disable=SC2094
    exec > >(tee "$LOG_FILE") 2>&1
  fi
}

validate_inputs() {
  if ! [[ "$CT_NAME" =~ ^[a-z0-9][a-z0-9-]*$ ]]; then
    msg_err "Hostname '${CT_NAME}' ungültig (nur a-z, 0-9, '-')."; exit 1
  fi
  if ! [[ "$APP_PORT" =~ ^[0-9]+$ ]] || (( APP_PORT < 1024 || APP_PORT > 65535 )); then
    msg_err "Port '${APP_PORT}' ungültig (1024-65535, Dienst läuft als non-root)."; exit 1
  fi
  if ! [[ "$CPU" =~ ^[0-9]+$ ]] || (( CPU < 1 || CPU > 64 )); then
    msg_err "CPU-Kerne '${CPU}' ungültig (1-64)."; exit 1
  fi
  if ! [[ "$RAM" =~ ^[0-9]+$ ]] || (( RAM < 512 )); then
    msg_err "RAM '${RAM}' ungültig (mind. 512 MB)."; exit 1
  fi
  if ! [[ "$SWAP" =~ ^[0-9]+$ ]]; then
    msg_err "Swap '${SWAP}' ungültig."; exit 1
  fi
  if ! [[ "$DISK" =~ ^[0-9]+$ ]] || (( DISK < 2 || DISK > 500 )); then
    msg_err "Disk '${DISK}' ungültig (2-500 GB)."; exit 1
  fi
  if [[ "$UNPRIV" != "0" && "$UNPRIV" != "1" ]]; then
    msg_err "UNPRIV muss 0 oder 1 sein."; exit 1
  fi
}

gen_password() {
  openssl rand -base64 12 2>/dev/null | tr -d '/+=' || true
}

validate_admin_password() {
  local pw=$1
  if [[ ! "$pw" =~ ^[A-Za-z0-9._@-]{8,}$ ]]; then
    msg_err "Admin-Passwort ungültig: mind. 8 Zeichen, nur A-Z a-z 0-9 . _ @ -"
    return 1
  fi
  return 0
}

# ── Interaktion ─────────────────────────────────────────────────────────────
ask() { # <prompt> <default> <zielvariable>
  local prompt=$1 default=$2 __var=$3 answer=""
  if (( NON_INTERACTIVE )); then
    printf -v "$__var" '%s' "$default"
    return
  fi
  if [[ -n "$default" ]]; then
    read -erp "${prompt} [${default}]: " answer
  else
    read -erp "${prompt}: " answer
  fi
  printf -v "$__var" '%s' "${answer:-$default}"
}

ask_yes_no() { # <prompt> <default: y|n>
  local prompt=$1 default=${2:-n} answer=""
  if (( NON_INTERACTIVE )); then
    [[ "$default" == "y" ]]
    return
  fi
  read -r -p "${prompt} [j/N]: " answer
  answer=${answer:-$default}
  [[ "$answer" =~ ^[jJyY]$ ]]
}

# ── Container-Helfer ────────────────────────────────────────────────────────
validate_ctid() {
  local id=$1
  [[ "$id" =~ ^[0-9]+$ ]] || { msg_err "CTID muss numerisch sein."; return 1; }
  (( id >= 100 && id <= 999999999 )) || {
    msg_err "CTID muss zwischen 100 und 999999999 liegen."
    return 1
  }
  return 0
}

next_free_id() {
  local id
  id=$(pvesh get /cluster/nextid --output-format json 2>/dev/null | tr -d '"' || true)
  [[ "$id" =~ ^[0-9]+$ ]] || id=100
  while pct status "$id" &>/dev/null || qm status "$id" &>/dev/null; do
    id=$((id+1))
  done
  printf '%s\n' "$id"
}

container_running() {
  local st
  st=$(pct status "$CTID" 2>/dev/null) || return 1
  [[ "$st" == *running* ]]
}

stop_container() {
  container_running || return 0
  # `pct stop` kennt in PVE 9 kein --timeout (Shutdown-Timeout nur bei pct shutdown)
  pct stop "$CTID" >/dev/null 2>&1 || true
  local i
  for (( i = 1; i <= 30; i++ )); do
    container_running || return 0
    sleep 1
  done
  msg_warn "Container ${CTID} stoppt nicht innerhalb von 30 s."
  return 1
}

find_ct_id_by_hostname() {
  local id cfg
  id=$(pct list 2>/dev/null | LC_ALL=C awk -v h="$CT_NAME" 'NR>1 && $NF==h {print $1; exit}' || true)
  if [[ -n "$id" ]]; then
    printf '%s\n' "$id"
    return 0
  fi
  while read -r id; do
    [[ -n "$id" ]] || continue
    cfg=$(pct config "$id" 2>/dev/null || true)
    if [[ "$cfg" == *"hostname: ${CT_NAME}"* ]]; then
      printf '%s\n' "$id"
      return 0
    fi
  done < <(pct list 2>/dev/null | LC_ALL=C awk 'NR>1 {print $1}')
  return 0
}

resolve_existing_ctid() {
  if [[ -n "$CTID" ]]; then
    pct status "$CTID" &>/dev/null || {
      msg_err "Container ${CTID} existiert nicht."
      exit 1
    }
    return 0
  fi
  local id
  id=$(find_ct_id_by_hostname || true)
  if [[ -n "$id" ]]; then
    CTID="$id"
    msg_info "Container ${CTID} (${CT_NAME}) automatisch gefunden"
    return 0
  fi
  if (( NON_INTERACTIVE )); then
    msg_err "Kein Container mit Hostname '${CT_NAME}' gefunden – CTID=<id> setzen."
    exit 1
  fi
  ask "Container-ID der bestehenden Installation" "" CTID
  [[ -n "$CTID" ]] || { msg_err "Keine Container-ID angegeben."; exit 1; }
  pct status "$CTID" &>/dev/null || { msg_err "Container ${CTID} existiert nicht."; exit 1; }
}

host_arch() {
  case "$(uname -m 2>/dev/null || echo unbekannt)" in
    x86_64)        echo "amd64" ;;
    aarch64|arm64) echo "arm64" ;;
    *)             echo "" ;;
  esac
}

get_ct_ip() {
  local ct_id=$1
  if [[ -n "$STATIC_IP" ]]; then
    printf '%s\n' "${STATIC_IP%%/*}"
    return 0
  fi
  pct exec "$ct_id" -- hostname -I 2>/dev/null | LC_ALL=C awk '{print $1}' || true
  return 0
}

ensure_ct_running() {
  local ct_id=$1 state
  state=$(pct status "$ct_id" 2>/dev/null || echo "status: unknown")
  state="${state#status: }"
  if [[ "$state" == *running* ]]; then
    return 0
  fi
  msg_warn "Container ${ct_id} läuft nicht (Status: ${state}) – starte ihn ..."
  pct start "$ct_id" || msg_err "pct start ${ct_id} fehlgeschlagen"
  local i ip=""
  for (( i = 1; i <= 60; i++ )); do
    ip=$(pct exec "$ct_id" -- hostname -I 2>/dev/null | LC_ALL=C awk '{print $1}' || true)
    if [[ -n "$ip" ]]; then
      msg_ok "Container läuft (IP: ${ip})"
      return 0
    fi
    sleep 1
  done
  msg_err "Container ${ct_id} hat nach 60 s keine IP (Bridge/Netz prüfen)."
  exit 1
}

verify_ct_started() {
  local id=$1 state out=""
  state=$(pct status "$id" 2>/dev/null | LC_ALL=C awk '{print $2}' || true)
  if [[ "$state" == "running" ]]; then
    msg_ok "Container ${id} läuft (Status: running)"
    return 0
  fi
  msg_warn "Container ${id} läuft NICHT (Status: ${state:-unbekannt}) – 'pct create --start 1' hat nicht gestartet."
  msg_info "Start-Versuch mit vollständiger Fehlerausgabe:"
  out=$(pct start "$id" 2>&1 || true)
  if [[ -n "$out" ]]; then
    printf '%s\n' "$out" | sed 's/^/    /'
  fi
  state=$(pct status "$id" 2>/dev/null | LC_ALL=C awk '{print $2}' || true)
  if [[ "$state" == "running" ]]; then
    msg_warn "Container ${id} läuft nach manuellem pct start – fahre fort."
    return 0
  fi
  msg_err "Container ${id} startet nicht. pct start sagte: ${out:-<keine Ausgabe>}"
  msg_err "Häufigste Ursache: Template-Architektur ≠ Host-Architektur ($(uname -m) → $(host_arch))."
  msg_info "Manuell prüfen: pct start ${id} && pct status ${id}"
  exit 1
}

wait_for_container() {
  CURRENT_STAGE="Container-Start"
  local i ip=""
  for (( i = 1; i <= 60; i++ )); do
    container_running && break
    sleep 1
  done
  container_running || {
    msg_err "Container ${CTID} läuft nach 60 s nicht."
    exit 1
  }
  if [[ -n "$STATIC_IP" ]]; then
    CT_IP="${STATIC_IP%%/*}"
    msg_ok "Container-IP (statisch): ${CT_IP}"
    return 0
  fi
  for (( i = 1; i <= 90; i++ )); do
    ip=$(pct exec "$CTID" -- hostname -I 2>/dev/null | LC_ALL=C awk '{print $1}' || true)
    if [[ -n "$ip" ]]; then
      CT_IP="$ip"
      msg_ok "Container-IP: ${CT_IP}"
      return 0
    fi
    sleep 1
  done
  msg_err "Container ${CTID} hat keine IPv4-Adresse erhalten."
  pct exec "$CTID" -- ip addr || true
  exit 1
}

verify_ct_dns() {
  local id=$1 ok_count=0 tries=0
  msg_info "Prüfe DNS im Container (3x hintereinander) ..."
  while true; do
    if pct exec "$id" -- getent hosts deb.debian.org >/dev/null 2>&1; then
      ok_count=$((ok_count + 1))
      if (( ok_count >= 3 )); then
        msg_ok "DNS im Container funktioniert (3x bestätigt)"
        return 0
      fi
    else
      ok_count=0
    fi
    tries=$((tries + 1))
    (( tries < 10 )) || break
    sleep 2
  done
  local host_ns ns_list
  host_ns=$(grep -h '^nameserver' /etc/resolv.conf 2>/dev/null | LC_ALL=C awk '{print $2}' | grep -v '^127\.' | sed -n '1p' || true)
  ns_list="1.1.1.1 8.8.8.8 9.9.9.9"
  [[ -n "$host_ns" ]] && ns_list="${host_ns} ${ns_list}"
  msg_warn "DNS im Container defekt – schreibe Fallback-Nameserver (${ns_list}) nach /etc/resolv.conf"
  pct exec "$id" -- sh -c "printf 'nameserver %s\n' ${ns_list} > /etc/resolv.conf"
  pct exec "$id" -- bash -c 'mkdir -p /etc/dhcp/dhclient-enter-hooks.d && printf "make_resolv_conf() { :; }\n" > /etc/dhcp/dhclient-enter-hooks.d/no-dns'
  if pct exec "$id" -- getent hosts deb.debian.org >/dev/null 2>&1; then
    msg_ok "DNS-Fallback aktiv – Auflösung funktioniert"
    return 0
  fi
  msg_err "DNS im Container weiterhin ohne Funktion (auch mit Fallback)."
  msg_info "Prüfe: pct exec ${id} -- cat /etc/resolv.conf && pct exec ${id} -- ping -c2 1.1.1.1"
  exit 1
}

# ── Storage: Thin-Pools zuerst, aber nur mit Reserve ────────────────────────
select_storage() {
  if [[ -n "$STORAGE" ]]; then
    local names
    names=$(pvesm status --content rootdir 2>/dev/null | LC_ALL=C awk 'NR>1 {print $1}' || true)
    if [[ $'\n'"$names"$'\n' != *$'\n'"$STORAGE"$'\n'* ]]; then
      msg_err "Storage '${STORAGE}' existiert nicht oder unterstützt kein rootdir."
      exit 1
    fi
    msg_warn "Storage '${STORAGE}' explizit vorgegeben – Platz/Reserve selbst geprüft?"
    return
  fi

  local -a rows=()
  mapfile -t rows < <(pvesm status --content rootdir 2>/dev/null | LC_ALL=C awk '
    NR==1 { kib = ($0 ~ /KiB/) ? 1 : 0; next }
    $3 != "active" { next }
    {
      total = $4
      avail = $(NF-1)
      div = kib ? 1048576 : 1073741824
      printf "%s %s %.1f %.1f\n", $1, $2, total / div, avail / div
    }')

  local thin_pick="" thin_pick_avail="" other_pick="" other_pick_avail=""
  local row name type total_gb avail_gb reserve_gb fits
  for row in "${rows[@]}"; do
    read -r name type total_gb avail_gb <<< "$row"
    case "$type" in
      lvmthin|zfspool|btrfs)
        reserve_gb=$(LC_ALL=C awk -v t="$total_gb" 'BEGIN { r = t + 0; r = r * 0.25; if (r < 5) r = 5; printf "%.1f", r }')
        fits=$(LC_ALL=C awk -v a="$avail_gb" -v d="$DISK" -v r="$reserve_gb" \
          'BEGIN { a += 0; d += 0; r += 0; print (a - d >= r) ? "1" : "0" }')
        if [[ "$fits" == "1" && -z "$thin_pick" ]]; then
          thin_pick="$name"; thin_pick_avail="$avail_gb"
        fi
        ;;
      dir|lvm)
        fits=$(LC_ALL=C awk -v a="$avail_gb" -v d="$DISK" 'BEGIN { a += 0; d += 0; print (a >= d) ? "1" : "0" }')
        if [[ "$fits" == "1" && -z "$other_pick" ]]; then
          other_pick="$name"; other_pick_avail="$avail_gb"
        fi
        ;;
    esac
  done

  if [[ -n "$thin_pick" ]]; then
    STORAGE="$thin_pick"
    msg_info "Storage automatisch gewählt: ${STORAGE} (Thin-Pool, ${thin_pick_avail} GB frei)"
  elif [[ -n "$other_pick" ]]; then
    STORAGE="$other_pick"
    msg_info "Storage automatisch gewählt: ${STORAGE} (${other_pick_avail} GB frei)"
    msg_info "Hinweis: Thin-Pool hatte nicht genug Platz/Reserve – daher ${STORAGE}."
  else
    msg_err "Kein Storage hat genug freien Platz für ${DISK} GB (Thin-Pool zusätzlich mit 25 %/min. 5 GB Reserve)."
    msg_info "pvesm status prüfen, aufräumen, kleineres Disk wählen oder STORAGE explizit setzen."
    exit 1
  fi
}

# ── Template ────────────────────────────────────────────────────────────────
select_template() {
  CURRENT_STAGE="Template"
  msg_info "Aktualisiere Template-Liste (pveam update)"
  pveam update >/dev/null 2>&1 || msg_warn "pveam update fehlgeschlagen – nutze vorhandene Liste"

  local arch tpl
  arch=$(host_arch)
  [[ -n "$arch" ]] || { msg_err "Host-Architektur $(uname -m) wird nicht unterstützt (amd64/arm64)."; exit 1; }
  msg_info "Host-Architektur: $(uname -m) → Template-Suffix '${arch}'"
  tpl=$(pveam available --section system 2>/dev/null \
    | LC_ALL=C awk -v p="^${DEFAULT_OS}-${DEFAULT_OS_VERSION}-standard_" -v a="_${arch}.tar" \
        '$2 ~ p && index($2, a) {print $2}' \
    | sort -V | tail -n1)
  [[ -n "$tpl" ]] || {
    msg_err "Kein Template ${DEFAULT_OS}-${DEFAULT_OS_VERSION}-standard (${arch}) verfügbar."
    exit 1
  }

  local tpl_storage="${TEMPLATE_STORAGE:-local}"
  msg_info "Lade Template ${tpl} nach ${tpl_storage} (falls nicht vorhanden)"
  pveam download "$tpl_storage" "$tpl" >/dev/null 2>&1 || true

  TEMPLATE_VOLID=$(pveam list "$tpl_storage" 2>/dev/null | LC_ALL=C awk -v b="$tpl" '
    {
      line = $0
      sub(/^.*\//, "", line)
      sub(/[[:space:]].*$/, "", line)
      if (line == b) { print $1; exit }
    }') || true
  [[ -n "$TEMPLATE_VOLID" ]] || {
    msg_err "Template ${tpl} wurde nicht in '${tpl_storage}' gefunden (pveam list ${tpl_storage})."
    exit 1
  }
  # Gegenprobe: geladenes Template muss zur Host-Architektur passen
  local t_arch="${tpl%.tar*}"
  t_arch="${t_arch##*_}"
  if [[ "$t_arch" != "$arch" ]]; then
    msg_err "Template '${tpl}' passt nicht zur Host-Architektur (${arch})."
    exit 1
  fi
  msg_ok "Template: ${TEMPLATE_VOLID}"
}

# ── Container erstellen ─────────────────────────────────────────────────────
create_container() {
  CURRENT_STAGE="Container-Erstellung"
  local net="name=eth0,bridge=${BRIDGE},ip=dhcp"
  if [[ -n "$STATIC_IP" ]]; then
    net="name=eth0,bridge=${BRIDGE},ip=${STATIC_IP}"
    [[ -n "$GATEWAY" ]] && net+=",gw=${GATEWAY}"
  fi

  local -a args=(
    "$CTID" "$TEMPLATE_VOLID"
    --hostname "$CT_NAME"
    --cores "$CPU"
    --memory "$RAM"
    --swap "$SWAP"
    --rootfs "${STORAGE}:${DISK}"
    --net0 "$net"
    --unprivileged "$UNPRIV"
    # keyctl=1 braucht systemd-journald in Debian 13 (sonst Exit 243/CREDENTIALS,
    # journalctl leer); nesting=1 ist Standard für App-Container.
    --features "nesting=1,keyctl=1"
    --onboot 1
    --start 1
    --description "PiGallery2 - self-hosted photo gallery (${REPO_URL})"
  )
  [[ -n "$CT_PASSWORD" ]] && args+=(--password "$CT_PASSWORD")

  msg_info "Erstelle Container ${CTID} (${CT_NAME}): ${CPU} vCPU, ${RAM} MB RAM, ${DISK} GB Disk, ${STORAGE}"
  pct create "${args[@]}"
  # PVE 9 setzt onboot nicht zuverlässig aus --onboot → explizit setzen und prüfen.
  pct set "$CTID" --onboot 1 >/dev/null
  local ob
  ob=$(pct config "$CTID" 2>/dev/null | LC_ALL=C awk -F': ' '/^onboot:/ {print $2; exit}' || true)
  if [[ "$ob" != "1" ]]; then
    pct set "$CTID" --onboot 1 >/dev/null
  fi
  verify_ct_started "$CTID"
}

# ── Upstream-Version (GitHub Releases) ──────────────────────────────────────
fetch_release_version() {
  if [[ -z "$VERSION" ]]; then
    local resp
    resp=$(curl -fsSL --max-time 20 "https://api.github.com/repos/${GH_OWNER}/${GH_REPO}/releases/latest" 2>/dev/null || true)
    VERSION=$(printf '%s\n' "$resp" | sed -n 's/.*"tag_name"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | sed -n '1p' || true)
  fi
  if [[ ! "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+([.-][A-Za-z0-9._-]+)?$ ]]; then
    VERSION="$FALLBACK_VERSION"
  fi
  REF_VERSION="$VERSION"
  msg_info "PiGallery2-Upstream-Version: ${REF_VERSION}"
}

# ── In-Container-Setup-Script (QUOTETER Heredoc) ────────────────────────────
# Werte kommen ausschließlich als Umgebungsvariablen via `pct exec -- env`,
# damit nichts vom Host escaped werden muss.
write_inner_script() {
  cat > "$TMP_DIR/pigallery2-inner.sh" <<'INNEREOF'
#!/usr/bin/env bash
# =============================================================================
# PiGallery2 In-Container-Setup (idempotent – Install & Update)
# Env: PG2_MODE (install|update), PG2_PORT, PG2_VERSION, PG2_ADMIN_PASSWORD
# =============================================================================
set -Eeuo pipefail
export DEBIAN_FRONTEND=noninteractive
export LC_ALL=C.UTF-8
# `pct exec` liefert einen minimalen PATH (/sbin:/bin:/usr/sbin:/usr/bin) –
# ohne /usr/local/bin wären node/npm nach der Installation nicht auffindbar.
case ":$PATH:" in
  *:/usr/local/bin:*) ;;
  *) export PATH="/usr/local/bin:$PATH" ;;
esac
trap 'echo "✘ Setup-Fehler: Exit $? in Zeile $LINENO: $BASH_COMMAND" >&2' ERR

APP_USER="pigallery2"
APP_GROUP="pigallery2"
APP_DIR="/opt/pigallery2"
DATA_DIR="/var/lib/pigallery2"
SERVICE_NAME="pigallery2"
NODE_DIR="/opt/node"
NODE_MAJOR="${PG2_NODE_MAJOR:-26}"
NODE_FALLBACK="v26.15.1"
PORT="${PG2_PORT:-8080}"
VERSION="${PG2_VERSION:-4.0.0}"
MODE="${PG2_MODE:-install}"
ADMIN_PASSWORD="${PG2_ADMIN_PASSWORD:-}"
CONFIG_DIR="${DATA_DIR}/config"
CONFIG_FILE="${CONFIG_DIR}/config.json"
UNIT_FILE="/etc/systemd/system/${SERVICE_NAME}.service"
ADMIN_FILE="/root/pigallery2-admin-password.txt"

log() { printf '  [pigallery2] %s\n' "$*"; }
die() { printf '✘ %s\n' "$*" >&2; exit 1; }

apt_install() {
  local -a pkgs=("$@")
  local attempt rc=1
  for attempt in 1 2 3 4 5; do
    if apt-get update -qq -o Acquire::Retries=3 \
      && apt-get install -y -qq --no-install-recommends -o Dpkg::Options::=--force-confold "${pkgs[@]}"; then
      rc=0
      break
    fi
    echo "  apt-Versuch ${attempt} fehlgeschlagen (Lock/Netz?) – warte 10 s" >&2
    sleep 10
  done
  [[ "$rc" -eq 0 ]] || die "apt-Installation fehlgeschlagen: ${pkgs[*]}"
  apt-get check >/dev/null || die "apt-get check meldet defekte Paketabhängigkeiten"
}

ensure_user() {
  if ! getent group "$APP_GROUP" >/dev/null 2>&1; then
    groupadd --system "$APP_GROUP" || die "groupadd ${APP_GROUP} fehlgeschlagen"
  fi
  if ! id -u "$APP_USER" >/dev/null 2>&1; then
    useradd --system --gid "$APP_GROUP" --home-dir "$DATA_DIR" --no-create-home \
      --shell /usr/sbin/nologin --comment "PiGallery2 photo gallery" "$APP_USER" \
      || die "useradd ${APP_USER} fehlgeschlagen"
  fi
}

ensure_dirs() {
  install -d -m 0755 -o root -g root "$DATA_DIR"
  install -d -m 0750 -o "$APP_USER" -g "$APP_GROUP" \
    "$CONFIG_DIR" "${DATA_DIR}/db" "${DATA_DIR}/images" "${DATA_DIR}/tmp" "${DATA_DIR}/extensions"
  if [[ ! -f "${DATA_DIR}/images/README.txt" ]]; then
    cat > "${DATA_DIR}/images/README.txt" <<'IMGEOF'
PiGallery2-Bilderordner
=======================
Hier liegen die Fotos (Unterordner werden als Alben angezeigt).
PiGallery2 ist read-only: vorhandene Dateien werden nie verandert.
Host-Ordner einbinden (auf dem Proxmox-Host, CT vorher stoppen):
  pct stop <CTID>
  pct set <CTID> -mp0 /pfad/zu/fotos,mp=/var/lib/pigallery2/images
  pct start <CTID>
IMGEOF
    chown "$APP_USER:$APP_GROUP" "${DATA_DIR}/images/README.txt"
    chmod 0640 "${DATA_DIR}/images/README.txt"
  fi
}

# Node 26 LTS von nodejs.org (SHA256-geprüft, unabhängig von apt-Repos)
ensure_node() {
  local cur_major=""
  if command -v node >/dev/null 2>&1; then
    cur_major=$(node -v 2>/dev/null | sed 's/^v//' | cut -d. -f1 || true)
  fi
  if [[ "$cur_major" == "$NODE_MAJOR" ]] && command -v npm >/dev/null 2>&1; then
    log "Node $(node -v 2>/dev/null) + npm $(npm -v 2>/dev/null || echo '?') bereits vorhanden"
    return 0
  fi

  local node_arch
  case "$(dpkg --print-architecture 2>/dev/null || echo amd64)" in
    amd64|x86_64)  node_arch="x64" ;;
    arm64|aarch64) node_arch="arm64" ;;
    *) die "Nicht unterstützte Architektur: $(dpkg --print-architecture 2>/dev/null || echo '?')" ;;
  esac

  local ver
  ver=$(curl -fsSL --max-time 25 https://nodejs.org/dist/index.json 2>/dev/null \
    | jq -r --arg major "$NODE_MAJOR" \
        '[.[] | select(.version | startswith("v" + $major + ".")) | select(.lts != false)][0].version // empty' 2>/dev/null || true)
  [[ "$ver" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || ver="$NODE_FALLBACK"

  local file="node-${ver}-linux-${node_arch}.tar.xz"
  log "Installiere Node ${ver} (${node_arch}) von nodejs.org"
  local tmp
  tmp=$(mktemp -d /tmp/node-install.XXXXXX)
  if ! curl -fsSL --retry 3 --max-time 300 -o "${tmp}/${file}" "https://nodejs.org/dist/${ver}/${file}"; then
    rm -rf "$tmp"; die "Node-Tarball nicht ladbar: ${file}"
  fi
  if ! curl -fsSL --retry 3 --max-time 60 -o "${tmp}/SHASUMS256.txt" "https://nodejs.org/dist/${ver}/SHASUMS256.txt"; then
    rm -rf "$tmp"; die "SHASUMS256.txt nicht ladbar"
  fi
  if ! ( cd "$tmp" && grep -E "[[:space:]]${file}\$" SHASUMS256.txt | sha256sum -c - >/dev/null 2>&1 ); then
    rm -rf "$tmp"; die "SHA256-Prüfung für ${file} fehlgeschlagen"
  fi
  install -d -m 0755 "$NODE_DIR"
  if ! tar -xJf "${tmp}/${file}" -C "$NODE_DIR" --strip-components=1; then
    rm -rf "$tmp"; die "Node-Tarball konnte nicht entpackt werden (xz-utils?)"
  fi
  rm -rf "$tmp"
  chown -R root:root "$NODE_DIR"
  ln -sf "${NODE_DIR}/bin/node" /usr/local/bin/node
  ln -sf "${NODE_DIR}/bin/npm"  /usr/local/bin/npm
  ln -sf "${NODE_DIR}/bin/npx"  /usr/local/bin/npx
  command -v node >/dev/null 2>&1 || die "node nach Installation nicht im PATH"
  command -v npm  >/dev/null 2>&1 || die "npm nach Installation nicht im PATH"
  local got_major
  got_major=$(node -v | sed 's/^v//' | cut -d. -f1)
  [[ "$got_major" == "$NODE_MAJOR" ]] || die "Node-Version falsch: $(node -v), erwartet ${NODE_MAJOR}.x"
  log "Node $(node -v) + npm $(npm -v 2>/dev/null || echo '?') installiert"
}

install_app() {
  local url="https://github.com/bpatrik/pigallery2/releases/download/${VERSION}/pigallery2-release.zip"
  log "Lade PiGallery2 ${VERSION}: ${url}"
  local tmp
  tmp=$(mktemp -d /tmp/pg2-install.XXXXXX)
  if ! curl -fsSL --retry 3 --max-time 600 -o "${tmp}/pigallery2-release.zip" "$url"; then
    rm -rf "$tmp"; die "Release-ZIP nicht ladbar (Version ${VERSION} existiert?)"
  fi
  if ! unzip -tq "${tmp}/pigallery2-release.zip" >/dev/null 2>&1; then
    rm -rf "$tmp"; die "Release-ZIP ist defekt"
  fi
  log "Entpacke nach ${APP_DIR}"
  install -d -m 0755 "$APP_DIR"
  # Update: alte App-Dateien entfernen; node_modules behalten (npm ci räumt selbst auf)
  if [[ -d "${APP_DIR}" && -f "${APP_DIR}/package.json" ]]; then
    find "$APP_DIR" -mindepth 1 -maxdepth 1 ! -name node_modules -exec rm -rf {} +
  fi
  unzip -qo "${tmp}/pigallery2-release.zip" -d "$APP_DIR" || { rm -rf "$tmp"; die "Entpacken fehlgeschlagen"; }
  rm -rf "$tmp"
  [[ -f "${APP_DIR}/package.json" && -f "${APP_DIR}/src/backend/index.js" ]] \
    || die "Release-ZIP unvollständig (package.json oder src/backend/index.js fehlt)"

  log "Installiere Produktions-Abhängigkeiten (npm ci --omit=dev)"
  if ! ( cd "$APP_DIR" && npm ci --omit=dev --no-audit --no-fund ); then
    log "npm ci fehlgeschlagen – installiere Build-Toolchain (python3/make/g++) und versuche es erneut"
    apt_install python3 make g++
    if ! ( cd "$APP_DIR" && npm ci --omit=dev --no-audit --no-fund ); then
      log "npm ci erneut fehlgeschlagen – versuche npm install --omit=dev"
      ( cd "$APP_DIR" && npm install --omit=dev --no-audit --no-fund ) \
        || die "npm-Abhängigkeiten konnten nicht installiert werden"
    fi
  fi

  chown -R root:root "$APP_DIR"
  chmod -R u=rwX,go=rX "$APP_DIR"
  rm -rf /root/.npm /tmp/npm-* 2>/dev/null || true
  printf '%s\n' "$VERSION" > "${APP_DIR}/.pg2-version"
  chmod 0644 "${APP_DIR}/.pg2-version"
}

seed_config() {
  if [[ -f "$CONFIG_FILE" ]]; then
    log "config.json vorhanden – bleibt erhalten"
    return 0
  fi
  if [[ "$MODE" == "update" ]]; then
    die "config.json fehlt bei Update – bitte neu installieren (--force) oder Konfiguration prüfen"
  fi
  if [[ ! "$ADMIN_PASSWORD" =~ ^[A-Za-z0-9._@-]{8,}$ ]]; then
    die "Admin-Passwort ungültig (min. 8 Zeichen, nur A-Za-z0-9._@-)"
  fi
  log "Lege config.json mit Admin-Benutzer 'admin' und Datenpfaden an"
  cat > "${CONFIG_FILE}.tmp" <<CFG
{
  "Server": {
    "port": ${PORT},
    "host": "0.0.0.0"
  },
  "Media": {
    "folder": "${DATA_DIR}/images",
    "tempFolder": "${DATA_DIR}/tmp"
  },
  "Database": {
    "dbFolder": "${DATA_DIR}/db"
  },
  "Extensions": {
    "folder": "${DATA_DIR}/extensions"
  },
  "Users": {
    "enforcedUsers": [
      {
        "name": "admin",
        "password": "${ADMIN_PASSWORD}",
        "role": "Admin"
      }
    ]
  }
}
CFG
  chown "$APP_USER:$APP_GROUP" "${CONFIG_FILE}.tmp"
  chmod 0600 "${CONFIG_FILE}.tmp"
  mv "${CONFIG_FILE}.tmp" "$CONFIG_FILE"
}

write_admin_file() {
  if [[ "$MODE" == "install" && -n "$ADMIN_PASSWORD" ]]; then
    cat > "$ADMIN_FILE" <<ADM
username=admin
password=${ADMIN_PASSWORD}
url=http://<CT-IP>:${PORT}
ADM
    chmod 0600 "$ADMIN_FILE"
  fi
}

setup_service() {
  log "Schreibe systemd-Unit ${SERVICE_NAME}.service"
  install -d -m 0755 /etc/systemd/system
  cat > "$UNIT_FILE" <<'UNITEOF'
[Unit]
Description=PiGallery2 - self-hosted photo gallery
Documentation=https://bpatrik.github.io/pigallery2/
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
User=pigallery2
Group=pigallery2
WorkingDirectory=/opt/pigallery2
Environment=NODE_ENV=production
# Nur Defaults: Werte aus /var/lib/pigallery2/config/config.json (Settings-UI) gewinnen.
Environment=default-Server-port=8080
Environment=default-Server-host=0.0.0.0
Environment=default-Database-dbFolder=/var/lib/pigallery2/db
Environment=default-Media-folder=/var/lib/pigallery2/images
Environment=default-Media-tempFolder=/var/lib/pigallery2/tmp
Environment=default-Extensions-folder=/var/lib/pigallery2/extensions
ExecStart=/usr/local/bin/node --expose-gc /opt/pigallery2/src/backend/index.js --config-path=/var/lib/pigallery2/config/config.json --config-save-if-not-exist
Restart=always
RestartSec=3
TimeoutStopSec=20

# Hardening: App liest nur aus /opt/pigallery2, schreibt nur in /var/lib/pigallery2
NoNewPrivileges=true
PrivateTmp=true
ProtectSystem=strict
ProtectHome=true
ReadWritePaths=/var/lib/pigallery2
ProtectKernelTunables=true
ProtectControlGroups=true
RestrictSUIDSGID=true
LimitNOFILE=65536

[Install]
WantedBy=multi-user.target
UNITEOF

  if [[ "$PORT" != "8080" ]]; then
    install -d -m 0755 "/etc/systemd/system/${SERVICE_NAME}.service.d"
    cat > "/etc/systemd/system/${SERVICE_NAME}.service.d/10-port.conf" <<DROPIN
[Service]
Environment=default-Server-port=${PORT}
DROPIN
  fi

  systemctl daemon-reload
  systemctl enable "$SERVICE_NAME" >/dev/null 2>&1 || true
  systemctl restart "$SERVICE_NAME"
}

wait_http() {
  local i code="000"
  for (( i = 1; i <= 60; i++ )); do
    code=$(curl -s -o /dev/null --max-time 5 -w '%{http_code}' "http://127.0.0.1:${PORT}/heartbeat" 2>/dev/null || true)
    if [[ "$code" == "200" ]]; then
      log "Web-UI antwortet (HTTP 200, /heartbeat)"
      return 0
    fi
    sleep 2
  done
  echo "--- systemctl status ---" >&2
  systemctl status "$SERVICE_NAME" --no-pager -l >&2 || true
  echo "--- journalctl -u ${SERVICE_NAME} (letzte 80 Zeilen) ---" >&2
  journalctl -u "$SERVICE_NAME" -n 80 --no-pager >&2 || true
  echo "--- ss -ltnp ---" >&2
  ss -ltnp 2>/dev/null >&2 || true
  die "Web-UI antwortet nicht auf Port ${PORT} (letzter HTTP-Code: ${code})"
}

verify_admin_login() {
  [[ "$MODE" == "install" ]] || return 0
  local body code
  body=$(printf '{"loginCredential":{"username":"admin","password":"%s"}}' "$ADMIN_PASSWORD")
  code=$(curl -s -o /dev/null --max-time 10 -w '%{http_code}' \
    -X POST -H 'Content-Type: application/json' -d "$body" \
    "http://127.0.0.1:${PORT}/pgapi/user/login" 2>/dev/null || true)
  [[ "$code" == "200" ]] || die "Admin-Login-Test fehlgeschlagen (HTTP ${code}) – config.json/Users.enforcedUsers prüfen"
  log "Admin-Login 'admin' verifiziert (HTTP 200)"
}

main() {
  log "PiGallery2 ${VERSION} – Modus ${MODE}, Port ${PORT}"
  apt_install ca-certificates curl xz-utils unzip ffmpeg jq
  ensure_user
  ensure_dirs
  ensure_node
  install_app
  seed_config
  write_admin_file
  setup_service
  wait_http
  verify_admin_login
  log "Fertig: PiGallery2 ${VERSION} läuft auf Port ${PORT}"
}

main "$@"
INNEREOF
}

run_inner() {
  local mode=$1 admin_pw=${2:-}
  CURRENT_STAGE="App-Installation (${mode})"
  fetch_release_version
  write_inner_script
  pct push "$CTID" "$TMP_DIR/pigallery2-inner.sh" /root/pigallery2-inner.sh
  msg_info "Starte In-Container-Setup (Node 26 + PiGallery2 ${REF_VERSION}); das dauert einige Minuten ..."
  pct exec "$CTID" -- env \
    PG2_MODE="$mode" \
    PG2_PORT="$APP_PORT" \
    PG2_VERSION="$REF_VERSION" \
    PG2_ADMIN_PASSWORD="$admin_pw" \
    bash -c 'set -o pipefail; bash /root/pigallery2-inner.sh 2>&1 | tee /var/log/pigallery2-setup.log'
}

verify_installation() {
  CURRENT_STAGE="Verifikation"
  local i code="" active=0 root_code=""

  for (( i = 1; i <= 30; i++ )); do
    if pct exec "$CTID" -- systemctl is-active --quiet "$SERVICE_NAME" 2>/dev/null; then
      active=1
      break
    fi
    sleep 2
  done
  if (( active )); then
    msg_ok "Service ${SERVICE_NAME} ist aktiv"
  else
    msg_err "Service ${SERVICE_NAME} ist NICHT aktiv"
    pct exec "$CTID" -- systemctl status "$SERVICE_NAME" --no-pager -l || true
    pct exec "$CTID" -- journalctl -u "$SERVICE_NAME" -n 80 --no-pager || true
    exit 1
  fi

  for (( i = 1; i <= 30; i++ )); do
    code=$(curl -s -o /dev/null --max-time 5 -w '%{http_code}' "http://${CT_IP}:${APP_PORT}${HEALTH_PATH}" 2>/dev/null || true)
    if [[ "$code" == "200" ]]; then
      break
    fi
    sleep 2
  done
  if [[ "$code" == "200" ]]; then
    msg_ok "HTTP-Check vom Host: http://${CT_IP}:${APP_PORT}${HEALTH_PATH} -> 200"
  else
    msg_err "HTTP-Check fehlgeschlagen: http://${CT_IP}:${APP_PORT}${HEALTH_PATH} -> ${code:-000}"
    pct exec "$CTID" -- journalctl -u "$SERVICE_NAME" -n 80 --no-pager || true
    pct exec "$CTID" -- ss -ltnp || true
    exit 1
  fi

  root_code=$(curl -s -L -o /dev/null --max-time 10 -w '%{http_code}' "http://${CT_IP}:${APP_PORT}/" 2>/dev/null || true)
  if [[ "$root_code" =~ ^(200|302|307)$ ]]; then
    msg_ok "Web-UI erreichbar (HTTP ${root_code} auf http://${CT_IP}:${APP_PORT}/)"
  else
    msg_err "Web-UI antwortet nicht korrekt (HTTP ${root_code:-000} auf /)"
    exit 1
  fi
}

get_admin_password() {
  local line
  line=$(pct exec "$CTID" -- cat /root/pigallery2-admin-password.txt 2>/dev/null | sed -n 's/^password=//p' | sed -n '1p' || true)
  printf '%s\n' "$line"
}

print_summary() {
  local ct_ip="${CT_IP:-}"
  if [[ -z "$ct_ip" ]]; then
    ct_ip=$(get_ct_ip "$CTID" || true)
  fi
  [[ -n "$ct_ip" ]] || ct_ip="<CT-IP>"

  local admin_pw="${ADMIN_PASSWORD:-}"
  if [[ -z "$admin_pw" ]]; then
    admin_pw=$(get_admin_password || true)
  fi

  local rootfs storage_info disk_info version
  rootfs=$(pct config "$CTID" 2>/dev/null | LC_ALL=C awk -F': ' '/^rootfs:/ {print $2; exit}' || true)
  storage_info="${STORAGE:-}"
  if [[ -z "$storage_info" && -n "$rootfs" ]]; then
    storage_info="${rootfs%%:*}"
  fi
  disk_info=$(printf '%s\n' "$rootfs" | sed -n 's/.*size=\([^,]*\).*/\1/p')
  [[ -n "$disk_info" ]] || disk_info="${DISK}G"
  version=$(pct exec "$CTID" -- cat "${INSTALL_DIR}/.pg2-version" 2>/dev/null | sed -n '1p' || true)
  [[ -n "$version" ]] || version="${REF_VERSION:-$FALLBACK_VERSION}"

  printf '\n'
  msg_ok "PiGallery2 ist bereit!"
  printf '  URL        : %shttp://%s:%s%s\n' "$GN" "$ct_ip" "$APP_PORT" "$CL"
  printf '  Login      : admin / %s\n' "${admin_pw:-<siehe /root/pigallery2-admin-password.txt>}"
  printf '  CTID       : %s (%s)\n' "$CTID" "$CT_NAME"
  printf '  Version    : PiGallery2 %s\n' "$version"
  printf '  Ressourcen : %s vCPU, %s MB RAM, %s Disk' "$CPU" "$RAM" "$disk_info"
  [[ -n "$storage_info" ]] && printf ' (%s)' "$storage_info"
  printf '\n'
  printf '  Admin-Datei: pct exec %s -- cat /root/pigallery2-admin-password.txt\n' "$CTID"
  if [[ -n "$CT_PASSWORD" ]]; then
    printf '  Root-PW    : %s (einmalig – danach ändern!)\n' "$CT_PASSWORD"
  fi
  printf '  Fotos      : %s/images im CT (leer)\n' "$DATA_DIR"
  printf '               Host-Ordner: pct stop %s && pct set %s -mp0 /pfad/zu/fotos,mp=%s/images && pct start %s\n' \
    "$CTID" "$CTID" "$DATA_DIR" "$CTID"
  printf '  Update     : CTID=%s %s -- --update\n' "$CTID" "$ONE_LINER"
  printf '  Status     : CTID=%s %s -- --status\n' "$CTID" "$ONE_LINER"
  printf '  Entfernen  : CTID=%s %s -- --uninstall --yes\n' "$CTID" "$ONE_LINER"
  printf '  Konsole    : pct enter %s\n' "$CTID"
  printf '  Service-Log: pct exec %s -- journalctl -u %s -f\n' "$CTID" "$SERVICE_NAME"
  printf '\n'
  msg_warn "Admin-Passwort nach dem ersten Login in den Einstellungen ändern."
  msg_warn "PiGallery2 drosselt Logins nicht – nicht direkt ins Internet; Reverse-Proxy mit Rate-Limit davor."
  msg_warn "Fotos/Config/DB liegen in ${DATA_DIR} – pct destroy löscht sie. Backups per vzdump."
}

# ── Install ─────────────────────────────────────────────────────────────────
do_install() {
  CURRENT_STAGE="Installation"
  local existing="" h cfg

  if [[ -n "$CTID" ]]; then
    validate_ctid "$CTID" || exit 1
    if pct status "$CTID" &>/dev/null; then
      cfg=$(pct config "$CTID" 2>/dev/null || true)
      h=$(printf '%s\n' "$cfg" | LC_ALL=C awk -F': ' '/^hostname:/ {print $2; exit}')
      if [[ "$h" != "$CT_NAME" ]]; then
        msg_err "CTID ${CTID} ist bereits belegt (Hostname: ${h:-unbekannt}). Andere ID wählen oder ohne --id für Update."
        exit 1
      fi
      existing="$CTID"
    elif qm status "$CTID" &>/dev/null; then
      msg_err "ID ${CTID} ist bereits von einer VM belegt."
      exit 1
    fi
  else
    existing=$(find_ct_id_by_hostname || true)
    if [[ -n "$existing" ]]; then
      CTID="$existing"
    else
      CTID=$(next_free_id)
      msg_info "Nächste freie CT-ID: ${CTID}"
    fi
  fi

  if [[ -n "$existing" ]]; then
    msg_warn "Container ${CTID} (${CT_NAME}) existiert bereits."
    if (( FORCE )); then
      msg_warn "--force: Container ${CTID} wird gelöscht und neu angelegt."
      stop_container || true
      pct destroy "$CTID" --purge
    else
      if ask_yes_no "Update von PiGallery2 in ${CTID} durchführen (Daten bleiben erhalten)?" y; then
        do_update
        exit 0
      fi
      msg_info "Abgebrochen – kein Update gewünscht."
      exit 0
    fi
  fi

  # Interaktive Abfragen (Defaults in Klammern).
  if (( ! NON_INTERACTIVE )); then
    local input
    ask "Container-ID" "$CTID" input
    while ! validate_ctid "$input"; do
      ask "Container-ID" "$CTID" input
    done
    CTID="$input"
    if pct status "$CTID" &>/dev/null || qm status "$CTID" &>/dev/null; then
      msg_err "ID ${CTID} ist belegt."
      exit 1
    fi
    ask "CPU-Kerne" "$CPU" CPU
    ask "RAM in MB" "$RAM" RAM
    ask "Disk in GB" "$DISK" DISK
    if ask_yes_no "Unprivileged Container (empfohlen)?" y; then
      UNPRIV=1
    else
      UNPRIV=0
      msg_warn "Privileged Container: mehr Rechte im Host-Kernel. Nur wenn die App es zwingend braucht."
    fi
    ask "Statische IP (CIDR, leer = DHCP)" "$STATIC_IP" STATIC_IP
    if [[ -n "$STATIC_IP" ]]; then
      ask "Gateway" "$GATEWAY" GATEWAY
    fi
    ask "Root-Passwort für den Container (leer = generieren)" "$CT_PASSWORD" CT_PASSWORD
    ask "Admin-Passwort für PiGallery2 (leer = generieren)" "$ADMIN_PASSWORD" ADMIN_PASSWORD
  fi

  validate_inputs
  [[ -n "$CT_PASSWORD" ]] || CT_PASSWORD=$(gen_password)
  [[ -n "$CT_PASSWORD" ]] || CT_PASSWORD="pigallery2-$(date +%s)"
  [[ -n "$ADMIN_PASSWORD" ]] || ADMIN_PASSWORD=$(gen_password)
  validate_admin_password "$ADMIN_PASSWORD" || exit 1

  # ID-Kollision erneut prüfen (interaktive Eingabe kann neue ID gesetzt haben)
  validate_ctid "$CTID" || exit 1
  if pct status "$CTID" &>/dev/null || qm status "$CTID" &>/dev/null; then
    msg_err "ID ${CTID} ist bereits belegt (CT oder VM)."
    exit 1
  fi

  select_storage
  select_template
  create_container
  wait_for_container
  verify_ct_dns "$CTID"
  run_inner "install" "$ADMIN_PASSWORD"
  verify_installation
  print_summary
}

# ── Update ──────────────────────────────────────────────────────────────────
do_update() {
  CURRENT_STAGE="Update"
  # Beim Update bleibt das bestehende Admin-Passwort erhalten – weder ein
  # generiertes noch per Env übergebenes Passwort verwenden/ausgeben.
  ADMIN_PASSWORD=""
  resolve_existing_ctid
  pct status "$CTID" &>/dev/null || { msg_err "Container ${CTID} existiert nicht."; exit 1; }
  validate_inputs
  ensure_ct_running "$CTID"
  CT_IP=""
  wait_for_container
  msg_info "Aktualisiere PiGallery2 in CT ${CTID} – config.json, DB, Fotos, tmp und extensions bleiben erhalten"
  run_inner "update" ""
  verify_installation
  print_summary
}

# ── Status ──────────────────────────────────────────────────────────────────
do_status() {
  CURRENT_STAGE="Status"
  resolve_existing_ctid
  pct status "$CTID" &>/dev/null || { msg_err "Container ${CTID} existiert nicht."; exit 1; }
  local state="stopped" ip="" svc="inactive" http_code="000" version=""
  container_running && state="running"
  if [[ "$state" == "running" ]]; then
    pct exec "$CTID" -- systemctl is-active --quiet "$SERVICE_NAME" 2>/dev/null && svc="active" || true
    ip=$(get_ct_ip "$CTID" || true)
    if [[ -n "$ip" ]]; then
      http_code=$(curl -s -o /dev/null --max-time 10 -w '%{http_code}' \
        "http://${ip}:${APP_PORT}${HEALTH_PATH}" 2>/dev/null || true)
      [[ -n "$http_code" ]] || http_code="000"
    fi
    version=$(pct exec "$CTID" -- cat "${INSTALL_DIR}/.pg2-version" 2>/dev/null | sed -n '1p' || true)
  fi
  printf '  Container : %s (%s)\n' "$CTID" "$CT_NAME"
  printf '  Zustand   : %s\n' "$state"
  printf '  Service   : %s (%s)\n' "$svc" "$SERVICE_NAME"
  printf '  IP        : %s\n' "${ip:-<keine>}"
  printf '  Version   : %s\n' "${version:-<unbekannt>}"
  printf '  HTTP      : %s -> http://%s:%s%s\n' "$http_code" "${ip:-<ip>}" "$APP_PORT" "$HEALTH_PATH"
  if [[ "$state" == "running" && "$svc" == "active" && "$http_code" == "200" ]]; then
    exit 0
  fi
  exit 1
}

# ── Uninstall ───────────────────────────────────────────────────────────────
do_uninstall() {
  CURRENT_STAGE="Uninstall"
  resolve_existing_ctid
  pct status "$CTID" &>/dev/null || { msg_err "Container ${CTID} existiert nicht."; exit 1; }
  if (( ! ASSUME_YES )); then
    if (( NON_INTERACTIVE )); then
      msg_err "Uninstall im non-interactive Modus benötigt --yes."
      exit 1
    fi
    if ! ask_yes_no "Container ${CTID} (${APP_NAME}) inkl. Daten wirklich löschen?" n; then
      msg_info "Abgebrochen."
      exit 0
    fi
  fi
  stop_container || true
  pct destroy "$CTID" --purge
  msg_ok "Container ${CTID} (${APP_NAME}) entfernt."
}

# ── Hauptablauf ─────────────────────────────────────────────────────────────
main() {
  parse_args "$@"
  require_root
  setup_logging

  case "$ACTION" in
    status)    do_status; exit 0 ;;
    uninstall) do_uninstall; exit 0 ;;
    update)    do_update; exit 0 ;;
  esac
  do_install
}

main "$@"
