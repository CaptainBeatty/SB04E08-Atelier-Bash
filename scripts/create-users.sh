#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
Usage:
  create-users.sh <users.csv> [--force] [--delete]

Modes:
  (default)        Création des utilisateurs (DRY-RUN par défaut)
  --force          Exécute réellement (sinon DRY-RUN)
  --delete         Supprime les utilisateurs du CSV (confirmation demandée)

Exemples:
  sudo ./create-users.sh users.csv
  sudo ./create-users.sh users.csv --force
  sudo ./create-users.sh users.csv --delete
  sudo ./create-users.sh users.csv --delete --force
EOF
}

# --- aide ---
if [[ "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then
  usage
  exit 0
fi

CSV_FILE="${1:-}"
if [[ -z "$CSV_FILE" || ! -f "$CSV_FILE" ]]; then
  echo "ERREUR: fichier CSV introuvable: $CSV_FILE" >&2
  exit 1
fi

# --- parse options (simple et robuste) ---
DELETE=false
DRY_RUN=true  # Sécurisé par défaut

shift || true
for arg in "$@"; do
  case "$arg" in
    --delete) DELETE=true ;;
    --force)  DRY_RUN=false ;;
    *)
      echo "ERREUR: option inconnue: $arg" >&2
      usage
      exit 1
      ;;
  esac
done

# --- exiger root ---
if [[ "$(id -u)" -ne 0 ]]; then
  echo "ERREUR: exécuter en root (sudo $0 $CSV_FILE ...)" >&2
  exit 1
fi

# --- helpers ---
run() {
  if $DRY_RUN; then
    echo "DRY-RUN: $*"
  else
    "$@"
  fi
}

gen_pass() { openssl rand -base64 12; }
lower() { tr '[:upper:]' '[:lower:]'; }

confirm() {
  local prompt="$1" ans
  # Lire sur le terminal (pas sur stdin qui est le CSV)
  printf "%s [y/N] " "$prompt" > /dev/tty
  read -r ans < /dev/tty
  [[ "$ans" == "y" || "$ans" == "Y" ]]
}

LOG_FILE="/var/log/user-creation.log"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SUMMARY_FILE="$SCRIPT_DIR/users_created.txt"

log() {
  local level="$1"
  local msg="$2"
  local ts
  ts="$(date '+%Y-%m-%d %H:%M:%S')"
  echo "[$ts] [$level] $msg" >> "$LOG_FILE"
}

# --- init logs/summary (append, pas truncate) ---
touch "$LOG_FILE"
chmod 600 "$LOG_FILE"
log "INFO" "---- run start (delete=$DELETE dry_run=$DRY_RUN csv=$CSV_FILE) ----"

# Summary seulement en création réelle
if ! $DRY_RUN && ! $DELETE; then
  : > "$SUMMARY_FILE"
  chmod 600 "$SUMMARY_FILE"
fi

delete_user() {
  local login="$1"

  if ! getent passwd "$login" >/dev/null; then
    echo "SKIP: utilisateur absent: $login"
    log "INFO" "SKIP delete (absent): $login"
    return
  fi

  if ! confirm "Supprimer l'utilisateur $login ?"; then
    echo "CANCEL: $login"
    log "INFO" "CANCEL delete: $login"
    return
  fi

  if $DRY_RUN; then
    echo "DRY-RUN: userdel -r $login"
    log "INFO" "DRY-RUN delete: $login"
  else
    # userdel peut râler sur /var/mail => on évite de casser le script avec set -e
    userdel -r "$login" || log "WARN" "userdel returned non-zero for $login (mail spool may be missing)"
    echo "DELETED: $login"
    log "INFO" "User deleted: $login"
  fi
}

# --- mémorisation des groupes déjà traités ---
declare -A GROUPS_CREATED

# --- lecture du CSV ---
while IFS=',' read -r prenom nom departement fonction; do
  # skip lignes vides
  [[ -z "${prenom// }" && -z "${nom// }" && -z "${departement// }" ]] && continue

  # validation minimale
  if [[ -z "${prenom// }" || -z "${nom// }" || -z "${departement// }" ]]; then
    echo "SKIP: ligne CSV invalide (champs manquants)"
    log "WARN" "Invalid CSV line skipped: prenom='$prenom' nom='$nom' dept='$departement'"
    continue
  fi

  first="${prenom:0:1}"
  login="$(printf "%s%s" "$first" "$nom" | lower)"
  full_name="$prenom $nom"
  group="$(printf "%s" "$departement" | lower)"

  if $DELETE; then
    delete_user "$login"
    continue
  fi

  # créer le groupe une seule fois
  if [[ -z "${GROUPS_CREATED[$group]:-}" ]]; then
    if ! getent group "$group" >/dev/null; then
      run groupadd "$group"
      log "INFO" "Group ensured: $group"
    fi
    GROUPS_CREATED[$group]=1
  fi

  # si l'utilisateur existe déjà, on skip
  if getent passwd "$login" >/dev/null; then
    echo "SKIP: utilisateur existe déjà: $login"
    log "INFO" "SKIP user exists: $login"
    continue
  fi

  run useradd -m -s /bin/bash -g "$group" -c "$full_name" "$login"

  if $DRY_RUN; then
    password="$(gen_pass)"
    echo "$login : $password"
    log "INFO" "DRY-RUN useradd: $login (group=$group, name=$full_name)"
  else
    log "INFO" "User created: $login (group=$group, name=$full_name)"
    password="$(gen_pass)"
    echo "$login:$password" | chpasswd
    echo "$login : $password"
    echo "$login:$password" >> "$SUMMARY_FILE"
    log "INFO" "Password set: $login"
  fi

done < <(tail -n +2 "$CSV_FILE")

log "INFO" "---- run end ----"