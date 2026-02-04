#!/usr/bin/env bash
set -euo pipefail

if [[ "$(id -u)" -eq 0 ]]; then
  LOG_FILE="/var/log/backup.log"
else
  LOG_FILE="$HOME/backup.log"
fi


SUDO=""
if [[ "$(id -u)" -ne 0 ]]; then
  command -v sudo >/dev/null 2>&1 || { echo "ERREUR: sudo requis" >&2; exit 1; }
  SUDO="sudo"
fi


log() {
  local level="$1"
  local msg="$2"
  local ts
  ts="$(date '+%Y-%m-%d %H:%M:%S')"
  echo "[$ts] [$level] $msg" >> "$LOG_FILE"
}

die() {
  local msg="$1"
  log "ERROR" "$msg"
  echo "ERREUR: $msg" >&2
  exit 1
}


usage() {
  echo "Usage: $0 <repertoire_a_sauvegarder>"
}

if [[ "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then
  usage
  exit 0
fi

SOURCE_DIR="${1:-}"
[[ -n "$SOURCE_DIR" ]] || die "Argument manquant : répertoire à sauvegarder"
[[ -d "$SOURCE_DIR" ]] || die "Répertoire introuvable : $SOURCE_DIR"


$SUDO mkdir -p /backup

TS="$(date '+%Y%m%d_%H%M%S')"
ARCHIVE="/backup/backup_${TS}.tar.gz"

# --- vérification espace disque ---

SOURCE_SIZE_KB=$(du -s "$SOURCE_DIR" | awk '{print $1}')
AVAILABLE_KB=$(df -k /backup | awk 'NR==2 {print $4}')

if (( AVAILABLE_KB < SOURCE_SIZE_KB )); then
  die "Espace disque insuffisant dans /backup (requis: ${SOURCE_SIZE_KB}K, dispo: ${AVAILABLE_KB}K)"
fi

log "INFO" "Espace disque OK (requis: ${SOURCE_SIZE_KB}K, dispo: ${AVAILABLE_KB}K)"


# TODO: créer l'archive tar.gz proprement (attention aux chemins)
tar -czf "$ARCHIVE" \
  -C "$(dirname "$SOURCE_DIR")" \
  "$(basename "$SOURCE_DIR")"

# TODO: afficher la taille de l'archive + message de confirmation
ARCHIVE_SIZE=$(du -h "$ARCHIVE" | awk '{print $1}')
log "INFO" "Sauvegarde réussie : $ARCHIVE (taille: $ARCHIVE_SIZE)"
echo "Sauvegarde OK : $ARCHIVE (taille: $ARCHIVE_SIZE)"


# --- rotation : garder 7 dernières sauvegardes ---
mapfile -t backups < <(ls -1t /backup/backup_*.tar.gz 2>/dev/null || true)

deleted=0
if (( ${#backups[@]} > 7 )); then
  for f in "${backups[@]:7}"; do
    rm -f -- "$f" && ((deleted++))
  done
fi

if (( deleted > 0 )); then
  log "INFO" "Rotation: $deleted sauvegarde(s) supprimée(s) (conservation: 7)"
  echo "Rotation: $deleted sauvegarde(s) supprimée(s) (conservation: 7)"
else
  log "INFO" "Rotation: aucune suppression (conservation: 7)"
fi