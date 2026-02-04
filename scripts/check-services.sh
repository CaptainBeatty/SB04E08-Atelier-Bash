#!/usr/bin/env bash
set -euo pipefail

CONF_FILE="./services.conf"
WATCH=false
INTERVAL=30
RESTART=false
JSON=false
CRITICAL_ONLY_ALERT=true   # le TP dit "simulation", donc echo
FORCE=false

RED="\033[31m"
GREEN="\033[32m"
RESET="\033[0m"

usage() {
  cat <<'EOF'
Usage: check-services.sh [options]

Options:
  -c, --config <file>   Fichier services.conf (défaut: ./services.conf)
  --restart             Tente de redémarrer les services inactifs
  --force               Ne demande pas confirmation avant restart
  --json                Sortie JSON (rapport complet)
  --watch               Mode monitoring (boucle)
  --interval <sec>      Intervalle du watch (défaut: 30)
  -h, --help            Aide

TP:
- 5.2: lecture conf + actif/inactif + couleurs + compteurs
- 5.3: restart optionnel + alerte (echo) + enabled check + JSON
- 5.4: watch + refresh + Ctrl+C
EOF
}

confirm() {
  local prompt="$1" ans
  printf "%s [y/N] " "$prompt" > /dev/tty
  read -r ans < /dev/tty
  [[ "$ans" == "y" || "$ans" == "Y" ]]
}

die() { echo "ERREUR: $*" >&2; exit 1; }

# --- args ---
while [[ $# -gt 0 ]]; do
  case "$1" in
    -c|--config) CONF_FILE="${2:-}"; shift 2 ;;
    --watch) WATCH=true; shift ;;
    --interval) INTERVAL="${2:-}"; shift 2 ;;
    --restart) RESTART=true; shift ;;
    --force) FORCE=true; shift ;;
    --json) JSON=true; shift ;;
    -h|--help) usage; exit 0 ;;
    *) die "option inconnue: $1" ;;
  esac
done

[[ -f "$CONF_FILE" ]] || die "fichier introuvable: $CONF_FILE"
[[ "$INTERVAL" =~ ^[0-9]+$ ]] || die "--interval doit être un entier"

# --- core check ---
read_services() {
  # ignore lignes vides + commentaires
  grep -vE '^\s*($|#)' "$CONF_FILE" | tr -d '\r'
}

is_active() {
  local svc="$1"
  systemctl is-active --quiet "$svc"
}

is_enabled() {
  local svc="$1"
  systemctl is-enabled --quiet "$svc"
}

restart_service() {
  local svc="$1"
  systemctl restart "$svc"
}

render_line() {
  local svc="$1" status="$2" enabled="$3"

  if $JSON; then
    return
  fi

  if [[ "$status" == "active" ]]; then
    printf " - %-20s : %bACTIVE%b (enabled=%s)\n" "$svc" "$GREEN" "$RESET" "$enabled"
  else
    printf " - %-20s : %bINACTIVE%b (enabled=%s)\n" "$svc" "$RED" "$RESET" "$enabled"
  fi
}

one_run() {
  local total=0 active=0 inactive=0
  local json_items=()

  if ! $JSON; then
    echo "=== Vérification services ($(date '+%Y-%m-%d %H:%M:%S')) ==="
  fi

  while IFS= read -r svc; do
    [[ -n "$svc" ]] || continue
    total=$((total + 1))

    local status="inactive"
    local enabled="unknown"

    if is_active "$svc"; then
      status="active"
      active=$((active + 1))
    else
      inactive=$((inactive + 1))
    fi

    if is_enabled "$svc"; then
      enabled="enabled"
    else
      enabled="disabled"
    fi

    # 5.3: alerte (simulation)
    if [[ "$status" != "active" ]] && $CRITICAL_ONLY_ALERT; then
      echo "ALERTE: service down: $svc" >/dev/null
      # on respecte le TP: simulation via echo
      if ! $JSON; then
        echo "ALERTE (simulation): $svc est DOWN"
      fi
    fi

    # 5.3: restart optionnel
    local restarted="no"
    if [[ "$status" != "active" ]] && $RESTART; then
      if $FORCE || confirm "Tenter restart de $svc ?"; then
        if restart_service "$svc"; then
          restarted="yes"
          # re-check
          if is_active "$svc"; then
            status="active"
            active=$((active + 1))
            inactive=$((inactive - 1))
          fi
        fi
      fi
    fi

    render_line "$svc" "$status" "$enabled"

    if $JSON; then
      json_items+=("{\"service\":\"$svc\",\"status\":\"$status\",\"enabled\":\"$enabled\",\"restarted\":\"$restarted\"}")
    fi
  done < <(read_services)

  if $JSON; then
    printf "{"
    printf "\"timestamp\":\"%s\"," "$(date '+%Y-%m-%d %H:%M:%S')"
    printf "\"total\":%d," "$total"
    printf "\"active\":%d," "$active"
    printf "\"inactive\":%d," "$inactive"
    printf "\"services\":[%s]" "$(IFS=,; echo "${json_items[*]}")"
    printf "}\n"
  else
    echo
    echo "Résumé: total=$total | actifs=$active | inactifs=$inactive"
  fi
}

# --- 5.4 watch mode ---
if $WATCH; then
  while true; do
    clear
    one_run
    echo
    echo "Mode watch: refresh dans ${INTERVAL}s (Ctrl+C pour quitter)"
    sleep "$INTERVAL"
  done
else
  one_run
fi