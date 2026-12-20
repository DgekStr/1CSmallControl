#!/bin/bash
# 1c-verify-base <имя_инфобазы> <имя_БД_PostgreSQL> <роль_БД> [пароль]
# Только проверяет подключение к PostgreSQL. Пароль роли НЕ меняет,
# чтобы не рассинхронизировать его с записью кластера.
set -uo pipefail
NAME=${1:?usage: 1c-verify-base <ib> <db> <role> [password]}
DB=${2:?}
ROLE=${3:?}
PW=${4:-}
if [ -z "$PW" ] && [ -r /etc/1c-portal/db-creds ]; then
  PW=$(grep -m1 "^${DB}=" /etc/1c-portal/db-creds | cut -d= -f2-)
fi
if [ -z "$PW" ]; then
  echo "нет пароля роли для базы $DB"
  exit 2
fi
if su -s /bin/bash postgres -c "PGPASSWORD='$PW' psql -h 127.0.0.1 -U '$ROLE' -d '$DB' -Atc 'select 1'" >/dev/null 2>&1; then
  echo "проверка подключения «$NAME» → $DB: ok"
  exit 0
fi
echo "проверка подключения «$NAME» → $DB: НЕ УДАЛАСЬ"
exit 1
