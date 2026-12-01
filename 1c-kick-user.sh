#!/bin/bash
# 1c-kick-user <логин> [ФИО] — завершает сеансы 1С пользователя во всех инфобазах.
# Логин портала может отличаться от имени пользователя 1С, поэтому вторым
# аргументом передаётся ФИО: сравниваем ещё и последнее слово (имя).
set -uo pipefail
LOGIN=${1:?usage: 1c-kick-user <login> [full name]}
FULL=${2:-}

CONF=/etc/1c-portal/1c-session-admin.conf
[ -r "$CONF" ] && . "$CONF"

RAC=${IC_RAC:-/opt/1cv8/x86_64/8.3.27.2342/rac}
RAS=${IC_RAS:-127.0.0.1:1545}
CLUSTER=${IC_CLUSTER:?}
CA=(--cluster="$CLUSTER" --cluster-user="${IC_CLUSTER_USER:-}" --cluster-pwd="${IC_CLUSTER_PWD:-}")

SESS=$($RAC "$RAS" session "${CA[@]}" list 2>/dev/null)

IDS=$(printf '%s\n' "$SESS" | awk -F' *: *' -v login="$LOGIN" -v full="$FULL" '
  function norm(s) { return tolower(s) }
  function user_match(u,  n, a, last) {
    if (norm(u) == norm(login)) return 1
    if (full == "") return 0
    gsub(/[(),.]/, " ", full)
    n = split(full, a, / +/)
    if (n < 1) return 0
    last = a[n]
    if (length(last) > 2 && norm(last) == norm(u)) return 1
    return 0
  }
  /^session /{s=$2; next}
  /^app-id /{a=$2; next}
  /^user-name /{u=$2; next}
  /^$/{
    if (s != "" && a != "BackgroundJob" && user_match(u)) print s
    s=""; a=""; u=""
  }
  END{ if (s != "" && a != "BackgroundJob" && user_match(u)) print s }')

total=0
fail=0
first_err=''
while IFS= read -r s; do
  [ -n "$s" ] || continue
  err=$($RAC "$RAS" session "${CA[@]}" terminate --session="$s" 2>&1)
  if [ -z "$err" ]; then
    total=$((total + 1))
  else
    fail=$((fail + 1))
    [ -z "$first_err" ] && first_err=$(printf '%s' "$err" | head -1)
  fi
done <<< "$IDS"

echo "отключено сеансов: $total (пользователь «$LOGIN»)${fail:+, не удалось: $fail}"
[ -n "$first_err" ] && echo "  ошибка: $first_err"
exit 0
