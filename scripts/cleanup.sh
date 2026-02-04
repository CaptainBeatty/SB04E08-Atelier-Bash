#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: cleanup.sh [options]

Par défaut: DRY-RUN (affiche ce qui serait supprimé)
--force, -f         : exécute réellement les suppressions (avec confirmation)
--tmp-days N        : âge minimum (jours) des fichiers /tmp à supprimer (défaut: 7)
--log-days N        : âge minimum (jours) des .gz dans /var/log à supprimer (défaut: 30)

Sorties (4.3):
- Log d'exécution : /var/log/cleanup.log
- Rapport détaillé: /var/log/cleanup_report_YYYYMMDD_HHMMSS.txt
EOF
}

# --- exigences ---
if [[ "$(id -u)" -ne 0 ]]; then
  echo "ERREUR: exécuter en root (sudo $0 ...)" >&2
  exit 1
fi

# --- args ---
FORCE=false
TMP_DAYS=7
LOG_DAYS=30

if [[ "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then
  usage
  exit 0
fi

while [[ $# -gt 0 ]]; do
  case "$1" in
    --force|-f) FORCE=true; shift ;;
    --tmp-days) TMP_DAYS="${2:-}"; shift 2 ;;
    --log-days) LOG_DAYS="${2:-}"; shift 2 ;;
    *) echo "ERREUR: option inconnue: $1" >&2; usage; exit 1 ;;
  esac
done

[[ "$TMP_DAYS" =~ ^[0-9]+$ ]] || { echo "ERREUR: --tmp-days doit être un entier" >&2; exit 1; }
[[ "$LOG_DAYS" =~ ^[0-9]+$ ]] || { echo "ERREUR: --log-days doit être un entier" >&2; exit 1; }

# --- fichiers 4.3 ---
LOG_FILE="/var/log/cleanup.log"
TS="$(date '+%Y%m%d_%H%M%S')"
REPORT_FILE="/var/log/cleanup_report_${TS}.txt"

# --- helpers ---
log() {
  local level="$1" msg="$2"
  printf "[%s] [%s] %s\n" "$(date '+%Y-%m-%d %H:%M:%S')" "$level" "$msg" >> "$LOG_FILE"
}

report() {
  printf "%s\n" "$1" >> "$REPORT_FILE"
}

confirm() {
  local prompt="$1" ans
  printf "%s [y/N] " "$prompt" > /dev/tty
  read -r ans < /dev/tty
  [[ "$ans" == "y" || "$ans" == "Y" ]]
}

free_mb() {
  # espace libre de / en MB (stable et simple)
  df -Pm / | awk 'NR==2 {print $4}'
}

human_mb() {
  # affiche "xxxx.x MB"
  awk -v mb="$1" 'BEGIN{printf "%.1f MB", mb}'
}

sum_bytes_find() {
  # somme des tailles des fichiers retournés par find (en bytes)
  # usage: sum_bytes_find <find_args...>
  # ex: sum_bytes_find /tmp -type f -mtime +7
  find "$@" -printf '%s\n' 2>/dev/null | awk '{s+=$1} END{print s+0}'
}

count_find() {
  find "$@" -print 2>/dev/null | wc -l | tr -d ' '
}

bytes_to_mb() {
  awk -v b="$1" 'BEGIN{printf "%.1f", b/1024/1024}'
}

# --- init 4.3 ---
touch "$LOG_FILE" "$REPORT_FILE"
chmod 600 "$LOG_FILE" "$REPORT_FILE"

log "INFO" "===== cleanup start (force=$FORCE tmp_days=$TMP_DAYS log_days=$LOG_DAYS) ====="
report "CLEANUP REPORT - $(date '+%Y-%m-%d %H:%M:%S')"
report "Mode      : $( $FORCE && echo FORCE || echo DRY-RUN )"
report "TMP_DAYS   : $TMP_DAYS"
report "LOG_DAYS   : $LOG_DAYS"
report ""

BEFORE_MB="$(free_mb)"
echo "Espace libre AVANT : $(human_mb "$BEFORE_MB")"
report "Espace libre AVANT : $(human_mb "$BEFORE_MB")"
report ""

# =========================
# PLAN (dry-run / pré-calcul)
# =========================

# 1) /tmp
TMP_COUNT="$(count_find /tmp -type f -mtime +"$TMP_DAYS")"
TMP_BYTES="$(sum_bytes_find /tmp -type f -mtime +"$TMP_DAYS")"

# 2) /var/log *.gz
LOG_COUNT="$(count_find /var/log -type f -name '*.gz' -mtime +"$LOG_DAYS")"
LOG_BYTES="$(sum_bytes_find /var/log -type f -name '*.gz' -mtime +"$LOG_DAYS")"

# 3) corbeilles
TRASH_BYTES=0
TRASH_COUNT=0
for d in /home/*/.local/share/Trash/files; do
  [[ -d "$d" ]] || continue
  # fichiers et dossiers -> on compte les entrées, et on somme le contenu via du
  c="$(find "$d" -mindepth 1 -print 2>/dev/null | wc -l | tr -d ' ')"
  TRASH_COUNT=$((TRASH_COUNT + c))
  b="$(du -sb "$d" 2>/dev/null | awk '{print $1+0}')"
  TRASH_BYTES=$((TRASH_BYTES + b))
done

# 4) cache apt (approx)
APT_BEFORE_BYTES="$(du -sb /var/cache/apt/archives 2>/dev/null | awk '{print $1+0}')"

# =========================
# AFFICHAGE DU PLAN
# =========================
echo
echo "1) /tmp : fichiers > ${TMP_DAYS} jours"
find /tmp -type f -mtime +"$TMP_DAYS" -print | head -n 20
echo "(aperçu limité à 20 lignes)  | total: $TMP_COUNT fichiers"

echo
echo "2) /var/log : *.gz > ${LOG_DAYS} jours"
find /var/log -type f -name "*.gz" -mtime +"$LOG_DAYS" -print | head -n 20
echo "(aperçu limité à 20 lignes)  | total: $LOG_COUNT fichiers"

echo
echo "3) Corbeilles utilisateurs (~/.local/share/Trash/files)"
echo "total: $TRASH_COUNT entrées"

echo
echo "4) Nettoyage cache APT"
echo "taille actuelle: $(bytes_to_mb "$APT_BEFORE_BYTES") MB"

report "PLAN:"
report "1) /tmp        : $TMP_COUNT fichiers | ~$(bytes_to_mb "$TMP_BYTES") MB"
report "2) /var/log .gz : $LOG_COUNT fichiers | ~$(bytes_to_mb "$LOG_BYTES") MB"
report "3) corbeilles   : $TRASH_COUNT entrées | ~$(bytes_to_mb "$TRASH_BYTES") MB"
report "4) apt cache    : ~$(bytes_to_mb "$APT_BEFORE_BYTES") MB"
report ""

# =========================
# CONFIRMATION (4.2)
# =========================
if $FORCE; then
  echo
  if ! confirm "Confirmer que vous avez bien vérifié et que vous voulez exécuter ces suppressions ?"; then
    echo "ABORT"
    log "INFO" "ABORT by user"
    report "ABORT: utilisateur a refusé."
    exit 0
  fi
fi

# =========================
# EXÉCUTION (FORCE) OU DRY-RUN
# =========================

if $FORCE; then
  echo
  echo "EXEC: suppression /tmp..."
  find /tmp -type f -mtime +"$TMP_DAYS" -print -delete
  log "INFO" "tmp cleaned: count=$TMP_COUNT est_mb=$(bytes_to_mb "$TMP_BYTES")"

  echo
  echo "EXEC: suppression logs .gz..."
  find /var/log -type f -name "*.gz" -mtime +"$LOG_DAYS" -print -delete
  log "INFO" "logs cleaned: count=$LOG_COUNT est_mb=$(bytes_to_mb "$LOG_BYTES")"

  echo
  echo "EXEC: purge corbeilles..."
  for d in /home/*/.local/share/Trash/files; do
    [[ -d "$d" ]] || continue
    rm -rf -- "$d"/*
  done
  log "INFO" "trash cleaned: entries=$TRASH_COUNT est_mb=$(bytes_to_mb "$TRASH_BYTES")"

  echo
  echo "EXEC: apt clean..."
  apt clean
  log "INFO" "apt clean executed"
else
  log "INFO" "DRY-RUN only (no deletion)"
fi

# =========================
# STATS FINAL (4.3)
# =========================
AFTER_MB="$(free_mb)"
RECOVERED_MB=$((AFTER_MB - BEFORE_MB))

APT_AFTER_BYTES="$(du -sb /var/cache/apt/archives 2>/dev/null | awk '{print $1+0}')"
APT_REC_MB="$(bytes_to_mb $((APT_BEFORE_BYTES - APT_AFTER_BYTES)) )"

echo
echo "Espace libre APRÈS : $(human_mb "$AFTER_MB")"
echo "Espace récupéré    : $(human_mb "$RECOVERED_MB")"

report "RESULTATS:"
report "Espace libre APRES : $(human_mb "$AFTER_MB")"
report "Espace recupere    : $(human_mb "$RECOVERED_MB")"
report ""
report "DETAIL PAR CATEGORIE (estimations basées sur tailles avant):"
report "1) /tmp        : $TMP_COUNT fichiers | ~$(bytes_to_mb "$TMP_BYTES") MB"
report "2) /var/log .gz : $LOG_COUNT fichiers | ~$(bytes_to_mb "$LOG_BYTES") MB"
report "3) corbeilles   : $TRASH_COUNT entrées | ~$(bytes_to_mb "$TRASH_BYTES") MB"
report "4) apt cache    : recup ~${APT_REC_MB} MB"
report ""
report "Fichier log   : $LOG_FILE"
report "Rapport       : $REPORT_FILE"

log "INFO" "done: before_mb=$BEFORE_MB after_mb=$AFTER_MB recovered_mb=$RECOVERED_MB report=$REPORT_FILE"