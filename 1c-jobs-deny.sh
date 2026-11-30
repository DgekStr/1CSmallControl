#!/bin/bash
# Управление блокировкой регламентных заданий информационной базы.
# Использование: 1c-jobs-deny <имя_базы> on|off|toggle
set -uo pipefail

CONF=/etc/1c-portal/1c-session-admin.conf
if [ -f "$CONF" ]; then
  # shellcheck disable=SC1090
  . "$CONF"
fi

RAC=${IC_RAC:-/opt/1cv8/x86_64/8.3.27.2342/rac}
RAS=${IC_RAS:-127.0.0.1:1545}

NAME="${1:-}"
STATE="${2:-}"
[ -n "$NAME" ] || { echo "usage: 1c-jobs-deny <name> on|off|toggle"; exit 64; }

# Пароли администраторов ИБ могут отличаться от кластерных.
# Персональные учётки — в /etc/1c-portal/1c-base-admins.json:
#   {"dgek_db": {"user": "Евгений", "pwd": "..."}, "test": {"user": "dgek", "pwd": "..."}}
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

read -r IU IP < <(cred "$NAME")
[ -n "$IU" ] || IU="${IC_ADMIN_USER:-}"
[ -n "$IP" ] || IP="${IC_ADMIN_PWD:-}"

CLUSTER=$($RAC "$RAS" cluster list 2>/dev/null | awk '/^cluster/{print $3; exit}')
[ -n "$CLUSTER" ] || { echo "кластер недоступен"; exit 2; }

CA=(--cluster="$CLUSTER" --cluster-user="${IC_CLUSTER_USER:-}" --cluster-pwd="${IC_CLUSTER_PWD:-}")

info() {
  $RAC "$RAS" infobase "${CA[@]}" info --name="$NAME" \
    --infobase-user="$IU" --infobase-pwd="$IP" 2>&1
}

CUR0=$(info | awk -F' *: *' '/^scheduled-jobs-deny/{print $2; exit}')
case "$STATE" in
  on|off) ;;
  toggle)
    case "$CUR0" in
      on) STATE=off ;;
      off) STATE=on ;;
      *) echo "не удалось прочитать состояние: $(info | head -2 | tr '\n' ' ')"; exit 3 ;;
    esac
    ;;
  *) echo "usage: 1c-jobs-deny <name> on|off|toggle"; exit 64 ;;
esac

OUT=$($RAC "$RAS" infobase "${CA[@]}" update --name="$NAME" \
        --infobase-user="$IU" --infobase-pwd="$IP" \
        --scheduled-jobs-deny="$STATE" 2>&1)
if echo "$OUT" | grep -qiE 'error|ошиб|not found|не найд|недостаточно прав|не аутентифицирован'; then
  echo "не удалось изменить состояние: $(echo "$OUT" | head -2 | tr '\n' ' ')"
  exit 3
fi

CUR=$(info | awk -F' *: *' '/^scheduled-jobs-deny/{print $2; exit}')
case "$CUR" in
  on)  echo "регламентные задания заблокированы ($NAME)" ;;
  off) echo "регламентные задания включены ($NAME)" ;;
  *)   echo "не удалось проверить состояние ($NAME): $(info | head -2 | tr '\n' ' ')"; exit 3 ;;
esac
