#!/usr/bin/env bash
# Graphite GRUB theme installer (target: Ubuntu 26.04)
set -Eeuo pipefail

readonly THEME_NAME="Graphite"
readonly SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly THEME_ROOT="/boot/grub/themes"       # Ubuntu's GRUB reads themes from /boot
readonly THEME_DIR="${THEME_ROOT}/${THEME_NAME}"
readonly GRUB_DEFAULT_FILE="/etc/default/grub"
readonly GRUB_BACKUP="/etc/default/grub.bak"
readonly GRUB_CFG_OUT="/boot/grub/grub.cfg"
readonly SCREEN_VARIANTS=("1080p" "2k" "4k")
declare -A GFXMODE=([1080p]="1920x1080" [2k]="2560x1440" [4k]="3840x2160")

info() { printf '\e[1;36m[i]\e[0m %s\n' "$*"; }
ok()   { printf '\e[1;32m[ok]\e[0m %s\n' "$*"; }
warn() { printf '\e[1;33m[!]\e[0m %s\n' "$*" >&2; }
err()  { printf '\e[1;31m[x]\e[0m %s\n' "$*" >&2; }
die()  { err "$*"; exit 1; }

trap 'err "Failed at line ${LINENO}: ${BASH_COMMAND}"' ERR

usage() {
  cat <<EOF
Usage: ${0##*/} [OPTIONS]

Options:
  -s, --screen VARIANT...  Screen variant: 1080p (default), 2k, or 4k
  -r, --remove             Remove the theme and restore the original GRUB config
  -h, --help               Show this help
EOF
}

elevate() {
  if [[ $EUID -ne 0 ]]; then
    command -v sudo >/dev/null || die "sudo not found. Run this script as root."
    info "Root privileges are needed. Re-running with sudo..."
    exec sudo bash "$0" "$@"
  fi
}

check_sources() {
  local screen="$1" path
  local -a paths=(
    "${SCRIPT_DIR}/config/theme-${screen}.txt"
    "${SCRIPT_DIR}/backgrounds/${screen}/wave-dark.png"
    "${SCRIPT_DIR}/assets/logos/${screen}"
    "${SCRIPT_DIR}/assets/assets/${screen}"
  )
  for path in "${paths[@]}"; do
    [[ -e "$path" ]] || die "Missing from repo: ${path#"$SCRIPT_DIR"/}. Is install.sh in the grub2 folder?"
  done
  compgen -G "${SCRIPT_DIR}/common/*.pf2" >/dev/null || die "Missing common/*.pf2 fonts"
  compgen -G "${SCRIPT_DIR}/common/*.png" >/dev/null || die "Missing common/*.png images"
}

backup_grub_config() {
  [[ -f "$GRUB_BACKUP" ]] || cp -a "$GRUB_DEFAULT_FILE" "$GRUB_BACKUP"
}

# Make sure the file ends with a newline so appended lines start on their own line
ensure_trailing_newline() {
  if [[ -s "$GRUB_DEFAULT_FILE" && -n "$(tail -c1 "$GRUB_DEFAULT_FILE")" ]]; then
    printf '\n' >> "$GRUB_DEFAULT_FILE"
  fi
}

# Remove any active or commented line for KEY, then append KEY=VALUE on its own line
set_grub_var() {
  local key="$1" value="$2"
  sed -i -E "/^#?[[:space:]]*${key}=/d" "$GRUB_DEFAULT_FILE"
  ensure_trailing_newline
  printf '%s=%s\n' "$key" "$value" >> "$GRUB_DEFAULT_FILE"
}

check_grub_overrides() {
  local f
  for f in /etc/default/grub.d/*.cfg; do
    [[ -e "$f" ]] || continue
    if grep -qE '^[[:space:]]*GRUB_(THEME|GFXMODE)=' "$f"; then
      warn "$f also sets GRUB_THEME or GRUB_GFXMODE and may override this theme."
    fi
  done
}

install_theme() {
  local screen="$1"
  check_sources "$screen"
  info "Installing ${THEME_NAME} (${screen}) to ${THEME_DIR}"

  rm -rf "$THEME_DIR"
  mkdir -p "${THEME_DIR}/icons"
  cp -f "${SCRIPT_DIR}"/common/*.png "${SCRIPT_DIR}"/common/*.pf2 "${THEME_DIR}/"
  cp -f "${SCRIPT_DIR}/config/theme-${screen}.txt" "${THEME_DIR}/theme.txt"
  cp -f "${SCRIPT_DIR}/backgrounds/${screen}/wave-dark.png" "${THEME_DIR}/background.png"
  cp -rf "${SCRIPT_DIR}/assets/logos/${screen}/." "${THEME_DIR}/icons/"
  cp -f "${SCRIPT_DIR}/assets/assets/${screen}/"*.png "${THEME_DIR}/"
  ok "Theme files copied"
}

configure_grub() {
  local screen="$1"
  info "Updating ${GRUB_DEFAULT_FILE}"
  backup_grub_config

  set_grub_var GRUB_THEME "\"${THEME_DIR}/theme.txt\""
  set_grub_var GRUB_GFXMODE "${GFXMODE[$screen]},auto"

  # The graphical terminal is required for the theme to show
  sed -i -E 's/^(GRUB_TERMINAL(_OUTPUT)?=.*console.*)$/#\1/' "$GRUB_DEFAULT_FILE"

  check_grub_overrides
  ok "Config updated (backup: ${GRUB_BACKUP})"
}

update_grub() {
  info "Regenerating GRUB config..."
  if command -v update-grub >/dev/null; then
    update-grub
  else
    grub-mkconfig -o "$GRUB_CFG_OUT"
  fi

  if grep -q "themes/${THEME_NAME}/theme.txt" "$GRUB_CFG_OUT"; then
    ok "GRUB is now set to use the ${THEME_NAME} theme"
  else
    die "Theme path not found in ${GRUB_CFG_OUT}. Check /etc/default/grub and /etc/default/grub.d/."
  fi
}

remove_theme() {
  if [[ -d "$THEME_DIR" ]]; then
    rm -rf "$THEME_DIR"
    ok "Removed ${THEME_DIR}"
  else
    warn "${THEME_NAME} theme is not installed"
  fi

  if [[ -f "$GRUB_BACKUP" ]]; then
    mv -f "$GRUB_BACKUP" "$GRUB_DEFAULT_FILE"
    ok "Restored original ${GRUB_DEFAULT_FILE}"
  else
    warn "No backup found. Removing GRUB_THEME and GRUB_GFXMODE lines instead."
    sed -i -E '/^#?[[:space:]]*GRUB_(THEME|GFXMODE)=/d' "$GRUB_DEFAULT_FILE"
  fi

  update_grub
}

main() {
  elevate "$@"

  local action="install"
  local -a screens=()

  while (($#)); do
    case "$1" in
      -r|--remove)
        action="remove"; shift ;;
      -b|--boot)
        shift ;;  # now the default; accepted for compatibility
      -s|--screen)
        shift
        while (($#)) && [[ "$1" != -* ]]; do
          [[ " ${SCREEN_VARIANTS[*]} " == *" $1 "* ]] \
            || die "Unknown screen variant '$1' (use 1080p, 2k, or 4k)"
          screens+=("$1"); shift
        done ;;
      -h|--help)
        usage; exit 0 ;;
      *)
        err "Unknown option '$1'"; usage; exit 1 ;;
    esac
  done

  if [[ "$action" == "remove" ]]; then
    remove_theme
    exit 0
  fi

  ((${#screens[@]})) || screens=("1080p")
  ((${#screens[@]} > 1)) && warn "Multiple screen variants given; using the last one."
  local screen="${screens[-1]}"

  install_theme "$screen"
  configure_grub "$screen"
  update_grub

  ok "Done. Restart your computer to see the ${THEME_NAME} GRUB theme."
}

main "$@"