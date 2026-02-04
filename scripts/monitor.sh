#!/usr/bin/env bash
set -euo pipefail

RED="\033[31m"
YELLOW="\033[33m"
GREEN="\033[32m"
RESET="\033[0m"


cpu_usage() {
  # Retourne un pourcentage entier d'utilisation CPU (tous coeurs confondus)
  local cpu user nice system idle iowait irq softirq steal
  read -r cpu user nice system idle iowait irq softirq steal _ < /proc/stat
  local idle1=$((idle + iowait))
  local total1=$((user + nice + system + idle + iowait + irq + softirq + steal))

  sleep 0.2

  read -r cpu user nice system idle iowait irq softirq steal _ < /proc/stat
  local idle2=$((idle + iowait))
  local total2=$((user + nice + system + idle + iowait + irq + softirq + steal))

  local dt=$((total2 - total1))
  local di=$((idle2 - idle1))

  if (( dt == 0 )); then
    echo 0
    return
  fi

  echo $(( (100 * (dt - di)) / dt ))
}


usage() {
  echo "Usage: $0 [-h] [--report] [--watch]"
}

if [[ "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then
  usage
  exit 0
fi

REPORT=false
if [[ "${1:-}" == "--report" ]]; then
  REPORT=true
fi

if $REPORT; then
  REPORT_FILE="/var/log/monitor_$(date '+%Y%m%d').txt"
  : > "$REPORT_FILE" || { echo "ERREUR: impossible d'écrire le rapport" >&2; exit 1; }
fi

out() {
  if $REPORT; then
    echo "$1" >> "$REPORT_FILE"
  fi
  echo -e "$1"
}

colorize() {
  local value="$1"
  if $REPORT; then
    echo "${value}%"
    return
  fi

  if (( value < 70 )); then
    echo -e "${GREEN}${value}%${RESET}"
  elif (( value < 85 )); then
    echo -e "${YELLOW}${value}%${RESET}"
  else
    echo -e "${RED}${value}%${RESET}"
  fi
}

WATCH=false
if [[ "${1:-}" == "--watch" ]]; then
  WATCH=true
fi

run_once() {
HOST="$(hostname)"
NOW="$(date '+%Y-%m-%d %H:%M:%S')"
UP="$(uptime -p)"
CPU_PCT="$(cpu_usage)"
PROC_COUNT="$(ps -e --no-headers | wc -l | tr -d ' ')"

read -r _ mem_total _ < <(free -b | awk '/^Mem:/ {print $1, $2, $3}')
MEM_TOTAL_B=$(free -b | awk '/^Mem:/ {print $2}')
MEM_USED_B=$(free -b | awk '/^Mem:/ {print $3}')

MEM_TOTAL_G=$(awk -v b="$MEM_TOTAL_B" 'BEGIN{printf "%.1f", b/1024/1024/1024}')
MEM_USED_G=$(awk -v b="$MEM_USED_B"  'BEGIN{printf "%.1f", b/1024/1024/1024}')
MEM_PCT=$(( (100 * MEM_USED_B) / MEM_TOTAL_B ))


out "Hostname : $HOST"
out "Date     : $NOW"
out "Uptime   : $UP"
out "CPU      : $(colorize "$CPU_PCT")"
out "RAM      : ${MEM_USED_G}G / ${MEM_TOTAL_G}G ($(colorize "$MEM_PCT"))"
out "Process  : $PROC_COUNT"
out "Disques  :"
while read -r fs size used avail pct mount; do
  pct_num="${pct%\%}"
  out "  - $fs $(colorize "$pct_num") utilisés sur $size (monté sur $mount)"
done < <(df -hP | awk '$1 ~ "^/dev/" {print $1, $2, $3, $4, $5, $6}')

out ""
out "Top 5 CPU :"
ps -eo pid,comm,%cpu --sort=-%cpu --no-headers | head -n 5 | while read -r pid comm cpu; do
  out "  - PID: $pid | CMD: $comm | CPU: ${cpu}%"
done

out ""
out "Top 5 RAM :"
ps -eo pid,comm,%mem --sort=-%mem --no-headers | head -n 5 | while read -r pid comm mem; do
  out "  - PID: $pid | CMD: $comm | RAM: ${mem}%"
done


}

if $WATCH; then
  trap 'echo; echo "Arrêt demandé (Ctrl+C)."; exit 0' INT
  while true; do
    clear
    run_once
    sleep 30
  done
else
  run_once
fi