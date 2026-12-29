#!/usr/bin/env bash
# =============================================================================
#  PiGallery2-Proxmox – Mock-Harness
#  Testet install/pigallery2.sh End-to-End gegen eine gemockte Proxmox-Umgebung:
#   - Host-Script mit pct/pveam/pvesm/pvesh/qm/curl-Mocks
#   - Inner-Script läuft ECHT in einer Fake-Root ($MK), pct exec/push-Mocks
#     leiten in die Inner-Fakebin um (apt-get, npm, node, systemctl, ...)
#  Aufruf: bash harness/run.sh [-v]     (Exit 0 = alle Cases grün)
# =============================================================================
set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd "$HERE/.." && pwd)"
SCRIPT="$REPO/install/pigallery2.sh"
UNIT_SRC="$REPO/deploy/pigallery2.service"
[[ -f "$SCRIPT" ]] || { echo "✘ Installer nicht gefunden: $SCRIPT"; exit 1; }

MK=$(mktemp -d /tmp/pigallery2-harness.XXXXXX)
KEEP="${HARNESS_KEEP:-0}"
trap 'if [[ "$KEEP" == "1" ]]; then echo "(Behalten: $MK)"; else rm -rf "$MK"; fi' EXIT
HS="$MK/state"
HOSTBIN="$MK/bin-host"
INNERBIN="$MK/bin-inner"
CASES="$MK/cases"
mkdir -p "$HS" "$HOSTBIN" "$INNERBIN" "$CASES" "$MK/etc/systemd/system" "$MK/root" "$MK/var/log" "$MK/tmp" "$MK/usr/local/bin" "$MK/opt"
CT_IP="10.120.5.42"
PASSED=0; FAILED=0; CUR_NAME=""; CUR_DIR=""

pass() { PASSED=$((PASSED+1)); echo "  ✔ $CUR_NAME – $1"; }
fail() { FAILED=$((FAILED+1)); echo "  ✘ $CUR_NAME – $1"; [[ -n "${2:-}" ]] && echo "      ↳ $2"; }

t() { CUR_NAME="$1"; CUR_DIR=$(mktemp -d "$CASES/case.XXXXXX"); }
assert_exit() {
  local want="$1" got="$2"
  if [[ "$got" == "$want" ]]; then pass "exit=$got (erwartet $want)"; else fail "exit=$got, erwartet $want"; fi
}
assert_out() { if grep -qF -- "$1" "$CUR_DIR/out.log" 2>/dev/null; then pass "Ausgabe enthält: $1"; else fail "Ausgabe enthält NICHT: $1"; fi; }
assert_no_out() { if grep -qF -- "$1" "$CUR_DIR/out.log" 2>/dev/null; then fail "Ausgabe enthält (sollte nicht): $1"; else pass "Ausgabe enthält nicht: $1"; fi; }
assert_file() { if [[ -f "$1" ]]; then pass "Datei: $1"; else fail "Datei fehlt: $1"; fi; }
assert_no_file() { if [[ ! -e "$1" ]]; then pass "Datei fehlt wie erwartet: $1"; else fail "Datei existiert (sollte nicht): $1"; fi; }
assert_fcontains() { if [[ -f "$1" ]] && grep -qF -- "$2" "$1"; then pass "$(basename "$1") enthält: $2"; else fail "$(basename "$1") enthält NICHT: $2"; fi; }
assert_no_fcontains() { if [[ -f "$1" ]] && grep -qF -- "$2" "$1"; then fail "$(basename "$1") enthält (sollte nicht): $2"; else pass "$(basename "$1") enthält nicht: $2"; fi; }
assert_calls() { local want="$1" needle="$2" got; got=$(grep -cF -- "$needle" "$HS/calls.log" 2>/dev/null || true); if [[ "$got" -ge "$want" ]]; then pass "Calls ≥$want: $needle (ist $got)"; else fail "Calls <$want: $needle (ist $got)"; fi; }
assert_not_calls() { local needle="$1" got; got=$(grep -cF -- "$needle" "$HS/calls.log" 2>/dev/null || true); if [[ "$got" -eq 0 ]]; then pass "Keine Calls: $needle"; else fail "Calls gefunden ($got): $needle"; fi; }

realbin() { env -i /bin/sh -c "command -v $1" || { echo "✘ real binary fehlt: $1"; exit 1; }; }
link_real() {
  local dest="$1"; shift
  local b
  for b in "$@"; do ln -sf "$(realbin "$b")" "$dest/$b"; done
}

# ── Host-Fakebin ─────────────────────────────────────────────────────────────
link_real "$HOSTBIN" bash sh env awk sed grep cut head tail tr seq cat mv cp rm mkdir chmod \
  dirname basename sort uniq readlink date printf ls touch stat id hostname tee openssl wc ln \
  mktemp find sleep true false
ln -sf "$MK/mock-curl"   "$HOSTBIN/curl"
ln -sf "$MK/mock-pct"    "$HOSTBIN/pct"
ln -sf "$MK/mock-pveam"  "$HOSTBIN/pveam"
ln -sf "$MK/mock-pvesm"  "$HOSTBIN/pvesm"
ln -sf "$MK/mock-pvesh"  "$HOSTBIN/pvesh"
ln -sf "$MK/mock-qm"     "$HOSTBIN/qm"
ln -sf "$MK/mock-uname"  "$HOSTBIN/uname"
ln -sf "$MK/mock-sleep"  "$HOSTBIN/sleep"

# ── Inner-Fakebin ────────────────────────────────────────────────────────────
link_real "$INNERBIN" bash sh env awk sed grep cut head tail tr seq cat mv cp rm mkdir chmod \
  dirname basename sort uniq printf ls touch readlink stat uname tee openssl wc ln base64 \
  mktemp tar xz dpkg find true false
ln -sf "$MK/mock-aptget"    "$INNERBIN/apt-get"
ln -sf "$MK/mock-systemctl" "$INNERBIN/systemctl"
ln -sf "$MK/mock-hostname"  "$INNERBIN/hostname"
ln -sf "$MK/mock-getent"    "$INNERBIN/getent"
ln -sf "$MK/mock-id"        "$INNERBIN/id"
ln -sf "$MK/mock-groupadd"  "$INNERBIN/groupadd"
ln -sf "$MK/mock-useradd"   "$INNERBIN/useradd"
ln -sf "$MK/mock-install"   "$INNERBIN/install"
ln -sf "$MK/mock-chown"     "$INNERBIN/chown"
ln -sf "$MK/mock-curl"      "$INNERBIN/curl"
ln -sf "$MK/mock-dpkg"      "$INNERBIN/dpkg"
ln -sf "$MK/mock-unzip"     "$INNERBIN/unzip"
ln -sf "$MK/mock-sha256sum" "$INNERBIN/sha256sum"
ln -sf "$MK/mock-tar"       "$INNERBIN/tar"
ln -sf "$MK/mock-journalctl" "$INNERBIN/journalctl"
ln -sf "$MK/mock-ss"        "$INNERBIN/ss"
ln -sf "$MK/mock-sleep"     "$INNERBIN/sleep"
ln -sf "$(realbin jq)"      "$INNERBIN/jq"

# ══════════════════════════ Mock-Binaries ════════════════════════════════════
cat > "$MK/mock-sleep" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF
cat > "$MK/mock-uname" <<'EOF'
#!/usr/bin/env bash
cat "${HARNESS_STATE:?}/host_arch" 2>/dev/null || echo "x86_64"
EOF

cat > "$MK/mock-pct" <<'EOF'
#!/usr/bin/env bash
set -u
HS="${HARNESS_STATE:?HARNESS_STATE fehlt}"
MK="$(dirname "$HS")"
echo "pct $*" >> "$HS/calls.log"
cmd="${1:-}"; shift || true
id="${1:-}"
shift || true
case "$cmd" in
  list)
    printf 'VMID       Status     Lock Name\n'
    [[ -s "$HS/ct_list" ]] && cat "$HS/ct_list"
    exit 0 ;;
  status)
    f="$HS/ct_${id}.status"
    [[ -f "$f" ]] || { echo "Configuration file 'nodes/pve/lxc/${id}.conf' does not exist" >&2; exit 2; }
    echo "status: $(cat "$f")"; exit 0 ;;
  config)
    [[ -f "$HS/ct_${id}.config" ]] || { echo "Configuration file does not exist" >&2; exit 1; }
    cat "$HS/ct_${id}.config"; exit 0 ;;
  create)
    [[ -n "$id" ]] || { echo "mock: pct create ohne ID" >&2; exit 1; }
    tmpl="${1:-}"; shift || true
    tmpl_base="${tmpl##*/}"
    if [[ ! -f "$HS/templates/$tmpl_base" ]]; then
      echo "mock: Template $tmpl nicht vorhanden" >&2; exit 2
    fi
    if [[ -f "$HS/create_fail" ]]; then echo "mock: create fehlgeschlagen" >&2; exit 255; fi
    { echo "TEMPLATE=$tmpl"; echo "ARGS=$*"; } > "$HS/ct_${id}.create"
    hostname="ct-$id"; rootfs="local-lvm:8"; unpriv="1"; net0=""
    prev=""
    for a in "$@"; do
      case "$prev" in
        --hostname) hostname="$a" ;;
        --rootfs) rootfs="$a" ;;
        --unprivileged) unpriv="$a" ;;
        --net0) net0="$a" ;;
      esac
      prev="$a"
    done
    storage="${rootfs%%:*}"; size="${rootfs##*:}"
    {
      echo "hostname: $hostname"
      echo "onboot: 1"
      echo "unprivileged: $unpriv"
      echo "rootfs: ${storage}:vm-${id}-disk-0,size=${size}G"
      echo "net0: $net0"
    } > "$HS/ct_${id}.config"
    if [[ -f "$HS/create_spawn_fail" ]]; then
      echo "sync_wait: 34 An error occurred in another process (expected sequence number 7)" >&2
      echo '__lxc_start: 2127 Failed to spawn container "'"$id"'"' >&2
      echo "$id stopped $hostname" >> "$HS/ct_list"
      echo "stopped" > "$HS/ct_${id}.status"
      echo "$hostname" > "$HS/ct_${id}.hostname"
      exit 0
    fi
    echo "$id running $hostname" >> "$HS/ct_list"
    echo "running" > "$HS/ct_${id}.status"
    echo "$hostname" > "$HS/ct_${id}.hostname"
    exit 0 ;;
  start)
    [[ -f "$HS/ct_${id}.status" ]] || { echo "mock: CT $id unbekannt" >&2; exit 2; }
    if [[ -f "$HS/create_spawn_fail" ]]; then
      echo "sync_wait: 34 An error occurred in another process" >&2
      echo '__lxc_start: 2127 Failed to spawn container "'"$id"'"' >&2
      exit 1
    fi
    echo "running" > "$HS/ct_${id}.status"
    h=$(cat "$HS/ct_${id}.hostname" 2>/dev/null || echo "ct-$id")
    awk -v i="$id" -v h="$h" 'BEGIN{FS=OFS=" "} $1==i {$2="running"; $NF=h} {print}' "$HS/ct_list" > "$HS/ct_list.tmp" && mv "$HS/ct_list.tmp" "$HS/ct_list"
    exit 0 ;;
  stop)
    [[ -f "$HS/ct_${id}.status" ]] || { echo "mock: CT $id unbekannt" >&2; exit 2; }
    echo "stopped" > "$HS/ct_${id}.status"
    h=$(cat "$HS/ct_${id}.hostname" 2>/dev/null || echo "ct-$id")
    awk -v i="$id" -v h="$h" 'BEGIN{FS=OFS=" "} $1==i {$2="stopped"; $NF=h} {print}' "$HS/ct_list" > "$HS/ct_list.tmp" && mv "$HS/ct_list.tmp" "$HS/ct_list"
    exit 0 ;;
  destroy)
    grep -v "^$id " "$HS/ct_list" > "$HS/ct_list.tmp" 2>/dev/null || true
    mv "$HS/ct_list.tmp" "$HS/ct_list"
    rm -f "$HS/ct_${id}".status "$HS/ct_${id}".create "$HS/ct_${id}".hostname "$HS/ct_${id}".config
    # CT-Dateisystem ist mit dem Container weg (simulierter Fake-Root)
    rm -rf "$MK/opt/pigallery2" "$MK/opt/node" "$MK/var/lib/pigallery2" \
      "$MK/etc/systemd/system/pigallery2.service" "$MK/etc/systemd/system/pigallery2.service.d" \
      "$MK/root/pigallery2-admin-password.txt"
    exit 0 ;;
  set)
    exit 0 ;;
  push)
    src="$1"; dst="$2"
    mkdir -p "$MK$(dirname "$dst")"
    sed -e "s|/tmp/|$MK/tmp/|g" \
        -e "s|/etc/systemd/system|$MK/etc/systemd/system|g" \
        -e "s|/etc/dhcp|$MK/etc/dhcp|g" \
        -e "s|/etc/resolv.conf|$MK/etc/resolv.conf|g" \
        -e "s|/usr/local/bin|$MK/usr/local/bin|g" \
        -e "s|/opt/node|$MK/opt/node|g" \
        -e "s|/opt/pigallery2|$MK/opt/pigallery2|g" \
        -e "s|/var/lib/pigallery2|$MK/var/lib/pigallery2|g" \
        -e "s|/var/log/|$MK/var/log/|g" \
        -e "s|/root/|$MK/root/|g" \
        "$src" > "$MK$dst"
    exit 0 ;;
  exec)
    [[ "${1:-}" == "--" ]] && shift
    envs=()
    if [[ "${1:-}" == "env" ]]; then
      shift
      while [[ "${1:-}" == *=* && "${1:-}" != -* ]]; do envs+=("$1"); shift; done
    fi
    if [[ ! -f "$HS/ct_${id}.status" || "$(cat "$HS/ct_${id}.status" 2>/dev/null)" != "running" ]]; then
      echo "mock: CT $id läuft nicht" >&2
      echo "pct exec $id (ABGELEHNT – CT gestoppt)" >> "$HS/calls.log"
      exit 255
    fi
    if [[ -f "$HS/exec_fail" ]]; then echo "mock: exec erzwingt Fehler" >&2; exit 255; fi
    INNERBIN="$MK/bin-inner"
    rewrite_path() {
      local a="$1"
      a="${a//\/root\//$MK/root/}"
      a="${a//\/var\/log\//$MK/var/log/}"
      a="${a//\/opt\/pigallery2/$MK/opt/pigallery2}"
      a="${a//\/var\/lib\/pigallery2/$MK/var/lib/pigallery2}"
      a="${a//\/etc\/systemd\/system/$MK/etc/systemd/system}"
      a="${a//\/etc\/dhcp/$MK/etc/dhcp}"
      a="${a//\/etc\/resolv.conf/$MK/etc/resolv.conf}"
      a="${a//\/usr\/local\/bin/$MK/usr/local/bin}"
      printf '%s' "$a"
    }
    newargs=()
    for a in "$@"; do newargs+=("$(rewrite_path "$a")"); done
    newenvs=()
    for a in ${envs[@]+"${envs[@]}"}; do newenvs+=("$(rewrite_path "$a")"); done
    exec env -i PATH="$INNERBIN" HARNESS_STATE="$HS" MKROOT="$MK" HOME="$MK/root" TERM=dumb LANG=C.UTF-8 \
      ${newenvs[@]+"${newenvs[@]}"} "${newargs[@]}"
    ;;
  enter|reboot|snapshot|mount|resize|rollback|move) exit 0 ;;
  *) echo "mock-pct: unbekannter Befehl $cmd" >&2; exit 1 ;;
esac
EOF

cat > "$MK/mock-pveam" <<'EOF'
#!/usr/bin/env bash
set -u
HS="${HARNESS_STATE:?}"
echo "pveam $*" >> "$HS/calls.log"
ARCH=$(cat "$HS/host_arch" 2>/dev/null || echo amd64)
case "${1:-}" in
  list)
    if [[ -f "$HS/template_downloaded" && ! -f "$HS/pveam_empty" ]]; then
      if [[ "$ARCH" == "arm64" ]]; then
        echo "local:vztmpl/debian-13-standard_13.9-1_arm64.tar.zst  123.93MB"
      else
        echo "local:vztmpl/debian-13-standard_13.6-1_amd64.tar.zst  123.93MB"
        echo "local:vztmpl/debian-13-standard_13.9-1_arm64.tar.zst  123.93MB"
      fi
    fi
    exit 0 ;;
  available)
    if [[ ! -f "$HS/pveam_empty" ]]; then
      if [[ "$ARCH" == "arm64" ]]; then
        echo "system          debian-13-standard_13.9-1_arm64.tar.zst  123.93MB"
      else
        echo "system          debian-13-standard_13.6-1_amd64.tar.zst  123.93MB"
        echo "system          debian-13-standard_13.9-1_arm64.tar.zst  123.93MB"
      fi
    fi
    exit 0 ;;
  download)
    name="${3:-}"
    [[ -n "$name" ]] || exit 1
    mkdir -p "$HS/templates"
    touch "$HS/templates/$name"
    touch "$HS/template_downloaded"
    exit 0 ;;
  update) exit 0 ;;
esac
exit 0
EOF

cat > "$MK/mock-pvesm" <<'EOF'
#!/usr/bin/env bash
echo "Name             Type     Status     Total (KiB)      Used (KiB) Available (KiB)        %"
case "${MOCK_PVESM:-host}" in
  thin)
    echo "local             dir     active        71126168        43867428        23599988   61.68%"
    echo "local-lvm     lvmthin     active       165195776        20000000       145195776   12.00%" ;;
  full)
    echo "local             dir     active        71126168        70000000         1126168   98.42%"
    echo "local-lvm     lvmthin     active       165195776       164000000         1195776   99.28%" ;;
  *)
    echo "local             dir     active        71126168        43867428        23599988   61.68%"
    echo "local-lvm     lvmthin     active       165195776       152508740        12687035   92.32%" ;;
esac
EOF

cat > "$MK/mock-pvesh" <<'EOF'
#!/usr/bin/env bash
set -u
HS="${HARNESS_STATE:?}"
if [[ "${1:-} ${2:-}" == "get /cluster/nextid" ]]; then
  printf '"%s"\n' "$(cat "$HS/nextid" 2>/dev/null || echo 200)"
fi
exit 0
EOF

cat > "$MK/mock-qm" <<'EOF'
#!/usr/bin/env bash
set -u
HS="${HARNESS_STATE:?}"
echo "qm $*" >> "$HS/calls.log"
if [[ "${1:-}" == "status" ]]; then
  [[ -f "$HS/vm_${2:-}" ]] && { echo "status: running"; exit 0; }
  exit 2
fi
exit 0
EOF

cat > "$MK/mock-curl" <<'EOF'
#!/usr/bin/env bash
set -u
HS="${HARNESS_STATE:?}"
MK="${MKROOT:-$(dirname "$HS")}"
url=""; outfile=""; wfmt=""; prev=""
for a in "$@"; do
  case "$prev" in
    -o) outfile="$a" ;;
    -w) wfmt="$a" ;;
  esac
  case "$a" in http://*|https://*) url="$a" ;; esac
  prev="$a"
done
echo "curl $*" >> "$HS/calls.log" 2>/dev/null || true

if [[ -n "${MKROOT:-}" ]]; then
  # ── Inner-Ebene ──
  case "$url" in
    *nodejs.org/dist/index.json)
      printf '[{"version":"v%s","lts":"Lithium"}]\n' "$(cat "$HS/node_v" 2>/dev/null || echo 26.15.1)"
      exit 0 ;;
    *nodejs.org/dist/*.tar.xz)
      [[ -f "$HS/no_nodejs_org" ]] && exit 7
      [[ -n "$outfile" ]] && printf 'stub-tarball\n' > "$outfile"
      exit 0 ;;
    *nodejs.org/dist/*SHASUMS256.txt)
      [[ -f "$HS/no_nodejs_org" ]] && exit 7
      _arch=$(cat "$HS/inner_arch" 2>/dev/null || echo amd64)
      [[ "$_arch" == "arm64" ]] && _arch=arm64 || _arch=x64
      line=$(printf '%064d  node-v%s-linux-%s.tar.xz' 0 "$(cat "$HS/node_v" 2>/dev/null || echo 26.15.1)" "$_arch")
      if [[ -n "$outfile" ]]; then printf '%s\n' "$line" > "$outfile"; else printf '%s\n' "$line"; fi
      exit 0 ;;
    *github.com/bpatrik/pigallery2/releases/download/*)
      [[ -f "$HS/zip_download_fail" ]] && exit 22
      [[ -n "$outfile" ]] && printf 'PK-stub\n' > "$outfile"
      exit 0 ;;
  esac
  code="200"
  [[ -f "$HS/fail_web" ]] && code="000"
  if [[ "$url" == *"/pgapi/user/login" && -f "$HS/login_fail" ]]; then code="401"; fi
  if [[ -n "$wfmt" ]]; then echo "$code"; fi
  [[ "$code" == "000" ]] && exit 7
  exit 0
fi

# ── Host-Ebene ──
case "$url" in
  *api.github.com/repos/bpatrik/pigallery2/releases/latest)
    printf '{"tag_name":"%s"}\n' "$(cat "$HS/release_version" 2>/dev/null || echo 4.0.0)"
    exit 0 ;;
esac
code="200"
[[ -f "$HS/host_curl_fail" ]] && code="000"
[[ -n "$wfmt" ]] && echo "$code"
[[ "$code" == "000" ]] && exit 7
exit 0
EOF

cat > "$MK/mock-aptget" <<'EOF'
#!/usr/bin/env bash
set -u
HS="${HARNESS_STATE:?}"
echo "apt-get $*" >> "$HS/calls.log"
[[ -f "$HS/apt_fail" ]] && { echo "E: apt-Mock-Fehler" >&2; exit 100; }
exit 0
EOF

cat > "$MK/mock-systemctl" <<'EOF'
#!/usr/bin/env bash
set -u
HS="${HARNESS_STATE:?}"
MK="$(dirname "$HS")"
echo "systemctl $*" >> "$HS/calls.log"
sub="${1:-}"; shift || true
svc=""
for a in "$@"; do [[ "$a" != -* ]] && svc="$a"; done
case "$sub" in
  daemon-reload) exit 0 ;;
  enable) echo "$svc" >> "$HS/enabled_units"; exit 0 ;;
  restart|start)
    if [[ "$svc" == "pigallery2" ]]; then
      [[ -f "$MK/etc/systemd/system/pigallery2.service" ]] || { echo "mock: unit fehlt" >&2; exit 1; }
      [[ -f "$HS/restart_fail" ]] && { echo "mock: restart fehlgeschlagen" >&2; exit 1; }
      touch "$HS/svc_active"
    fi
    exit 0 ;;
  stop) rm -f "$HS/svc_active"; exit 0 ;;
  is-active)
    [[ "$svc" == "pigallery2" && -f "$HS/svc_active" ]] && exit 0
    exit 3 ;;
  status)
    if [[ -f "$HS/svc_active" ]]; then echo "active (running)"; exit 0; else echo "inactive (dead)"; exit 3; fi ;;
  *) exit 0 ;;
esac
EOF

cat > "$MK/mock-hostname" <<'EOF'
#!/usr/bin/env bash
set -u
HS="${HARNESS_STATE:?}"
if [[ "${1:-}" == "-I" ]]; then
  [[ -f "$HS/no_ip" ]] && exit 0
  printf '%s 2601:db8::1 \n' "$(cat "$HS/ct_ip" 2>/dev/null || echo 10.120.5.42)"
  exit 0
fi
echo "pigallery2"
EOF

cat > "$MK/mock-getent" <<'EOF'
#!/usr/bin/env bash
set -u
HS="${HARNESS_STATE:?}"
db="${1:-}"
case "$db" in
  group)  [[ -f "$HS/group_exists" ]] && exit 0 || exit 2 ;;
  passwd|shadow) [[ -f "$HS/user_exists" ]] && exit 0 || exit 2 ;;
esac
echo "getent $*" >> "$HS/calls.log"
mode=$(sed -n 's/^getent_mode=//p' "$HS/getent_mode" 2>/dev/null | sed -n '1p')
[[ -n "$mode" ]] || mode="ok"
case "$mode" in
  ok) exit 0 ;;
  fail) exit 2 ;;
  fail_then_ok)
    n=$(cat "$HS/getent_count" 2>/dev/null || echo 0); n=$((n+1)); echo "$n" > "$HS/getent_count"
    if (( n <= 10 )); then exit 2; fi
    exit 0 ;;
esac
exit 0
EOF

cat > "$MK/mock-id" <<'EOF'
#!/usr/bin/env bash
set -u
HS="${HARNESS_STATE:?}"
[[ "${1:-}" == "-u" && -f "$HS/user_exists" ]] && exit 0
exit 1
EOF
cat > "$MK/mock-groupadd" <<'EOF'
#!/usr/bin/env bash
set -u
HS="${HARNESS_STATE:?}"
echo "groupadd $*" >> "$HS/calls.log"
touch "$HS/group_exists"
exit 0
EOF
cat > "$MK/mock-useradd" <<'EOF'
#!/usr/bin/env bash
set -u
HS="${HARNESS_STATE:?}"
echo "useradd $*" >> "$HS/calls.log"
touch "$HS/user_exists"
exit 0
EOF

cat > "$MK/mock-install" <<'EOF'
#!/usr/bin/env bash
set -u
HS="${HARNESS_STATE:?}"
echo "install $*" >> "$HS/calls.log"
dir=0; skip=0
args=()
for a in "$@"; do
  if [[ "$skip" == "1" ]]; then skip=0; continue; fi
  case "$a" in
    -m|-o|-g) skip=1 ;;
    -d) dir=1 ;;
    -*) ;;
    *) args+=("$a") ;;
  esac
done
for a in "${args[@]}"; do
  if [[ "$dir" -eq 1 ]]; then
    mkdir -p "$a"
  else
    mkdir -p "$(dirname "$a")"
    : >> "$a"
  fi
done
exit 0
EOF

cat > "$MK/mock-chown" <<'EOF'
#!/usr/bin/env bash
set -u
echo "chown $*" >> "${HARNESS_STATE:?}/calls.log"
exit 0
EOF

cat > "$MK/mock-dpkg" <<'EOF'
#!/usr/bin/env bash
set -u
HS="${HARNESS_STATE:?}"
if [[ "${1:-}" == "--print-architecture" ]]; then
  cat "$HS/inner_arch" 2>/dev/null || echo amd64
  exit 0
fi
exit 0
EOF

cat > "$MK/mock-node" <<'EOF'
#!/usr/bin/env bash
set -u
HS="${HARNESS_STATE:?}"
if [[ "${1:-}" == "-v" ]]; then echo "v$(cat "$HS/node_v" 2>/dev/null || echo 26.15.1)"; fi
exit 0
EOF

cat > "$MK/mock-npm" <<'EOF'
#!/usr/bin/env bash
set -u
HS="${HARNESS_STATE:?}"
echo "npm $*" >> "$HS/calls.log"
if [[ "${1:-}" == "-v" ]]; then echo "11.0.0"; exit 0; fi
[[ -f "$HS/npm_all_fail" ]] && exit 1
if [[ -f "$HS/npm_ci_fail" && "${1:-}" == "ci" ]]; then exit 1; fi
mkdir -p node_modules
exit 0
EOF

cat > "$MK/mock-tar" <<'EOF'
#!/usr/bin/env bash
set -u
HS="${HARNESS_STATE:?}"
MK="$(dirname "$HS")"
echo "tar $*" >> "$HS/calls.log"
dest=""; prev=""
for a in "$@"; do
  [[ "$prev" == "-C" ]] && dest="$a"
  prev="$a"
done
if [[ -n "$dest" ]]; then
  mkdir -p "$dest/bin"
  printf '#!/bin/sh\nexec "%s" "$@"\n' "$MK/mock-node" > "$dest/bin/node"
  printf '#!/bin/sh\nexec "%s" "$@"\n' "$MK/mock-npm"  > "$dest/bin/npm"
  printf '#!/bin/sh\nexec "%s" "$@"\n' "$MK/mock-npm"  > "$dest/bin/npx"
  chmod +x "$dest/bin/node" "$dest/bin/npm" "$dest/bin/npx"
  ln -sf "$MK/mock-node" "$MK/bin-inner/node"
  ln -sf "$MK/mock-npm"  "$MK/bin-inner/npm"
  ln -sf "$MK/mock-npm"  "$MK/bin-inner/npx"
fi
exit 0
EOF

cat > "$MK/mock-sha256sum" <<'EOF'
#!/usr/bin/env bash
cat >/dev/null 2>&1 || true
exit 0
EOF

cat > "$MK/mock-unzip" <<'EOF'
#!/usr/bin/env bash
set -u
HS="${HARNESS_STATE:?}"
echo "unzip $*" >> "$HS/calls.log"
dir=""; prev=""; testonly=0
for a in "$@"; do
  [[ "$prev" == "-d" ]] && dir="$a"
  [[ "$a" == "-tq" ]] && testonly=1
  prev="$a"
done
[[ "$testonly" -eq 1 ]] && exit 0
[[ -n "$dir" ]] || exit 1
mkdir -p "$dir/src/backend" "$dir/dist"
printf '{"name":"pigallery2","version":"%s","dependencies":{}}\n' "$(cat "$HS/release_version" 2>/dev/null || echo 4.0.0)" > "$dir/package.json"
printf '{"name":"pigallery2","lockfileVersion":3}\n' > "$dir/package-lock.json"
printf '"use strict";\n' > "$dir/src/backend/index.js"
printf '<html><body>PiGallery2</body></html>\n' > "$dir/dist/index.html"
exit 0
EOF

cat > "$MK/mock-journalctl" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF
cat > "$MK/mock-ss" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF

chmod +x "$MK"/mock-* 2>/dev/null || true

# ══════════════════════════ Runner ══════════════════════════════════════════
unseed_inner_tools() { rm -f "$INNERBIN/node" "$INNERBIN/npm" "$INNERBIN/npx"; }
seed_inner_tools() {
  ln -sf "$MK/mock-node" "$INNERBIN/node"
  ln -sf "$MK/mock-npm"  "$INNERBIN/npm"
  ln -sf "$MK/mock-npm"  "$INNERBIN/npx"
}

reset_state() {
  rm -rf "$HS"; mkdir -p "$HS" "$HS/templates"
  rm -rf "${MK:?}/etc" "${MK:?}/opt" "${MK:?}/root" "${MK:?}/var" "${MK:?}/tmp" "${MK:?}/usr"
  mkdir -p "$MK/etc/systemd/system" "$MK/etc/dhcp" "$MK/usr/local/bin" \
    "$MK/opt" "$MK/root" "$MK/var/log" "$MK/var/lib/pigallery2" "$MK/tmp"
  echo "$CT_IP" > "$HS/ct_ip"
  : > "$HS/ct_list"
  : > "$HS/calls.log"
  echo "getent_mode=ok" > "$HS/getent_mode"
  echo "x86_64" > "$HS/host_arch"
  echo "amd64" > "$HS/inner_arch"
  echo "26.15.1" > "$HS/node_v"
  echo "4.0.0" > "$HS/release_version"
  echo "200" > "$HS/nextid"
  unseed_inner_tools
}

seed_ct() { # laufender CT 200 mit bestehender Installation
  reset_state
  echo "200 running pigallery2" > "$HS/ct_list"
  echo "running" > "$HS/ct_200.status"
  echo "pigallery2" > "$HS/ct_200.hostname"
  cat > "$HS/ct_200.config" <<CFG
hostname: pigallery2
onboot: 1
unprivileged: 1
rootfs: local-lvm:vm-200-disk-0,size=8G
net0: name=eth0,bridge=vmbr0,ip=dhcp
CFG
  mkdir -p "$MK/opt/pigallery2" "$MK/var/lib/pigallery2"/{config,db,images,tmp,extensions} \
    "$MK/etc/systemd/system" "$MK/usr/local/bin" "$MK/var/log" "$MK/root"
  echo "4.0.0" > "$MK/opt/pigallery2/.pg2-version"
  cat > "$MK/var/lib/pigallery2/config/config.json" <<'CFG'
{"Server":{"port":8080,"host":"0.0.0.0"},"Users":{"enforcedUsers":[{"name":"admin","encryptedPassword":"HASH","role":"Admin"}]}}
CFG
  echo "photo-bytes" > "$MK/var/lib/pigallery2/images/IMG_0001.jpg"
  printf 'username=admin\npassword=TestPass1234\nurl=http://10.120.5.42:8080\n' > "$MK/root/pigallery2-admin-password.txt"
  echo "old-unit" > "$MK/etc/systemd/system/pigallery2.service"
  touch "$HS/svc_active" "$HS/group_exists" "$HS/user_exists" "$HS/template_downloaded"
  touch "$HS/templates/debian-13-standard_13.6-1_amd64.tar.zst"
  seed_inner_tools
}

run_installer() {
  ( unshare -rm env -i PATH="$HOSTBIN:/usr/sbin:/usr/bin:/sbin:/bin" \
      HARNESS_STATE="$HS" HOME=/root TERM=dumb LANG=C.UTF-8 \
      MOCK_PVESM="${MOCK_PVESM:-host}" \
      bash "$SCRIPT" "$@" > "$CUR_DIR/out.log" 2>&1 )
  echo $?
}
run_bash_c_form() { # echte Einzeiler-Form: bash -c "$code" [--] <args/$0> + optionale ENV=WERT vor "--"
  local -a envs=()
  while [[ $# -gt 0 ]]; do
    if [[ "$1" == "--" ]]; then shift; break; fi
    if [[ "$1" == *=* ]]; then envs+=("$1"); shift; else break; fi
  done
  ( unshare -rm env -i PATH="$HOSTBIN:/usr/sbin:/usr/bin:/sbin:/bin" \
      HARNESS_STATE="$HS" HOME=/root TERM=dumb LANG=C.UTF-8 \
      MOCK_PVESM="${MOCK_PVESM:-host}" ${envs[@]+"${envs[@]}"} \
      bash -c "$(cat "$SCRIPT")" "$@" > "$CUR_DIR/out.log" 2>&1 )
  echo $?
}
run_installer_bash_c() { # Alias: Argumente landen in $0/$1/… (ohne ENV-Zusatz)
  ( unshare -rm env -i PATH="$HOSTBIN:/usr/sbin:/usr/bin:/sbin:/bin" \
      HARNESS_STATE="$HS" HOME=/root TERM=dumb LANG=C.UTF-8 \
      MOCK_PVESM="${MOCK_PVESM:-host}" \
      bash -c "$(cat "$SCRIPT")" "$@" > "$CUR_DIR/out.log" 2>&1 )
  echo $?
}
run_installer_stdin() { # interaktive Abfragen mit vorgegebenen Antworten (Pipe)
  local input="$1"; shift
  ( printf '%s\n' "$input" | unshare -rm env -i PATH="$HOSTBIN:/usr/sbin:/usr/bin:/sbin:/bin" \
      HARNESS_STATE="$HS" HOME=/root TERM=dumb LANG=C.UTF-8 \
      MOCK_PVESM="${MOCK_PVESM:-host}" bash "$SCRIPT" "$@" > "$CUR_DIR/out.log" 2>&1 )
  echo $?
}
run_installer_env() { # mit Env-Variablen (CTID=... ADMIN_PASSWORD=...)
  local -a envs=()
  while [[ "${1:-}" == *=* ]]; do envs+=("$1"); shift; done
  ( unshare -rm env -i PATH="$HOSTBIN:/usr/sbin:/usr/bin:/sbin:/bin" \
      HARNESS_STATE="$HS" HOME=/root TERM=dumb LANG=C.UTF-8 \
      MOCK_PVESM="${MOCK_PVESM:-host}" ${envs[@]+"${envs[@]}"} \
      bash "$SCRIPT" "$@" > "$CUR_DIR/out.log" 2>&1 )
  echo $?
}

echo "════════════════════════════════════════════════════════════"
echo " 🧪 PiGallery2-Proxmox Harness – $(date +%H:%M:%S)"
echo "════════════════════════════════════════════════════════════"

# ── Statische Checks ────────────────────────────────────────────────────────
t "Statisch: bash -n, shellcheck, Unit-Sync"
if bash -n "$SCRIPT" 2>/dev/null; then pass "bash -n Installer"; else fail "bash -n Installer"; fi
if command -v shellcheck >/dev/null 2>&1; then
  if shellcheck -S warning "$SCRIPT" >"$CUR_DIR/sc.log" 2>&1; then pass "shellcheck Host-Script"; else fail "shellcheck Host-Script" "$(head -5 "$CUR_DIR/sc.log")"; fi
else
  pass "shellcheck nicht installiert – übersprungen"
fi
# Inner-Script extrahieren
sed -n "/^  cat > \"\$TMP_DIR\/pigallery2-inner.sh\" <<'INNEREOF'\$/,/^INNEREOF\$/p" "$SCRIPT" | sed '1d;$d' > "$CUR_DIR/inner.sh"
if bash -n "$CUR_DIR/inner.sh" 2>/dev/null; then pass "bash -n Inner-Script"; else fail "bash -n Inner-Script"; fi
if command -v shellcheck >/dev/null 2>&1; then
  if shellcheck -S warning "$CUR_DIR/inner.sh" >"$CUR_DIR/sc-inner.log" 2>&1; then pass "shellcheck Inner-Script"; else fail "shellcheck Inner-Script" "$(head -5 "$CUR_DIR/sc-inner.log")"; fi
fi
sed -n "/^  cat > \"\$UNIT_FILE\" <<'UNITEOF'\$/,/^UNITEOF\$/p" "$SCRIPT" | sed '1d;$d' > "$CUR_DIR/unit-embedded.service"
if diff -q "$CUR_DIR/unit-embedded.service" "$UNIT_SRC" >/dev/null 2>&1; then pass "eingebettete Unit == deploy/pigallery2.service"; else fail "Unit nicht synchron zu deploy/pigallery2.service"; fi
if grep -v '^[[:space:]]*#' "$SCRIPT" | grep -q -- 'pct stop.*--timeout'; then fail "pct stop mit --timeout (PVE 9 kennt das nicht)"; else pass "kein pct stop --timeout"; fi
if grep -q -- '--no-install-recommends' "$SCRIPT"; then pass "apt mit --no-install-recommends"; else fail "apt ohne --no-install-recommends (ffmpeg zieht 200+ Pakete)"; fi
if grep -v '^[[:space:]]*#' "$UNIT_SRC" | grep -q '^Environment=default-'; then fail "Unit enthält ungültige systemd-Env-Namen mit Bindestrich"; else pass "Unit ohne ungültige default-*-Environment-Namen"; fi

# ── --help ──────────────────────────────────────────────────────────────────
t "--help"
reset_state
ec=$(run_installer --help); assert_exit 0 "$ec"
assert_out "--non-interactive"
assert_out "--admin-password"
assert_out "--update"
assert_out "--uninstall"
assert_out "PiGallery2-Proxmox"

# ── Unbekannte Option ───────────────────────────────────────────────────────
t "Unbekannte Option"
reset_state
ec=$(run_installer --gibtsnicht); assert_exit 1 "$ec"
assert_out "Unbekannte Option"

# ── Happy Path (Defaults: Thin fast voll → Fallback local) ───────────────────
t "Install Happy Path (non-interactive, Defaults)"
reset_state
ec=$(run_installer_env CTID=200 ADMIN_PASSWORD=TestPass1234 --non-interactive --password RootPass123)
assert_exit 0 "$ec"
assert_out "PiGallery2 ist bereit!"
assert_out "http://10.120.5.42:8080"
assert_out "admin / TestPass1234"
assert_out "Container 200 läuft (Status: running)"
assert_out "PiGallery2-Upstream-Version: 4.0.0"
assert_out "Node v26.15.1"
assert_out "Web-UI antwortet (HTTP 200, /heartbeat)"
assert_out "Admin-Login 'admin' verifiziert"
assert_out "Update     : CTID=200 bash -c"
assert_out "raw.githubusercontent.com/HatchetMan111/PiGallery2-Proxmox/main/install/pigallery2.sh"
assert_fcontains "$HS/ct_200.create" "--hostname pigallery2"
assert_fcontains "$HS/ct_200.create" "--unprivileged 1"
assert_fcontains "$HS/ct_200.create" "--onboot 1"
assert_fcontains "$HS/ct_200.create" "--features nesting=1,keyctl=1"
assert_fcontains "$HS/ct_200.create" "--rootfs local:8"
assert_fcontains "$HS/ct_200.create" "debian-13-standard_13.6-1_amd64.tar.zst"
assert_no_fcontains "$HS/ct_200.create" "arm64"
assert_fcontains "$HS/ct_200.config" "onboot: 1"
assert_file "$MK/etc/systemd/system/pigallery2.service"
assert_fcontains "$MK/etc/systemd/system/pigallery2.service" "User=pigallery2"
assert_fcontains "$MK/etc/systemd/system/pigallery2.service" "ExecStart="
assert_fcontains "$MK/etc/systemd/system/pigallery2.service" "node --expose-gc"
assert_fcontains "$MK/etc/systemd/system/pigallery2.service" "src/backend/index.js"
assert_fcontains "$MK/var/lib/pigallery2/config/config.json" '"name": "admin"'
assert_fcontains "$MK/var/lib/pigallery2/config/config.json" '"password": "TestPass1234"'
assert_fcontains "$MK/var/lib/pigallery2/config/config.json" '"role": "Admin"'
assert_fcontains "$MK/var/lib/pigallery2/config/config.json" '"port": 8080'
assert_fcontains "$MK/var/lib/pigallery2/config/config.json" "\"folder\": \"$MK/var/lib/pigallery2/images\""
assert_fcontains "$MK/var/lib/pigallery2/config/config.json" "\"dbFolder\": \"$MK/var/lib/pigallery2/db\""
assert_fcontains "$MK/opt/pigallery2/.pg2-version" "4.0.0"
assert_fcontains "$MK/root/pigallery2-admin-password.txt" "password=TestPass1234"
assert_fcontains "$HS/enabled_units" "pigallery2"
[[ -f "$HS/svc_active" ]] && pass "Service aktiv-Marker" || fail "Service nicht aktiv"
assert_calls 1 "useradd --system --gid pigallery2"
assert_calls 1 "npm ci --omit=dev"
assert_calls 1 "nodejs.org/dist/index.json"
assert_calls 1 "releases/download/4.0.0/pigallery2-release.zip"
assert_calls 1 "pgapi/user/login"

# ── Storage: gesunder Thin-Pool ─────────────────────────────────────────────
t "Storage: gesunder Thin-Pool → local-lvm"
reset_state
ec=$(run_installer_env MOCK_PVESM=thin CTID=200 ADMIN_PASSWORD=TestPass1234 --non-interactive)
assert_exit 0 "$ec"
assert_out "Storage automatisch gewählt: local-lvm (Thin-Pool"
assert_out "Ressourcen : 2 vCPU, 2048 MB RAM, 8G Disk (local-lvm)"
assert_fcontains "$HS/ct_200.create" "--rootfs local-lvm:8"

# ── Storage: alles voll → Abbruch vor pct create ────────────────────────────
t "Storage: alles voll → Abbruch vor pct create"
reset_state
ec=$(run_installer_env MOCK_PVESM=full CTID=200 ADMIN_PASSWORD=TestPass1234 --non-interactive)
assert_exit 1 "$ec"
assert_out "Kein Storage hat genug freien Platz"
assert_no_file "$HS/ct_200.create"

# ── Storage explizit ungültig ───────────────────────────────────────────────
t "Storage: explizit ungültig → Fehler"
reset_state
ec=$(run_installer_env CTID=200 ADMIN_PASSWORD=TestPass1234 --non-interactive --storage nichtda)
assert_exit 1 "$ec"
assert_out "existiert nicht"

# ── Template: Arch-Filter amd64 ignoriert neueres arm64 ─────────────────────
t "Template: amd64-Host ignoriert neueres arm64-Template"
reset_state
ec=$(run_installer_env CTID=200 ADMIN_PASSWORD=TestPass1234 --non-interactive)
assert_exit 0 "$ec"
assert_out "Template-Suffix 'amd64'"
assert_out "Template: local:vztmpl/debian-13-standard_13.6-1_amd64.tar.zst"
assert_fcontains "$HS/ct_200.create" "local:vztmpl/debian-13-standard_13.6-1_amd64.tar.zst"

# ── Template: arm64-Host bekommt arm64-Template ─────────────────────────────
t "Template: arm64-Host bekommt arm64-Template"
reset_state
echo "aarch64" > "$HS/host_arch"
echo "arm64" > "$HS/inner_arch"
ec=$(run_installer_env CTID=200 ADMIN_PASSWORD=TestPass1234 --non-interactive)
assert_exit 0 "$ec"
assert_out "Template-Suffix 'arm64'"
assert_out "Template: local:vztmpl/debian-13-standard_13.9-1_arm64.tar.zst"

# ── ID-Kollision mit VM ─────────────────────────────────────────────────────
t "ID-Kollision: VM 200 belegt → nächste freie ID 201"
reset_state
touch "$HS/vm_200"
ec=$(run_installer_env ADMIN_PASSWORD=TestPass1234 --non-interactive)
assert_exit 0 "$ec"
assert_out "Nächste freie CT-ID: 201"
assert_fcontains "$HS/ct_201.create" "--hostname pigallery2"
assert_no_file "$HS/ct_200.create"

t "ID-Kollision: --id auf VM → Fehler"
reset_state
touch "$HS/vm_200"
ec=$(run_installer_env CTID=200 ADMIN_PASSWORD=TestPass1234 --non-interactive)
assert_exit 1 "$ec"
assert_out "von einer VM belegt"

# ── One-Liner-Formen ────────────────────────────────────────────────────────
t "One-Liner: bash -c mit --"
reset_state
ec=$(run_bash_c_form CTID=200 ADMIN_PASSWORD=TestPass1234 -- --non-interactive)
assert_exit 0 "$ec"
assert_out "PiGallery2 ist bereit!"
assert_fcontains "$HS/ct_200.create" "--hostname pigallery2"

t "One-Liner: bash -c ohne Trenner (\$0=--non-interactive)"
reset_state
ec=$(run_installer_bash_c --non-interactive)
assert_exit 0 "$ec"
assert_out "PiGallery2 ist bereit!"

t "One-Liner: überzähliges Anführungszeichen (Copy-Paste)"
reset_state
ec=$(run_bash_c_form CTID=200 ADMIN_PASSWORD=TestPass1234 -- --non-interactive '"')
assert_exit 0 "$ec"
assert_out "PiGallery2 ist bereit!"

t "One-Liner: --id 200 als \$0"
reset_state
ec=$(run_bash_c_form ADMIN_PASSWORD=TestPass1234 --id 200 --non-interactive)
assert_exit 0 "$ec"
assert_out "PiGallery2 ist bereit!"
assert_file "$HS/ct_200.create"

# ── Interaktiv (Defaults per Enter, wie ein User am Proxmox-Terminal) ───────
t "Interaktiv: 8x Enter übernimmt Defaults (ID, CPU, RAM, Disk, unprivileged=j, DHCP, Passwörter leer)"
reset_state
ec=$(run_installer_stdin $'\n\n\n\n\n\n\n\n')
assert_exit 0 "$ec"
assert_out "PiGallery2 ist bereit!"
assert_fcontains "$HS/ct_200.create" "--hostname pigallery2"
assert_fcontains "$HS/ct_200.create" "--cores 2"
assert_fcontains "$HS/ct_200.create" "--memory 2048"
assert_fcontains "$HS/ct_200.create" "--unprivileged 1"
assert_fcontains "$HS/ct_200.create" "--rootfs local:8"
assert_fcontains "$MK/var/lib/pigallery2/config/config.json" '"password": "'
assert_fcontains "$MK/root/pigallery2-admin-password.txt" "password="

# ── Eingabe-Validierung ─────────────────────────────────────────────────────
t "Validierung: Port 80 unzulässig"
reset_state
ec=$(run_installer_env CTID=200 ADMIN_PASSWORD=TestPass1234 --non-interactive --port 80)
assert_exit 1 "$ec"
assert_out "Port"
assert_no_file "$HS/ct_200.create"

t "Validierung: Admin-Passwort zu kurz"
reset_state
ec=$(run_installer_env CTID=200 --non-interactive --admin-password short)
assert_exit 1 "$ec"
assert_out "Admin-Passwort ungültig"

# ── Custom Port ─────────────────────────────────────────────────────────────
t "Custom Port 9090 → config, Drop-in, URL"
reset_state
ec=$(run_installer_env CTID=200 ADMIN_PASSWORD=TestPass1234 --non-interactive --port 9090)
assert_exit 0 "$ec"
assert_out "http://10.120.5.42:9090"
assert_fcontains "$MK/var/lib/pigallery2/config/config.json" '"port": 9090'
assert_no_file "$MK/etc/systemd/system/pigallery2.service.d/10-port.conf"
assert_calls 1 "http://10.120.5.42:9090/heartbeat"

# ── Statische IP ────────────────────────────────────────────────────────────
t "Statische IP: net0 + Summary-URL"
reset_state
echo "10.120.1.50" > "$HS/ct_ip"
ec=$(run_installer_env CTID=200 ADMIN_PASSWORD=TestPass1234 --non-interactive --ip 10.120.1.50/24 --gateway 10.120.1.1)
assert_exit 0 "$ec"
assert_fcontains "$HS/ct_200.create" "ip=10.120.1.50/24"
assert_fcontains "$HS/ct_200.create" "gw=10.120.1.1"
assert_out "http://10.120.1.50:8080"

# ── Version: Fallback bei ungültigem Tag ────────────────────────────────────
t "Version: ungültiger API-Tag → Fallback 4.0.0"
reset_state
echo "kaputt" > "$HS/release_version"
ec=$(run_installer_env CTID=200 ADMIN_PASSWORD=TestPass1234 --non-interactive)
assert_exit 0 "$ec"
assert_out "PiGallery2-Upstream-Version: 4.0.0"
assert_calls 1 "releases/download/4.0.0/pigallery2-release.zip"

t "Version: neues Release 4.1.0 wird gezogen"
reset_state
echo "4.1.0" > "$HS/release_version"
ec=$(run_installer_env CTID=200 ADMIN_PASSWORD=TestPass1234 --non-interactive)
assert_exit 0 "$ec"
assert_out "PiGallery2-Upstream-Version: 4.1.0"
assert_calls 1 "releases/download/4.1.0/pigallery2-release.zip"
assert_fcontains "$MK/opt/pigallery2/.pg2-version" "4.1.0"

# ── DNS-Fallback ────────────────────────────────────────────────────────────
t "DNS: erst Fehler, Fallback schreibt resolv.conf + Hook"
reset_state
echo "getent_mode=fail_then_ok" > "$HS/getent_mode"
ec=$(run_installer_env CTID=200 ADMIN_PASSWORD=TestPass1234 --non-interactive)
assert_exit 0 "$ec"
assert_out "DNS-Fallback aktiv"
assert_fcontains "$MK/etc/resolv.conf" "nameserver"
assert_file "$MK/etc/dhcp/dhclient-enter-hooks.d/no-dns"

t "DNS: dauerhaft kaputt → Fehler"
reset_state
echo "getent_mode=fail" > "$HS/getent_mode"
ec=$(run_installer_env CTID=200 ADMIN_PASSWORD=TestPass1234 --non-interactive)
assert_exit 1 "$ec"
assert_out "DNS im Container weiterhin ohne Funktion"

# ── Inner-Fehlerfälle ───────────────────────────────────────────────────────
t "Inner: Web-UI antwortet nicht → Fehler + Diagnose"
reset_state
touch "$HS/fail_web"
ec=$(run_installer_env CTID=200 ADMIN_PASSWORD=TestPass1234 --non-interactive)
assert_exit 1 "$ec"
assert_out "Web-UI antwortet nicht auf Port 8080"

t "Inner: Admin-Login schlägt fehl → Fehler"
reset_state
touch "$HS/login_fail"
ec=$(run_installer_env CTID=200 ADMIN_PASSWORD=TestPass1234 --non-interactive)
assert_exit 1 "$ec"
assert_out "Admin-Login-Test fehlgeschlagen"

t "Inner: systemd restart scheitert → Fehler"
reset_state
touch "$HS/restart_fail"
ec=$(run_installer_env CTID=200 ADMIN_PASSWORD=TestPass1234 --non-interactive)
assert_exit 1 "$ec"
assert_out "Setup-Fehler"

t "Inner: ZIP nicht ladbar → Fehler"
reset_state
touch "$HS/zip_download_fail"
ec=$(run_installer_env CTID=200 ADMIN_PASSWORD=TestPass1234 --non-interactive)
assert_exit 1 "$ec"
assert_out "Release-ZIP nicht ladbar"

t "Inner: npm ci schlägt fehl → npm install-Fallback"
reset_state
touch "$HS/npm_ci_fail"
ec=$(run_installer_env CTID=200 ADMIN_PASSWORD=TestPass1234 --non-interactive)
assert_exit 0 "$ec"
assert_out "npm install --omit=dev"
assert_calls 1 "npm install --omit=dev"

# ── Host-Fehlerfälle ────────────────────────────────────────────────────────
t "pct create: spawn fail (Exit-0-Täuschung) → Fehlerkette"
reset_state
touch "$HS/create_spawn_fail"
ec=$(run_installer_env CTID=200 ADMIN_PASSWORD=TestPass1234 --non-interactive)
assert_exit 1 "$ec"
assert_out "Container 200 läuft NICHT (Status: stopped)"
assert_out "Failed to spawn container"
assert_out "pct start 200 && pct status 200"

t "pct create: Exit 255 → ERR-Trap mit Fehlerkette"
reset_state
touch "$HS/create_fail"
ec=$(run_installer_env CTID=200 ADMIN_PASSWORD=TestPass1234 --non-interactive)
assert_exit 255 "$ec"
assert_out "FEHLER"
assert_out "Phase     : Container-Erstellung"
assert_out "pct create"

t "Host: Web-UI vom Host nicht erreichbar → Fehler"
reset_state
touch "$HS/host_curl_fail"
ec=$(run_installer_env CTID=200 ADMIN_PASSWORD=TestPass1234 --non-interactive)
assert_exit 1 "$ec"
assert_out "HTTP-Check fehlgeschlagen"

# ── Idempotenz / Update / Force ─────────────────────────────────────────────
t "Idempotenz: bestehender CT → non-interactive Install automatisch Update"
seed_ct
before_cfg=$(sha256sum "$MK/var/lib/pigallery2/config/config.json" | awk '{print $1}')
ec=$(run_installer_env ADMIN_PASSWORD=AnderesPass9 --non-interactive)
assert_exit 0 "$ec"
assert_out "Container 200 (pigallery2) existiert bereits."
assert_out "Aktualisiere PiGallery2 in CT 200"
assert_out "config.json vorhanden – bleibt erhalten"
assert_out "admin / TestPass1234"
after_cfg=$(sha256sum "$MK/var/lib/pigallery2/config/config.json" | awk '{print $1}')
if [[ "$before_cfg" == "$after_cfg" ]]; then pass "config.json unverändert (Hash gleich)"; else fail "config.json wurde verändert"; fi
assert_file "$MK/var/lib/pigallery2/images/IMG_0001.jpg"
assert_not_calls "pct destroy"

t "Update: --update zieht neue Version, Daten bleiben, gestoppter CT startet"
seed_ct
echo "4.1.0" > "$HS/release_version"
echo "stopped" > "$HS/ct_200.status"
echo "200 stopped pigallery2" > "$HS/ct_list"
before_cfg=$(sha256sum "$MK/var/lib/pigallery2/config/config.json" | awk '{print $1}')
before_img=$(sha256sum "$MK/var/lib/pigallery2/images/IMG_0001.jpg" | awk '{print $1}')
ec=$(run_installer_env CTID=200 --update --non-interactive)
assert_exit 0 "$ec"
assert_out "Container 200 läuft nicht"
assert_out "Aktualisiere PiGallery2 in CT 200 – config.json, DB, Fotos, tmp und extensions bleiben erhalten"
assert_out "PiGallery2-Upstream-Version: 4.1.0"
assert_out "admin / TestPass1234"
assert_fcontains "$MK/opt/pigallery2/.pg2-version" "4.1.0"
after_cfg=$(sha256sum "$MK/var/lib/pigallery2/config/config.json" | awk '{print $1}')
after_img=$(sha256sum "$MK/var/lib/pigallery2/images/IMG_0001.jpg" | awk '{print $1}')
if [[ "$before_cfg" == "$after_cfg" && "$before_img" == "$after_img" ]]; then pass "config + Bild unverändert"; else fail "Daten verändert"; fi
assert_file "$HS/template_downloaded"

t "Update: automatische CT-Suche per Hostname (ohne CTID)"
seed_ct
ec=$(run_installer_env --update --non-interactive)
assert_exit 0 "$ec"
assert_out "Container 200 (pigallery2) automatisch gefunden"

t "Update: CT existiert nicht → Fehler"
reset_state
ec=$(run_installer_env CTID=200 ADMIN_PASSWORD=TestPass1234 --update --non-interactive)
assert_exit 1 "$ec"
assert_out "existiert nicht"

t "Force: bestehender CT wird gelöscht und neu aufgesetzt"
seed_ct
unseed_inner_tools
ec=$(run_installer_env ADMIN_PASSWORD=FrischesPass1 --non-interactive --force)
assert_exit 0 "$ec"
assert_out "--force: Container 200 wird gelöscht und neu angelegt."
assert_calls 1 "pct destroy 200 --purge"
assert_fcontains "$MK/var/lib/pigallery2/config/config.json" '"password": "FrischesPass1"'
assert_no_fcontains "$MK/var/lib/pigallery2/config/config.json" "TestPass1234"

t "Explizites --id auf fremden CT → Fehler"
seed_ct
echo "hostname: anderes" > "$HS/ct_200.config"
ec=$(run_installer_env CTID=200 ADMIN_PASSWORD=TestPass1234 --non-interactive)
assert_exit 1 "$ec"
assert_out "ist bereits belegt (Hostname: anderes)"

# ── Status ──────────────────────────────────────────────────────────────────
t "Status: laufender CT → Exit 0 + Details"
seed_ct
ec=$(run_installer_env CTID=200 --status)
assert_exit 0 "$ec"
assert_out "Container : 200 (pigallery2)"
assert_out "Zustand   : running"
assert_out "Service   : active (pigallery2)"
assert_out "HTTP      : 200"
assert_out "Version   : 4.0.0"

t "Status: ohne CTID per Hostname finden"
seed_ct
ec=$(run_installer_env --status)
assert_exit 0 "$ec"
assert_out "automatisch gefunden"
assert_out "Service   : active"

t "Status: gestoppter CT → Exit 1"
seed_ct
echo "stopped" > "$HS/ct_200.status"
echo "200 stopped pigallery2" > "$HS/ct_list"
ec=$(run_installer_env CTID=200 --status)
assert_exit 1 "$ec"
assert_out "Zustand   : stopped"
assert_out "Service   : inactive"

# ── Uninstall ───────────────────────────────────────────────────────────────
t "Uninstall: non-interactive ohne --yes → Fehler"
seed_ct
ec=$(run_installer_env CTID=200 --uninstall --non-interactive)
assert_exit 1 "$ec"
assert_out "benötigt --yes"
[[ -f "$HS/ct_200.status" ]] && pass "CT nicht gelöscht" || fail "CT gelöscht"

t "Uninstall: mit --yes → destroy --purge"
seed_ct
ec=$(run_installer_env CTID=200 --uninstall --yes)
assert_exit 0 "$ec"
assert_out "entfernt"
assert_calls 1 "pct destroy 200 --purge"
assert_no_file "$HS/ct_200.status"

echo "════════════════════════════════════════════════════════════"
echo " Ergebnis: $PASSED grün, $FAILED rot"
if (( FAILED > 0 )); then
  echo " ERGEBNIS: FEHLGESCHLAGEN"
  exit 1
fi
echo " ERGEBNIS: ALLE CASES GRÜN"
