#!/usr/bin/env bash
# =============================================================================
#  NeoTech Reborn - Minecraft server container entrypoint
#
#  1. Drops root privileges (PUID/PGID, Unraid default 99:100).
#  2. Checks the EULA.
#  3. Works out which server pack to run and installs or updates it from
#     CurseForge. Nothing from the modpack is shipped inside the image.
#  4. Applies the container settings (port, MOTD, max players, ops).
#  5. Runs the server and stops it cleanly on SIGTERM (docker stop).
# =============================================================================
set -Eeuo pipefail
shopt -s nullglob

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=pack-defaults.sh
source "${SCRIPT_DIR}/pack-defaults.sh"

DATA_DIR="/data"
STATE_DIR="${DATA_DIR}/.neotech"
CONSOLE_FIFO="/tmp/minecraft-console"
CF_API="https://api.curseforge.com/v1"
CF_WEB_DOWNLOAD="https://www.curseforge.com/api/v1/mods"

# Files owned by the server admin. A pack update never overwrites or deletes them.
PROTECTED_FILES=(
  server.properties eula.txt ops.json whitelist.json
  banned-players.json banned-ips.json usercache.json server-icon.png
)

# ----------------------------------------------------------------- settings --
: "${EULA:=false}"
: "${JVM_OPTS:=-Xms10G -Xmx10G}"
: "${MOTD:=}"
: "${MAX_PLAYERS:=20}"
: "${OPS:=}"
: "${PACK_VERSION:=latest}"
: "${CF_API_KEY:=}"
: "${CF_SERVER_PACK_FILE_ID:=}"
: "${SERVER_PORT:=25565}"
: "${PUID:=99}"
: "${PGID:=100}"
: "${UMASK:=0002}"

# ------------------------------------------------------------------ helpers --
log()  { printf '[neotech] %s\n' "$*"; }
warn() { printf '[neotech] WARNING: %s\n' "$*" >&2; }
die()  { printf '[neotech] ERROR: %s\n' "$*" >&2; exit 1; }

trim() {
  local s="$1"
  s="${s#"${s%%[![:space:]]*}"}"
  s="${s%"${s##*[![:space:]]}"}"
  printf '%s' "$s"
}

is_protected() {
  local f
  for f in "${PROTECTED_FILES[@]}"; do
    [[ "$1" == "$f" ]] && return 0
  done
  return 1
}

port_open() {
  timeout 5 bash -c "exec 3<>/dev/tcp/127.0.0.1/${SERVER_PORT}" 2>/dev/null
}

installed_id()    { cat "${STATE_DIR}/installed_file_id" 2>/dev/null || true; }
installed_label() { cat "${STATE_DIR}/installed_label" 2>/dev/null || true; }

# ------------------------------------------------------- privileges / umask --
drop_privileges() {
  [[ "$PUID" =~ ^[0-9]+$ && "$PGID" =~ ^[0-9]+$ ]] \
    || die "PUID and PGID must be numbers (got PUID='${PUID}', PGID='${PGID}')."
  mkdir -p "$DATA_DIR"
  if [[ "$PUID" != "0" ]]; then
    find "$DATA_DIR" \( ! -user "$PUID" -o ! -group "$PGID" \) -exec chown -h "${PUID}:${PGID}" {} +
  fi
  export NEOTECH_PRIVILEGES_DROPPED=1 HOME=/tmp
  exec setpriv --reuid="$PUID" --regid="$PGID" --clear-groups -- "$0" "$@"
}

# ------------------------------------------------------------- validation --
validate_settings() {
  [[ "${EULA,,}" == "true" ]] || die "You have to accept the Minecraft EULA \
(https://aka.ms/MinecraftEULA) before the server can start: set the variable EULA to true."
  [[ "$MAX_PLAYERS" =~ ^[0-9]+$ ]] || die "MAX_PLAYERS must be a whole number (got '${MAX_PLAYERS}')."
  if [[ ! "$SERVER_PORT" =~ ^[0-9]+$ ]] || (( SERVER_PORT < 1 || SERVER_PORT > 65535 )); then
    die "SERVER_PORT must be a port number between 1 and 65535 (got '${SERVER_PORT}')."
  fi
  CF_SERVER_PACK_FILE_ID="$(trim "$CF_SERVER_PACK_FILE_ID")"
  [[ -z "$CF_SERVER_PACK_FILE_ID" || "$CF_SERVER_PACK_FILE_ID" =~ ^[0-9]+$ ]] \
    || die "CF_SERVER_PACK_FILE_ID must be the numeric CurseForge file ID of a server pack (got '${CF_SERVER_PACK_FILE_ID}')."
  CF_API_KEY="$(trim "$CF_API_KEY")"
  PACK_VERSION="$(trim "$PACK_VERSION")"
  [[ -n "$PACK_VERSION" ]] || PACK_VERSION="latest"
}

# --------------------------------------------------- server pack selection --
# Result of the selection:
TARGET_ID=""      # CurseForge file ID of the server pack zip
TARGET_LABEL=""   # human-readable name
TARGET_SHA1=""    # optional checksum (known only with an API key)
TARGET_URLS=()    # download URLs, tried in order

cf_api_get() {
  curl -fsS --retry 3 --retry-delay 3 --connect-timeout 20 --max-time 120 \
    -H 'Accept: application/json' -H "x-api-key: ${CF_API_KEY}" "${CF_API}$1"
}

# Fills TARGET_LABEL / TARGET_SHA1 / TARGET_URLS for TARGET_ID from the API.
api_load_file_info() {
  local json url name
  json="$(cf_api_get "/mods/${CF_PROJECT_ID}/files/${TARGET_ID}")" || return 1
  TARGET_LABEL="$(jq -r '.data.displayName // .data.fileName // empty' <<<"$json")"
  TARGET_SHA1="$(jq -r '[.data.hashes[]? | select(.algo == 1) | .value][0] // empty' <<<"$json")"
  url="$(jq -r '.data.downloadUrl // empty' <<<"$json")"
  name="$(jq -r '.data.fileName // empty | @uri' <<<"$json")"
  TARGET_URLS=()
  [[ -n "$url" ]] && TARGET_URLS+=("$url")
  TARGET_URLS+=("${CF_WEB_DOWNLOAD}/${CF_PROJECT_ID}/files/${TARGET_ID}/download")
  if [[ -n "$name" ]]; then
    TARGET_URLS+=("https://mediafilez.forgecdn.net/files/$((TARGET_ID / 1000))/$((TARGET_ID % 1000))/${name}")
  fi
}

# Finds the newest pack release (or PACK_VERSION) that has a server pack.
api_find_server_pack() {
  local tmp page total line
  tmp="$(mktemp -d)"
  for page in 0 1 2 3 4 5 6 7 8 9; do
    if ! cf_api_get "/mods/${CF_PROJECT_ID}/files?index=$((page * 50))&pageSize=50" >"${tmp}/page${page}.json"; then
      rm -rf "$tmp"
      return 1
    fi
    total="$(jq -r '.pagination.totalCount // 0' "${tmp}/page${page}.json")"
    (( (page + 1) * 50 >= total )) && break
  done

  line="$(jq -rs --arg v "$PACK_VERSION" '
      [ .[].data[] ]
      | map(select((.serverPackFileId // 0) > 0
                   and (.isServerPack // false) == false
                   and (.isAvailable // true)))
      | if ($v | ascii_downcase) == "latest"
          then map(select(.releaseType == 1))
          else map(select(.displayName
                 | test("(^|[^0-9.])" + ($v | gsub("\\."; "\\.")) + "([^0-9.]|\\.zip|$)")))
        end
      | sort_by(.fileDate) | last
      | if . == null then empty else "\(.serverPackFileId)\t\(.displayName)" end
    ' "$tmp"/page*.json)"
  rm -rf "$tmp"

  if [[ -z "$line" ]]; then
    warn "CurseForge lists no server pack for PACK_VERSION='${PACK_VERSION}'."
    return 1
  fi
  TARGET_ID="${line%%$'\t'*}"
  log "Pack release '${line#*$'\t'}' has server pack file ${TARGET_ID}."
  api_load_file_info
}

use_builtin_default() {
  local inst
  inst="$(installed_id)"
  if [[ -n "$inst" ]] && (( inst >= DEFAULT_SERVER_PACK_FILE_ID )); then
    TARGET_ID="$inst"
    TARGET_LABEL="$(installed_label)"
    return 0
  fi
  TARGET_ID="$DEFAULT_SERVER_PACK_FILE_ID"
  TARGET_LABEL="$DEFAULT_SERVER_PACK_LABEL"
  TARGET_URLS=("${CF_WEB_DOWNLOAD}/${CF_PROJECT_ID}/files/${TARGET_ID}/download")
}

keep_installed_or_die() {
  local inst
  inst="$(installed_id)"
  [[ -n "$inst" ]] || die "$1"
  warn "$1"
  warn "Keeping the installed server pack: $(installed_label) (file ${inst})."
  TARGET_ID="$inst"
  TARGET_LABEL="$(installed_label)"
}

select_server_pack() {
  # 1) A server pack file ID set by hand wins. No API key needed.
  if [[ -n "$CF_SERVER_PACK_FILE_ID" ]]; then
    TARGET_ID="$CF_SERVER_PACK_FILE_ID"
    TARGET_LABEL="server pack file ${TARGET_ID}"
    TARGET_URLS=("${CF_WEB_DOWNLOAD}/${CF_PROJECT_ID}/files/${TARGET_ID}/download")
    if [[ -n "$CF_API_KEY" ]] && ! api_load_file_info; then
      warn "Could not read file ${TARGET_ID} from the CurseForge API; downloading it without the API."
      TARGET_URLS=("${CF_WEB_DOWNLOAD}/${CF_PROJECT_ID}/files/${TARGET_ID}/download")
    fi
    log "Server pack chosen by CF_SERVER_PACK_FILE_ID: ${TARGET_LABEL}"
    return 0
  fi

  # 2) With an API key: newest server pack, or the one for PACK_VERSION.
  if [[ -n "$CF_API_KEY" ]]; then
    log "Asking the CurseForge API for the server pack (PACK_VERSION=${PACK_VERSION}) ..."
    if api_find_server_pack; then
      return 0
    fi
    keep_installed_or_die "The CurseForge API could not be used (wrong CF_API_KEY, no internet, or no matching server pack)."
    return 0
  fi

  # 3) No API key: built-in default from the image.
  if [[ "${PACK_VERSION,,}" != "latest" ]]; then
    keep_installed_or_die "PACK_VERSION='${PACK_VERSION}' needs CF_API_KEY. Without an API key, set CF_SERVER_PACK_FILE_ID instead."
    return 0
  fi
  use_builtin_default
  log "No CF_API_KEY set: using ${TARGET_LABEL} (file ${TARGET_ID})."
  log "For automatic updates to the newest server pack, set CF_API_KEY."
}

# ------------------------------------------------------------ installation --
progress_monitor() {
  local file="$1" size
  while sleep 20; do
    size="$(stat -c %s "$file" 2>/dev/null || echo 0)"
    log "  ... $((size / 1048576)) MiB downloaded"
  done
}

download_server_pack() {
  local out="$1" url mon
  for url in "${TARGET_URLS[@]}"; do
    rm -f "$out"
    log "Downloading ${url%%\?*}"
    progress_monitor "$out" &
    mon=$!
    if curl -fL -sS --retry 5 --retry-delay 5 --retry-connrefused --connect-timeout 30 -o "$out" "$url"; then
      kill "$mon" 2>/dev/null || true
      wait "$mon" 2>/dev/null || true
      log "Download finished: $(( $(stat -c %s "$out") / 1048576 )) MiB"
      if [[ -n "$TARGET_SHA1" ]]; then
        if [[ "$(sha1sum "$out" | cut -d' ' -f1)" == "${TARGET_SHA1,,}" ]]; then
          log "Checksum OK."
          return 0
        fi
        warn "Checksum mismatch for ${url%%\?*}."
        continue
      fi
      return 0
    fi
    kill "$mon" 2>/dev/null || true
    wait "$mon" 2>/dev/null || true
    warn "Download failed: ${url%%\?*}"
  done
  return 1
}

install_server_pack() {
  local work="${STATE_DIR}/work" zip root f old
  local -a entries
  old="$(installed_label)"
  if [[ -n "$old" ]]; then
    log "Updating server pack: ${old} -> ${TARGET_LABEL}"
  else
    log "Installing server pack: ${TARGET_LABEL}"
  fi

  rm -rf "$work"
  mkdir -p "$work"
  zip="${work}/serverpack.zip"
  download_server_pack "$zip" || die "Could not download the server pack (file ${TARGET_ID})."

  log "Unpacking ..."
  unzip -q "$zip" -d "${work}/extract" || die "The server pack zip is damaged. It will be downloaded again on the next start."
  rm -f "$zip"

  # The pack zip contains one top folder ("NeoTech Reborn Server/").
  root="${work}/extract"
  entries=("$root"/* "$root"/.[!.]*)
  if (( ${#entries[@]} == 1 )) && [[ -d "${entries[0]}" ]]; then
    root="${entries[0]}"
  fi
  [[ -d "${root}/mods" ]] || die "Unexpected server pack layout: no mods/ folder found."

  (cd "$root" && find . -type f -printf '%P\n' | LC_ALL=C sort) >"${work}/manifest.new"

  # Remove files the previous pack version installed that are gone now
  # (old mod jars, old libraries). Files you added yourself are kept.
  if [[ -f "${STATE_DIR}/manifest.txt" ]]; then
    LC_ALL=C comm -23 "${STATE_DIR}/manifest.txt" "${work}/manifest.new" \
      | while IFS= read -r f; do
          if ! is_protected "$f"; then
            rm -f -- "${DATA_DIR:?}/${f}"
          fi
        done
  fi

  # Keep your own copies of protected files.
  for f in "${PROTECTED_FILES[@]}"; do
    if [[ -e "${DATA_DIR}/${f}" ]]; then
      rm -f -- "${root:?}/${f}"
    fi
  done

  # Keep a copy of the pack's world files (datapacks) so a world reset keeps them.
  rm -rf "${STATE_DIR}/pack-world"
  if [[ -d "${root}/world" ]]; then
    cp -R "${root}/world" "${STATE_DIR}/pack-world"
  fi

  log "Copying files into ${DATA_DIR} ..."
  cp -Rf --preserve=timestamps "$root"/. "$DATA_DIR"/

  mv -f "${work}/manifest.new" "${STATE_DIR}/manifest.txt"
  printf '%s\n' "$TARGET_ID" >"${STATE_DIR}/installed_file_id"
  printf '%s\n' "$TARGET_LABEL" >"${STATE_DIR}/installed_label"
  rm -rf "$work"
  log "Server pack ready: ${TARGET_LABEL}"
}

# ----------------------------------------------------------- configuration --
set_property() {
  local file="${DATA_DIR}/server.properties"
  touch "$file"
  KEY="$1" VALUE="$2" LC_ALL=C awk '
    BEGIN { k = ENVIRON["KEY"]; v = ENVIRON["VALUE"]; done = 0 }
    index($0, k "=") == 1 { if (!done) print k "=" v; done = 1; next }
    { print }
    END { if (!done) print k "=" v }
  ' "$file" >"${file}.tmp"
  mv -f "${file}.tmp" "$file"
}

# server.properties is a Java properties file: write non-ASCII characters
# (for example the colour sign) as \uXXXX so every encoding reads them right.
properties_escape() {
  perl -CSA -e '
    my $s = shift;
    $s =~ s/([^\x00-\x7f])/
      my $c = ord($1);
      $c > 0xFFFF
        ? sprintf("\\u%04x\\u%04x", 0xD800 + (($c - 0x10000) >> 10), 0xDC00 + (($c - 0x10000) & 0x3FF))
        : sprintf("\\u%04x", $c)
    /ge;
    print $s;
  ' "$1"
}

# Puts the pack's datapacks back if the world folder was deleted (world reset).
restore_pack_world_files() {
  local level
  [[ -d "${STATE_DIR}/pack-world" ]] || return 0
  level="$(grep -E '^level-name=' "${DATA_DIR}/server.properties" 2>/dev/null | tail -n1 | cut -d= -f2- || true)"
  level="$(trim "${level:-world}")"
  [[ -n "$level" && "$level" != *..* ]] || level="world"
  mkdir -p "${DATA_DIR}/${level}"
  cp -Rn "${STATE_DIR}/pack-world"/. "${DATA_DIR}/${level}"/ 2>/dev/null || true
}

configure_server() {
  restore_pack_world_files
  printf '# Written by the container from the variable EULA.\n# https://aka.ms/MinecraftEULA\neula=true\n' \
    >"${DATA_DIR}/eula.txt"
  set_property server-port "$SERVER_PORT"
  set_property max-players "$MAX_PLAYERS"
  if [[ -n "$MOTD" ]]; then
    set_property motd "$(properties_escape "$MOTD")"
  fi
  log "server.properties: server-port=${SERVER_PORT}, max-players=${MAX_PLAYERS}${MOTD:+, motd=${MOTD}}"
}

format_uuid() {
  local h="${1//-/}"
  printf '%s-%s-%s-%s-%s' "${h:0:8}" "${h:8:4}" "${h:12:4}" "${h:16:4}" "${h:20:12}"
}

# UUID that the server uses for a player when online-mode=false.
offline_uuid() {
  local h b6 b8
  h="$(printf 'OfflinePlayer:%s' "$1" | md5sum | cut -c1-32)"
  b6="$(printf '%02x' $(( (16#${h:12:2} & 0x0f) | 0x30 )))"
  b8="$(printf '%02x' $(( (16#${h:16:2} & 0x3f) | 0x80 )))"
  format_uuid "${h:0:12}${b6}${h:14:2}${b8}${h:18:14}"
}

# Prints "<uuid> <name>" of a Mojang account.
mojang_lookup() {
  local json id
  json="$(curl -fsS --connect-timeout 10 --max-time 20 "https://api.mojang.com/users/profiles/minecraft/$1" 2>/dev/null)" \
    || json="$(curl -fsS --connect-timeout 10 --max-time 20 "https://api.minecraftservices.com/minecraft/profile/lookup/name/$1" 2>/dev/null)" \
    || return 1
  id="$(jq -r '.id // empty' <<<"$json")"
  [[ ${#id} -eq 32 ]] || return 1
  printf '%s %s' "$(format_uuid "$id")" "$(jq -r '.name' <<<"$json")"
}

PENDING_CONSOLE_COMMANDS=()

apply_ops() {
  local ops_file="${DATA_DIR}/ops.json" online name uuid real entry
  local -a names
  [[ -n "$(trim "$OPS")" ]] || return 0
  if [[ ! -s "$ops_file" ]] || ! jq -e 'type == "array"' "$ops_file" >/dev/null 2>&1; then
    echo '[]' >"$ops_file"
  fi
  online="$(grep -E '^online-mode=' "${DATA_DIR}/server.properties" 2>/dev/null | tail -n1 | cut -d= -f2 || true)"

  IFS=', ' read -ra names <<<"$(tr '\n;' ',,' <<<"$OPS")"
  for name in "${names[@]}"; do
    name="$(trim "$name")"
    [[ -n "$name" ]] || continue
    if [[ ! "$name" =~ ^[A-Za-z0-9_]{2,16}$ ]]; then
      warn "OPS: '${name}' is not a valid Minecraft name, skipped."
      continue
    fi
    if jq -e --arg n "$name" 'any(.[]; (.name | ascii_downcase) == ($n | ascii_downcase))' "$ops_file" >/dev/null; then
      continue
    fi
    if [[ "$online" == "false" ]]; then
      uuid="$(offline_uuid "$name")"
      real="$name"
    elif entry="$(mojang_lookup "$name")"; then
      uuid="${entry%% *}"
      real="${entry#* }"
    else
      warn "OPS: could not look up '${name}' at Mojang; the server will run 'op ${name}' after it has started."
      PENDING_CONSOLE_COMMANDS+=("op ${name}")
      continue
    fi
    jq --arg u "$uuid" --arg n "$real" \
      '. + [{uuid: $u, name: $n, level: 4, bypassesPlayerLimit: false}]' \
      "$ops_file" >"${ops_file}.tmp"
    mv -f "${ops_file}.tmp" "$ops_file"
    log "OPS: ${real} is now an operator."
  done
}

# ----------------------------------------------------------------- running --
SERVER_PID=""

find_unix_args() {
  local f=""
  if [[ -f run.sh ]]; then
    f="$(grep -oE 'libraries/net/neoforged/neoforge/[^ ]+/unix_args\.txt' run.sh | head -n1 || true)"
  fi
  if [[ -z "$f" || ! -f "$f" ]]; then
    f="$(printf '%s\n' libraries/net/neoforged/neoforge/*/unix_args.txt | sort -V | tail -n1)"
  fi
  [[ -n "$f" && -f "$f" ]] || return 1
  printf '%s' "$f"
}

send_after_start() {
  (
    for _ in $(seq 1 360); do
      if port_open; then
        for c in "$@"; do
          printf '%s\n' "$c" >"$CONSOLE_FIFO"
        done
        exit 0
      fi
      sleep 10
    done
  ) &
}

# shellcheck disable=SC2329  # called through "trap on_stop TERM INT"
on_stop() {
  [[ -n "$SERVER_PID" ]] || exit 0
  if port_open; then
    log "Stop requested: saving the world and stopping the server ..."
    printf 'stop\n' >&3 || kill -TERM "$SERVER_PID" 2>/dev/null || true
  else
    log "Stop requested while the server is still starting: stopping Java ..."
    kill -TERM "$SERVER_PID" 2>/dev/null || true
  fi
}

run_server() {
  local unix_args line rc
  local -a pack_args=() user_args=()
  cd "$DATA_DIR"
  unix_args="$(find_unix_args)" || die "NeoForge start files not found (libraries/net/neoforged/neoforge/*/unix_args.txt)."

  # GC flags from the pack's user_jvm_args.txt, without its -Xms/-Xmx.
  # JVM_OPTS comes last, so it overrides any of them.
  if [[ -f user_jvm_args.txt ]]; then
    while IFS= read -r line || [[ -n "$line" ]]; do
      line="$(trim "${line%%#*}")"
      [[ -n "$line" ]] || continue
      [[ "$line" == -Xms* || "$line" == -Xmx* ]] && continue
      pack_args+=("$line")
    done <user_jvm_args.txt
  fi
  read -ra user_args <<<"$JVM_OPTS"

  # Console input through a named pipe, so "mc-cmd <command>" works.
  rm -f "$CONSOLE_FIFO"
  mkfifo "$CONSOLE_FIFO"
  exec 3<>"$CONSOLE_FIFO"

  log "Java: $(java -version 2>&1 | head -n1)"
  log "JVM options: ${user_args[*]}"
  log "Starting NeoTech Reborn ($(installed_label)) ..."

  trap on_stop TERM INT
  java "${pack_args[@]}" "${user_args[@]}" "@${unix_args}" nogui <&3 &
  SERVER_PID=$!

  if (( ${#PENDING_CONSOLE_COMMANDS[@]} > 0 )); then
    send_after_start "${PENDING_CONSOLE_COMMANDS[@]}"
  fi

  rc=0
  wait "$SERVER_PID" || rc=$?
  while kill -0 "$SERVER_PID" 2>/dev/null; do
    rc=0
    wait "$SERVER_PID" || rc=$?
  done
  log "Server stopped (exit code ${rc})."
  exit "$rc"
}

# -------------------------------------------------------------------- main --
main() {
  if [[ "$(id -u)" == "0" && -z "${NEOTECH_PRIVILEGES_DROPPED:-}" ]]; then
    drop_privileges "$@"
  fi
  umask "$UMASK"

  log "NeoTech Reborn server container (user $(id -u):$(id -g))"
  validate_settings
  mkdir -p "$STATE_DIR"
  [[ -w "$DATA_DIR" ]] || die "${DATA_DIR} is not writable for user ${PUID}:${PGID}."

  select_server_pack
  if [[ "$TARGET_ID" != "$(installed_id)" ]]; then
    install_server_pack
  else
    log "Server pack is up to date: $(installed_label) (file ${TARGET_ID})."
  fi

  configure_server
  apply_ops
  run_server
}

main "$@"
