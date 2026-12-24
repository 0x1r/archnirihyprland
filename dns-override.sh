#!/usr/bin/env bash
# Temporarily override DNS and restore the original configuration cleanly.
# Supports NetworkManager (default on Arch/CachyOS), systemd-resolved, and /etc/resolv.conf.
#
# Usage:
#   ./dns-override.sh set [cloudflare|google|quad9|adguard | <ip1> [ip2 ...]] [--backend auto|nm|resolved|resolvconf] [--conn <name|uuid>]
#   ./dns-override.sh restore [--conn <name|uuid>]
#   ./dns-override.sh status
set -euo pipefail

STATE_DIR="/var/lib/dns-override"
STATE_FILE="${STATE_DIR}/state.env"
BACKUP_RESOLV="${STATE_DIR}/resolv.conf.bak"
RESOLVED_DROPIN_DIR="/etc/systemd/resolved.conf.d"
RESOLVED_DROPIN="${RESOLVED_DROPIN_DIR}/99-dns-override.conf"

info() { echo -e "\n\033[1;34m==>\033[0m \033[1m$*\033[0m"; }
warn() { echo -e "\033[1;33m[WARN]\033[0m $*" >&2; }
err()  { echo -e "\033[1;31m[ERROR]\033[0m $*" >&2; exit 1; }

[[ $EUID -ne 0 ]] || err "Run as your normal user (uses sudo)."

usage() {
  cat <<EOF
Usage:
  $0 set [preset | <ip>...] [options]   Override DNS (default preset: cloudflare)
  $0 restore [options]                 Restore the original DNS configuration
  $0 status                            Show current DNS configuration and override state

Presets:
  cloudflare   1.1.1.1, 1.0.0.1        (IPv6: 2606:4700:4700::1111, 2606:4700:4700::1001)
  google       8.8.8.8, 8.8.4.4        (IPv6: 2001:4860:4860::8888, 2001:4860:4860::8844)
  quad9        9.9.9.9, 149.112.112.112 (IPv6: 2620:fe::fe, 2620:fe::9)
  adguard      94.140.14.14, 94.140.15.15 (IPv6: 2a10:50c0::ad1:ff, 2a10:50c0::ad2:ff)

Options:
  --backend auto|nm|resolved|resolvconf   Force a DNS backend (default: auto)
  --conn <name|uuid>                      Target a specific NetworkManager connection
  -h, --help                              Show this help message

Examples:
  $0 set                       # Override with Cloudflare DNS
  $0 set quad9                 # Override with Quad9 DNS
  $0 set 1.1.1.1 8.8.8.8       # Override with custom DNS servers
  $0 restore                   # Restore original DNS settings
  $0 status                    # Inspect active DNS and backup state
EOF
}

is_valid_ipv4() {
  local ip="$1"
  local IFS='.'
  local -a octets
  [[ "$ip" =~ ^[0-9]{1,3}(\.[0-9]{1,3}){3}$ ]] || return 1
  read -r -a octets <<< "$ip"
  for o in "${octets[@]}"; do
    (( 10#$o >= 0 && 10#$o <= 255 )) || return 1
  done
  return 0
}

is_valid_ipv6() {
  local ip="$1"
  # Basic structural check covering standard and compressed IPv6 addresses
  [[ "$ip" == *:* && "$ip" =~ ^[0-9a-fA-F:]+$ ]] || return 1
  [[ "$ip" != *:::* ]] || return 1
  local double_colons
  double_colons=$(grep -o "::" <<< "$ip" | wc -l)
  (( double_colons <= 1 )) || return 1
  return 0
}

normalize_dns_list() {
  # Convert nmcli multi-value separators (comma, pipe) to single spaces
  tr ',|' '  ' <<< "${1:-}" | xargs
}

flush_caches_if_needed() {
  if command -v resolvectl &>/dev/null && systemctl is-active --quiet systemd-resolved 2>/dev/null; then
    sudo resolvectl flush-caches 2>/dev/null || true
  fi
}

get_default_dev() {
  ip route show default 2>/dev/null | awk '/default/ {print $5; exit}'
}

detect_nm_conn() {
  local target="${1:-}"
  if [[ -n "$target" ]]; then
    local uuid dev
    uuid="$(nmcli -g connection.uuid connection show "$target" 2>/dev/null || true)"
    [[ -n "$uuid" ]] || err "NetworkManager connection not found: $target"
    dev="$(nmcli -g GENERAL.DEVICES connection show uuid "$uuid" 2>/dev/null | head -n1 || true)"
    echo "${uuid}|${dev}"
    return 0
  fi

  local default_dev uuid
  default_dev="$(get_default_dev)"
  if [[ -n "$default_dev" ]]; then
    uuid="$(nmcli -t -f UUID,DEVICE connection show --active 2>/dev/null | awk -F: -v d="$default_dev" '$2 == d {print $1; exit}')"
    if [[ -n "$uuid" ]]; then
      echo "${uuid}|${default_dev}"
      return 0
    fi
  fi

  # Fallback: first active non-virtual connection with a real device
  local line dev
  while IFS=: read -r uuid dev _type; do
    [[ -n "$uuid" && -n "$dev" && "$dev" != "lo" && "$dev" != virbr* && "$dev" != docker* && "$dev" != br-* ]] || continue
    echo "${uuid}|${dev}"
    return 0
  done < <(nmcli -t -f UUID,DEVICE,TYPE connection show --active 2>/dev/null || true)

  return 1
}

detect_backend() {
  local requested="${1:-auto}"
  local target_conn="${2:-}"
  case "$requested" in
    nm|resolved|resolvconf)
      echo "$requested"
      return 0
      ;;
    auto)
      if command -v nmcli &>/dev/null && systemctl is-active --quiet NetworkManager 2>/dev/null; then
        if detect_nm_conn "$target_conn" &>/dev/null; then
          echo "nm"
          return 0
        fi
      fi
      if command -v resolvectl &>/dev/null && systemctl is-active --quiet systemd-resolved 2>/dev/null; then
        echo "resolved"
        return 0
      fi
      echo "resolvconf"
      return 0
      ;;
    *)
      err "Unknown backend: $requested (expected auto, nm, resolved, or resolvconf)"
      ;;
  esac
}

load_state() {
  ST_BACKEND=""
  ST_NM_UUID=""
  ST_NM_DEV=""
  ST_IPV4_DNS=""
  ST_IPV4_IGNORE_AUTO=""
  ST_IPV4_METHOD=""
  ST_IPV6_DNS=""
  ST_IPV6_IGNORE_AUTO=""
  ST_IPV6_METHOD=""
  ST_RESOLV_TYPE=""
  ST_RESOLV_TARGET=""
  ST_APPLIED_DNS=""

  [[ -f "$STATE_FILE" ]] || return 1
  local key val
  while IFS='=' read -r key val; do
    case "$key" in
      BACKEND)          ST_BACKEND="$val" ;;
      NM_UUID)          ST_NM_UUID="$val" ;;
      NM_DEV)           ST_NM_DEV="$val" ;;
      IPV4_DNS)         ST_IPV4_DNS="$val" ;;
      IPV4_IGNORE_AUTO) ST_IPV4_IGNORE_AUTO="$val" ;;
      IPV4_METHOD)      ST_IPV4_METHOD="$val" ;;
      IPV6_DNS)         ST_IPV6_DNS="$val" ;;
      IPV6_IGNORE_AUTO) ST_IPV6_IGNORE_AUTO="$val" ;;
      IPV6_METHOD)      ST_IPV6_METHOD="$val" ;;
      RESOLV_TYPE)      ST_RESOLV_TYPE="$val" ;;
      RESOLV_TARGET)    ST_RESOLV_TARGET="$val" ;;
      APPLIED_DNS)      ST_APPLIED_DNS="$val" ;;
    esac
  done < "$STATE_FILE"
  return 0
}

write_state() {
  local content="$1"
  sudo install -d -m 755 "$STATE_DIR"
  printf '%s\n' "$content" | sudo tee "$STATE_FILE" >/dev/null
  sudo chmod 644 "$STATE_FILE"
}

apply_nm_connection() {
  local uuid="$1" dev="$2"
  if [[ -n "$dev" ]]; then
    if sudo nmcli device reapply "$dev" &>/dev/null; then
      return 0
    fi
  fi
  sudo nmcli connection up uuid "$uuid" >/dev/null
}

show_active_dns() {
  info "Active DNS status:"
  if command -v resolvectl &>/dev/null && systemctl is-active --quiet systemd-resolved 2>/dev/null; then
    resolvectl dns 2>/dev/null | sed 's/^/  /' || true
  fi
  if [[ -e /etc/resolv.conf ]]; then
    echo "  /etc/resolv.conf:"
    grep -E '^\s*(nameserver|search|domain)\b' /etc/resolv.conf 2>/dev/null | sed 's/^/    /' || echo "    (no nameserver lines)"
  fi
}

cmd_set() {
  local backend_req="auto"
  local target_conn=""
  local -a raw_args=()

  while [[ $# -gt 0 ]]; do
    case "$1" in
      --backend)
        [[ $# -ge 2 ]] || err "--backend requires a value"
        backend_req="$2"
        shift 2
        ;;
      --conn)
        [[ $# -ge 2 ]] || err "--conn requires a value"
        target_conn="$2"
        shift 2
        ;;
      -h|--help)
        usage
        exit 0
        ;;
      -*)
        err "Unknown option: $1"
        ;;
      *)
        raw_args+=("$1")
        shift
        ;;
    esac
  done

  local -a ipv4_servers=()
  local -a ipv6_servers=()

  if [[ ${#raw_args[@]} -eq 0 ]]; then
    raw_args=("cloudflare")
  fi

  if [[ ${#raw_args[@]} -eq 1 ]]; then
    case "${raw_args[0],,}" in
      cloudflare|cf)
        ipv4_servers=("1.1.1.1" "1.0.0.1")
        ipv6_servers=("2606:4700:4700::1111" "2606:4700:4700::1001")
        ;;
      google)
        ipv4_servers=("8.8.8.8" "8.8.4.4")
        ipv6_servers=("2001:4860:4860::8888" "2001:4860:4860::8844")
        ;;
      quad9)
        ipv4_servers=("9.9.9.9" "149.112.112.112")
        ipv6_servers=("2620:fe::fe" "2620:fe::9")
        ;;
      adguard)
        ipv4_servers=("94.140.14.14" "94.140.15.15")
        ipv6_servers=("2a10:50c0::ad1:ff" "2a10:50c0::ad2:ff")
        ;;
      *)
        if is_valid_ipv4 "${raw_args[0]}"; then
          ipv4_servers=("${raw_args[0]}")
        elif is_valid_ipv6 "${raw_args[0]}"; then
          ipv6_servers=("${raw_args[0]}")
        else
          err "Unknown preset or invalid IP address: ${raw_args[0]}"
        fi
        ;;
    esac
  else
    for s in "${raw_args[@]}"; do
      if is_valid_ipv4 "$s"; then
        ipv4_servers+=("$s")
      elif is_valid_ipv6 "$s"; then
        ipv6_servers+=("$s")
      else
        err "Invalid IP address: $s"
      fi
    done
  fi

  local all_servers="${ipv4_servers[*]:-}${ipv6_servers[*]:+ ${ipv6_servers[*]}}"
  all_servers="$(xargs <<< "$all_servers")"

  local backend
  backend="$(detect_backend "$backend_req" "$target_conn")"

  local already_saved=0
  if load_state; then
    already_saved=1
    if [[ "$ST_BACKEND" != "$backend" ]]; then
      err "An override is already active using backend '${ST_BACKEND}'. Run '$0 restore' first."
    fi
  fi

  case "$backend" in
    nm)
      command -v nmcli &>/dev/null || err "nmcli is not installed."
      local conn_info uuid dev
      conn_info="$(detect_nm_conn "$target_conn")" || err "No active NetworkManager connection found."
      uuid="${conn_info%%|*}"
      dev="${conn_info#*|}"

      local conn_name
      conn_name="$(nmcli -g connection.id connection show uuid "$uuid")"

      local -a nm_args=()
      local v4_method v6_method
      v4_method="$(nmcli -g ipv4.method connection show uuid "$uuid")"
      v6_method="$(nmcli -g ipv6.method connection show uuid "$uuid")"

      if [[ "$v4_method" != "disabled" && "$v4_method" != "ignore" ]]; then
        nm_args+=(ipv4.ignore-auto-dns yes ipv4.dns "${ipv4_servers[*]:-}")
      fi
      if [[ "$v6_method" != "disabled" && "$v6_method" != "ignore" ]]; then
        nm_args+=(ipv6.ignore-auto-dns yes ipv6.dns "${ipv6_servers[*]:-}")
      fi

      if [[ ${#nm_args[@]} -eq 0 ]]; then
        err "Connection '${conn_name}' has both IPv4 and IPv6 disabled/ignored."
      fi
      if [[ ${#ipv4_servers[@]} -eq 0 && ( "$v6_method" == "disabled" || "$v6_method" == "ignore" ) ]]; then
        err "Connection '${conn_name}' has IPv6 disabled/ignored, but no IPv4 DNS servers were provided."
      fi
      if [[ ${#ipv6_servers[@]} -eq 0 && ( "$v4_method" == "disabled" || "$v4_method" == "ignore" ) ]]; then
        err "Connection '${conn_name}' has IPv4 disabled/ignored, but no IPv6 DNS servers were provided."
      fi

      if [[ $already_saved -eq 0 ]]; then
        local orig_v4_dns orig_v4_ignore orig_v6_dns orig_v6_ignore
        orig_v4_dns="$(normalize_dns_list "$(nmcli -g ipv4.dns connection show uuid "$uuid")")"
        orig_v4_ignore="$(nmcli -g ipv4.ignore-auto-dns connection show uuid "$uuid")"
        orig_v6_dns="$(normalize_dns_list "$(nmcli -g ipv6.dns connection show uuid "$uuid")")"
        orig_v6_ignore="$(nmcli -g ipv6.ignore-auto-dns connection show uuid "$uuid")"

        write_state "BACKEND=nm
NM_UUID=${uuid}
NM_DEV=${dev}
IPV4_DNS=${orig_v4_dns}
IPV4_IGNORE_AUTO=${orig_v4_ignore:-no}
IPV4_METHOD=${v4_method}
IPV6_DNS=${orig_v6_dns}
IPV6_IGNORE_AUTO=${orig_v6_ignore:-no}
IPV6_METHOD=${v6_method}
APPLIED_DNS=${all_servers}"
      else
        if [[ "$ST_NM_UUID" != "$uuid" ]]; then
          err "An override is already active for connection UUID '${ST_NM_UUID}'. Run '$0 restore' first."
        fi
        # Update only APPLIED_DNS while keeping original saved values intact
        write_state "BACKEND=${ST_BACKEND}
NM_UUID=${ST_NM_UUID}
NM_DEV=${ST_NM_DEV}
IPV4_DNS=${ST_IPV4_DNS}
IPV4_IGNORE_AUTO=${ST_IPV4_IGNORE_AUTO}
IPV4_METHOD=${ST_IPV4_METHOD}
IPV6_DNS=${ST_IPV6_DNS}
IPV6_IGNORE_AUTO=${ST_IPV6_IGNORE_AUTO}
IPV6_METHOD=${ST_IPV6_METHOD}
APPLIED_DNS=${all_servers}"
      fi

      info "Overriding DNS via NetworkManager on '${conn_name}' (${dev:-no device}) -> ${all_servers}"
      sudo nmcli connection modify uuid "$uuid" "${nm_args[@]}"
      apply_nm_connection "$uuid" "$dev"
      flush_caches_if_needed
      ;;

    resolved)
      systemctl is-active --quiet systemd-resolved 2>/dev/null || err "systemd-resolved is not active."
      write_state "BACKEND=resolved
APPLIED_DNS=${all_servers}"

      info "Overriding DNS via systemd-resolved drop-in -> ${all_servers}"
      sudo install -d -m 755 "$RESOLVED_DROPIN_DIR"
      sudo tee "$RESOLVED_DROPIN" >/dev/null <<EOF
# Managed by dns-override.sh — remove via: ./dns-override.sh restore
[Resolve]
DNS=${all_servers}
FallbackDNS=
Domains=~.
EOF
      sudo systemctl restart systemd-resolved
      flush_caches_if_needed
      ;;

    resolvconf)
      if command -v lsattr &>/dev/null && [[ -f /etc/resolv.conf && ! -L /etc/resolv.conf ]]; then
        if lsattr /etc/resolv.conf 2>/dev/null | awk '{print $1}' | grep -q 'i'; then
          err "/etc/resolv.conf is immutable (chattr +i). Unlock it first with: sudo chattr -i /etc/resolv.conf"
        fi
      fi

      if [[ $already_saved -eq 0 ]]; then
        sudo install -d -m 755 "$STATE_DIR"
        if [[ -L /etc/resolv.conf ]]; then
          local target
          target="$(readlink /etc/resolv.conf)"
          write_state "BACKEND=resolvconf
RESOLV_TYPE=symlink
RESOLV_TARGET=${target}
APPLIED_DNS=${all_servers}"
        elif [[ -f /etc/resolv.conf ]]; then
          sudo cp -a /etc/resolv.conf "$BACKUP_RESOLV"
          write_state "BACKEND=resolvconf
RESOLV_TYPE=file
APPLIED_DNS=${all_servers}"
        else
          write_state "BACKEND=resolvconf
RESOLV_TYPE=missing
APPLIED_DNS=${all_servers}"
        fi
      else
        write_state "BACKEND=resolvconf
RESOLV_TYPE=${ST_RESOLV_TYPE}
RESOLV_TARGET=${ST_RESOLV_TARGET}
APPLIED_DNS=${all_servers}"
      fi

      info "Overriding /etc/resolv.conf -> ${all_servers}"
      warn "Note: DHCP clients or NetworkManager may overwrite /etc/resolv.conf on renewal."
      {
        echo "# Managed by dns-override.sh — restore via: ./dns-override.sh restore"
        for s in ${all_servers}; do
          echo "nameserver ${s}"
        done
      } | sudo tee /etc/resolv.conf >/dev/null
      flush_caches_if_needed
      ;;
  esac

  show_active_dns
  echo -e "\nRun \033[1m$0 restore\033[0m when you want to revert back."
}

cmd_restore() {
  local target_conn=""
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --conn)
        [[ $# -ge 2 ]] || err "--conn requires a value"
        target_conn="$2"
        shift 2
        ;;
      -h|--help)
        usage
        exit 0
        ;;
      *)
        err "Unknown option: $1"
        ;;
    esac
  done

  if ! load_state; then
    warn "No saved override state found at ${STATE_FILE}."
    # Safe best-effort cleanup if drop-in exists or NM user explicitly wants reset
    if [[ -f "$RESOLVED_DROPIN" ]]; then
      info "Removing leftover ${RESOLVED_DROPIN}..."
      sudo rm -f "$RESOLVED_DROPIN"
      sudo rmdir --ignore-fail-on-non-empty "$RESOLVED_DROPIN_DIR" 2>/dev/null || true
      sudo systemctl restart systemd-resolved 2>/dev/null || true
      flush_caches_if_needed
      show_active_dns
      return 0
    fi
    if command -v nmcli &>/dev/null && systemctl is-active --quiet NetworkManager 2>/dev/null; then
      local conn_info uuid dev conn_name
      if conn_info="$(detect_nm_conn "$target_conn" 2>/dev/null)"; then
        uuid="${conn_info%%|*}"
        dev="${conn_info#*|}"
        conn_name="$(nmcli -g connection.id connection show uuid "$uuid")"
        info "Resetting '${conn_name}' back to automatic DNS (DHCP)..."
        local -a nm_args=()
        local v4_method v6_method
        v4_method="$(nmcli -g ipv4.method connection show uuid "$uuid")"
        v6_method="$(nmcli -g ipv6.method connection show uuid "$uuid")"
        if [[ "$v4_method" != "disabled" && "$v4_method" != "ignore" ]]; then
          nm_args+=(ipv4.ignore-auto-dns no ipv4.dns "")
        fi
        if [[ "$v6_method" != "disabled" && "$v6_method" != "ignore" ]]; then
          nm_args+=(ipv6.ignore-auto-dns no ipv6.dns "")
        fi
        if [[ ${#nm_args[@]} -gt 0 ]]; then
          sudo nmcli connection modify uuid "$uuid" "${nm_args[@]}"
          apply_nm_connection "$uuid" "$dev"
          flush_caches_if_needed
        fi
        show_active_dns
        return 0
      fi
    fi
    err "Nothing to restore."
  fi

  case "$ST_BACKEND" in
    nm)
      command -v nmcli &>/dev/null || err "nmcli is not installed."
      local uuid="$ST_NM_UUID"
      local dev="$ST_NM_DEV"
      local conn_name
      conn_name="$(nmcli -g connection.id connection show uuid "$uuid" 2>/dev/null || echo "$uuid")"
      info "Restoring NetworkManager DNS on '${conn_name}'..."

      local -a nm_args=()
      if [[ "$ST_IPV4_METHOD" != "disabled" && "$ST_IPV4_METHOD" != "ignore" ]]; then
        nm_args+=(
          ipv4.ignore-auto-dns "${ST_IPV4_IGNORE_AUTO:-no}"
          ipv4.dns "${ST_IPV4_DNS}"
        )
      fi
      if [[ "$ST_IPV6_METHOD" != "disabled" && "$ST_IPV6_METHOD" != "ignore" ]]; then
        nm_args+=(
          ipv6.ignore-auto-dns "${ST_IPV6_IGNORE_AUTO:-no}"
          ipv6.dns "${ST_IPV6_DNS}"
        )
      fi

      if [[ ${#nm_args[@]} -gt 0 ]]; then
        sudo nmcli connection modify uuid "$uuid" "${nm_args[@]}"
      fi
      # Only reapply if connection is currently active
      if nmcli -t -f UUID connection show --active 2>/dev/null | grep -qxF "$uuid"; then
        apply_nm_connection "$uuid" "$dev"
      else
        warn "Connection '${conn_name}' is not currently active; saved settings restored for next connect."
      fi
      flush_caches_if_needed
      ;;

    resolved)
      info "Removing systemd-resolved DNS override drop-in..."
      sudo rm -f "$RESOLVED_DROPIN"
      sudo rmdir --ignore-fail-on-non-empty "$RESOLVED_DROPIN_DIR" 2>/dev/null || true
      sudo systemctl restart systemd-resolved
      flush_caches_if_needed
      ;;

    resolvconf)
      info "Restoring original /etc/resolv.conf..."
      case "$ST_RESOLV_TYPE" in
        symlink)
          sudo ln -sf "$ST_RESOLV_TARGET" /etc/resolv.conf
          ;;
        file)
          [[ -f "$BACKUP_RESOLV" ]] || err "Backup file missing: ${BACKUP_RESOLV}"
          sudo cp -a "$BACKUP_RESOLV" /etc/resolv.conf
          sudo rm -f "$BACKUP_RESOLV"
          ;;
        missing)
          sudo rm -f /etc/resolv.conf
          ;;
        *)
          err "Unknown backup type: ${ST_RESOLV_TYPE}"
          ;;
      esac
      flush_caches_if_needed
      ;;

    *)
      err "Unknown backend in state file: ${ST_BACKEND}"
      ;;
  esac

  sudo rm -f "$STATE_FILE"
  sudo rmdir --ignore-fail-on-non-empty "$STATE_DIR" 2>/dev/null || true

  info "DNS restored to original settings."
  show_active_dns
}

cmd_status() {
  if load_state; then
    info "DNS override is ACTIVE"
    echo "  Backend:     ${ST_BACKEND}"
    echo "  Applied DNS: ${ST_APPLIED_DNS}"
    if [[ "$ST_BACKEND" == "nm" ]]; then
      local conn_name
      conn_name="$(nmcli -g connection.id connection show uuid "$ST_NM_UUID" 2>/dev/null || echo "$ST_NM_UUID")"
      echo "  Connection:  ${conn_name} (${ST_NM_DEV:-no device})"
      echo "  Saved IPv4:  dns='${ST_IPV4_DNS:-<auto>}' ignore-auto-dns='${ST_IPV4_IGNORE_AUTO}'"
      echo "  Saved IPv6:  dns='${ST_IPV6_DNS:-<auto>}' ignore-auto-dns='${ST_IPV6_IGNORE_AUTO}'"
    elif [[ "$ST_BACKEND" == "resolvconf" ]]; then
      echo "  Saved type:  ${ST_RESOLV_TYPE}${ST_RESOLV_TARGET:+ -> ${ST_RESOLV_TARGET}}"
    fi
  else
    info "No dns-override.sh override is active."
  fi

  if [[ -L /etc/resolv.conf ]]; then
    echo "  resolv.conf: symlink -> $(readlink /etc/resolv.conf)"
  elif [[ -f /etc/resolv.conf ]]; then
    echo "  resolv.conf: regular file"
  fi

  show_active_dns
}

case "${1:-}" in
  set)
    shift
    cmd_set "$@"
    ;;
  restore|reset|fix)
    shift
    cmd_restore "$@"
    ;;
  status)
    cmd_status
    ;;
  -h|--help)
    usage
    ;;
  "")
    usage
    exit 1
    ;;
  *)
    err "Unknown command: $1 (try '$0 --help')"
    ;;
esac
