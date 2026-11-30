#!/bin/bash
# Состояние сеансов и блокировки регламентных заданий по базам.
# Использование: 1c-sessions-count <имя_базы> [имя_базы...]
# Вывод: «<имя> <сеансов> <jobs:on|off>», по строке на базу.
# `infobase info` опрашивается параллельно: 4 базы ≈ 1 с вместо 4 с.
set -uo pipefail

CONF=/etc/1c-portal/1c-session-admin.conf
if [ -f "$CONF" ]; then
  # shellcheck disable=SC1090
  . "$CONF"
fi

RAC=${IC_RAC:-/opt/1cv8/x86_64/8.3.27.2342/rac}
RAS=${IC_RAS:-127.0.0.1:1545}

if [ $# -lt 1 ]; then
  echo "usage: 1c-sessions-count <name> [name...]"
  exit 64
fi

cred() {
  python3 - "$1" <<'PY'
import json
import sys
try:
    with open('/etc/1c-portal/1c-base-admins.json', encoding='utf-8') as fh:
        data = json.load(fh)
except Exception:
    data = {}
entry = data.get(sys.argv[1], {}) if isinstance(data, dict) else {}
print(entry.get('user', ''), entry.get('pwd', ''))
PY
}

CLUSTER=${IC_CLUSTER:-$($RAC "$RAS" cluster list 2>/dev/null | awk '/^cluster/{print $3; exit}')}
[ -n "$CLUSTER" ] || exit 2

CA=(--cluster="$CLUSTER" --cluster-user="${IC_CLUSTER_USER:-}" --cluster-pwd="${IC_CLUSTER_PWD:-}")

# карта имя инфобазы → uuid
MAP=$($RAC "$RAS" infobase "${CA[@]}" summary list 2>/dev/null \
      | awk -F' *: *' '/^infobase /{u=$2} /^name /{if (u!="") {print $2"|"u; u=""}}')

# один раз забираем список сеансов
SESS=$($RAC "$RAS" session "${CA[@]}" list 2>/dev/null)

TMP=$(mktemp -d) || exit 1
trap 'rm -rf "$TMP"' EXIT

# 1) имя → uuid
: > "$TMP/names"
for NAME in "$@"; do
  U=$(printf '%s\n' "$MAP" | awk -F'|' -v n="$NAME" '$1==n {print $2; exit}')
  printf '%s|%s\n' "$NAME" "$U" >> "$TMP/names"
done

# 2) блокировка заданий (jobs) — параллельно по всем базам
while IFS='|' read -r NAME U; do
  [ -n "$U" ] || continue
  read -r IU IP < <(cred "$NAME")
  [ -n "$IU" ] || IU="${IC_ADMIN_USER:-}"
  [ -n "$IP" ] || IP="${IC_ADMIN_PWD:-}"
  (
    $RAC "$RAS" infobase "${CA[@]}" info --infobase="$U" \
      --infobase-user="$IU" --infobase-pwd="$IP" 2>/dev/null \
      | awk -F' *: *' '/^scheduled-jobs-deny/{print $2; exit}' > "$TMP/jobs.$U"
  ) &
done < "$TMP/names"
wait

# 3) счётчики сеансов — один проход по списку, по uuid инфобазы
printf '%s\n' "$SESS" | awk -F' *: *' '
  /^session /{s=$2}
  /^infobase /{i=$2}
  /^app-id /{a=$2}
  /^user-name /{u=$2}
  /^$/{
    if (s != "" && i != "" && a != "BackgroundJob" && u != "DefUser") c[i]++
    s=""; i=""; a=""; u=""
  }
  END{
    if (s != "" && i != "" && a != "BackgroundJob" && u != "DefUser") c[i]++
    for (k in c) print k"|"c[k]
  }' > "$TMP/counts"

# 4) вывод в исходном порядке
while IFS='|' read -r NAME U; do
  if [ -z "$U" ]; then
    echo "$NAME 0 off"
    continue
  fi
  N=$(awk -F'|' -v u="$U" '$1==u {print $2; exit}' "$TMP/counts")
  J=$(cat "$TMP/jobs.$U" 2>/dev/null)
  [ -n "$J" ] || J="off"
  echo "$NAME ${N:-0} $J"
done < "$TMP/names"
