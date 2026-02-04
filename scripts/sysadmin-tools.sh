#!/usr/bin/env bash
set -euo pipefail

# =========================
# Sysadmin Tools - Menu
# Version: 1.0
# Author : Julien
# =========================

VERSION="1.0"
AUTHOR="Julien"
BASE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

LOG_FILE="/var/log/sysadmin-tools.log"

# Scripts attendus
BACKUP="$BASE_DIR/backup.sh"
MONITOR="$BASE_DIR/monitor.sh"
CREATE_USERS="$BASE_DIR/create-users.sh"
CLEANUP="$BASE_DIR/cleanup.sh"
CHECK_SERVICES="$BASE_DIR/check-services.sh"

# ---------- utils ----------
die() {
  echo "ERREUR: $*" >&2
  exit 1
}

need_root_for_log() {
  # Pour logger dans /var/log, il faut être root.
  # On ne force pas root pour tout le menu, mais si pas root => log dans HOME.
  if [[ "$(id -u)" -ne 0 ]]; then
    LOG_FILE="$HOME/sysadmin-tools.log"
  fi
}

log() {
  local action="$1"
  local ts user
  ts="$(date '+%Y-%m-%d %H:%M:%S')"
  user="$(id -un 2>/dev/null || echo "unknown")"
  printf "[%s] user=%s action=%s\n" "$ts" "$user" "$action" >> "$LOG_FILE"
}

pause() {
  echo
  read -r -p "Appuyez sur Entrée pour revenir au menu..." _
}

confirm() {
  local prompt="$1" ans
  printf "%s [y/N] " "$prompt"
  read -r ans
  [[ "$ans" == "y" || "$ans" == "Y" ]]
}

check_scripts_exist() {
  local missing=0
  for f in "$BACKUP" "$MONITOR" "$CREATE_USERS" "$CLEANUP" "$CHECK_SERVICES"; do
    if [[ ! -f "$f" ]]; then
      echo "Manquant: $f"
      missing=1
    fi
  done
  (( missing == 0 )) || die "Des scripts sont manquants. Corrige les chemins ou ajoute les fichiers."
}

show_header() {
  clear
  echo "================================="
  echo "    OUTILS D'ADMINISTRATION"
  echo "================================="
  echo "Version : $VERSION"
  echo "Auteur  : $AUTHOR"
  echo "Dossier : $BASE_DIR"
  echo "Log     : $LOG_FILE"
  echo "================================="
}

show_menu() {
  echo "1. Sauvegarde de répertoire"
  echo "2. Monitoring système"
  echo "3. Créer des utilisateurs"
  echo "4. Nettoyage système"
  echo "5. Vérifier les services"
  echo "6. Aide"
  echo "7. Quitter"
  echo "================================="
  printf "Votre choix : "
}

show_help() {
  echo
  echo "=== AIDE ==="
  echo "1) backup.sh         : $BACKUP"
  echo "   Exemple: sudo $BACKUP /etc"
  echo
  echo "2) monitor.sh        : $MONITOR"
  echo "   Exemple: $MONITOR --report"
  echo
  echo "3) create-users.sh   : $CREATE_USERS"
  echo "   Exemple: sudo $CREATE_USERS users.csv --force"
  echo "            sudo $CREATE_USERS users.csv --delete --force"
  echo
  echo "4) cleanup.sh        : $CLEANUP"
  echo "   Exemple: sudo $CLEANUP --force --tmp-days 7 --log-days 30"
  echo
  echo "5) check-services.sh : $CHECK_SERVICES"
  echo "   Exemple: $CHECK_SERVICES --json"
  echo "            sudo $CHECK_SERVICES --restart"
  echo
}

# ---------- actions ----------
run_backup() {
  echo
  read -r -p "Répertoire à sauvegarder (ex: /etc) : " src
  [[ -n "${src:-}" ]] || { echo "Annulé."; return; }

  log "backup src=$src"
  sudo "$BACKUP" "$src"
}

run_monitor() {
  echo
  if confirm "Générer un rapport dans /var/log ?"; then
    log "monitor report=true"
    sudo "$MONITOR" --report
    echo "OK: rapport généré."
  else
    log "monitor report=false"
    "$MONITOR"
  fi
}

run_create_users() {
  echo
  read -r -p "Chemin du CSV (ex: users.csv) : " csv
  [[ -n "${csv:-}" ]] || { echo "Annulé."; return; }
  [[ -f "$csv" ]] || { echo "ERREUR: fichier introuvable: $csv"; return; }

  echo
  echo "A) Création (dry-run)"
  echo "B) Création (réelle) --force"
  echo "C) Suppression (dry-run) --delete"
  echo "D) Suppression (réelle) --delete --force"
  printf "Choix : "
  read -r mode

  case "$mode" in
    A|a)
      log "create-users mode=create dry-run csv=$csv"
      sudo "$CREATE_USERS" "$csv"
      ;;
    B|b)
      log "create-users mode=create force csv=$csv"
      sudo "$CREATE_USERS" "$csv" --force
      ;;
    C|c)
      log "create-users mode=delete dry-run csv=$csv"
      sudo "$CREATE_USERS" "$csv" --delete
      ;;
    D|d)
      log "create-users mode=delete force csv=$csv"
      sudo "$CREATE_USERS" "$csv" --delete --force
      ;;
    *)
      echo "Choix invalide."
      return
      ;;
  esac
}

run_cleanup() {
  echo
  echo "Mode:"
  echo "A) Dry-run (par défaut)"
  echo "B) Force (suppression réelle)"
  printf "Choix : "
  read -r mode

  read -r -p "Age /tmp en jours (défaut 7) : " tmp_days
  read -r -p "Age logs .gz en jours (défaut 30) : " log_days

  tmp_days="${tmp_days:-7}"
  log_days="${log_days:-30}"

  if [[ ! "$tmp_days" =~ ^[0-9]+$ ]] || [[ ! "$log_days" =~ ^[0-9]+$ ]]; then
    echo "ERREUR: jours doivent être des entiers."
    return
  fi

  case "$mode" in
    A|a)
      log "cleanup force=false tmp_days=$tmp_days log_days=$log_days"
      sudo "$CLEANUP" --tmp-days "$tmp_days" --log-days "$log_days"
      ;;
    B|b)
      log "cleanup force=true tmp_days=$tmp_days log_days=$log_days"
      sudo "$CLEANUP" --force --tmp-days "$tmp_days" --log-days "$log_days"
      ;;
    *)
      echo "Choix invalide."
      return
      ;;
  esac
}

run_check_services() {
  echo
  echo "Mode:"
  echo "A) Standard"
  echo "B) JSON"
  echo "C) Restart auto (sudo)"
  echo "D) Watch (Ctrl+C pour arrêter)"
  printf "Choix : "
  read -r mode

  case "$mode" in
    A|a)
      log "check-services mode=standard"
      "$CHECK_SERVICES"
      ;;
    B|b)
      log "check-services mode=json"
      "$CHECK_SERVICES" --json
      ;;
    C|c)
      log "check-services mode=restart"
      sudo "$CHECK_SERVICES" --restart
      ;;
    D|d)
      log "check-services mode=watch"
      "$CHECK_SERVICES" --watch
      ;;
    *)
      echo "Choix invalide."
      return
      ;;
  esac
}

# ---------- main ----------
need_root_for_log
touch "$LOG_FILE" 2>/dev/null || true

check_scripts_exist

while true; do
  show_header
  show_menu
  read -r choice

  case "$choice" in
    1) run_backup; pause ;;
    2) run_monitor; pause ;;
    3) run_create_users; pause ;;
    4) run_cleanup; pause ;;
    5) run_check_services; pause ;;
    6) log "help"; show_help; pause ;;
    7) log "quit"; echo "Bye."; exit 0 ;;
    *) echo "Choix invalide."; pause ;;
  esac
done
