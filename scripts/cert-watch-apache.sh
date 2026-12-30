#!/bin/sh
# cert-watch-apache.sh
# Перезапуск Apache при обновлении сертификата Let's Encrypt.
#
# Сертификаты на этом хосте обновляются ВНЕ jail (certbot на хосте), внутри jail
# виден только результат — новые файлы в /usr/local/etc/letsencrypt/{live,archive}.
# Поэтому скрипт сравнивает SHA-256 отпечаток сертификата с сохранённым и при
# изменении перезапускает apache24.
#
# ВАЖНО: graceful на этом хосте не использовать (Apache после SIGUSR1 не поднимается),
# поэтому только rc.d restart с проверкой, что процесс жив.
#
# Запускается из cron (root), раз в 5 минут. Если сертификат не менялся — ничего не делает.
# DRY_RUN=1 — только показать, что сделал бы.

set -u

LIVE_ROOT="/usr/local/etc/letsencrypt/live"
STATE_DIR="/var/db/cert-watch"
HTTPD="/usr/local/sbin/httpd"
APACHECTL="/usr/local/etc/rc.d/apache24"
OPENSSL="/usr/bin/openssl"
SED="/usr/bin/sed"
BASE="/usr/bin/basename"
LOG_TAG="cert-watch-apache"
DRY_RUN="${DRY_RUN:-0}"

log() { /usr/bin/logger -t "$LOG_TAG" -- "$*" 2>/dev/null || true; }

[ -d "$LIVE_ROOT" ] || exit 0
/bin/mkdir -p "$STATE_DIR" || exit 1

changed=""
pending=""

for live in "$LIVE_ROOT"/*; do
    [ -d "$live" ] || continue
    cert="$live/fullchain.pem"
    [ -r "$cert" ] || continue
    name=$("$BASE" "$live")
    fp=$("$OPENSSL" x509 -in "$cert" -noout -fingerprint -sha256 2>/dev/null | "$SED" 's/^.*=//')
    [ -n "$fp" ] || continue
    state="$STATE_DIR/$name.sha256"
    old=$(/bin/cat "$state" 2>/dev/null || true)
    [ "$fp" = "$old" ] && continue
    if [ -z "$old" ]; then
        # первое наблюдение сертификата: запоминаем, но не перезапускаем
        [ "$DRY_RUN" = "1" ] || printf '%s\n' "$fp" > "$state"
        continue
    fi
    changed="$changed $name"
    pending="$pending $name=$fp"
done

[ -n "$changed" ] || exit 0

if [ "$DRY_RUN" = "1" ]; then
    echo "DRY_RUN: certificate changed for:$changed"
    exit 0
fi

log "certificate changed for:$changed"

if ! "$HTTPD" -t >/dev/null 2>&1; then
    log "ERROR: apache config test failed, restart skipped"
    exit 1
fi

"$APACHECTL" restart >/dev/null 2>&1
sleep 2
if ! "$APACHECTL" status >/dev/null 2>&1; then
    # страховка: если restart не поднял — пробуем start
    "$APACHECTL" start >/dev/null 2>&1
    sleep 2
fi

if "$APACHECTL" status >/dev/null 2>&1; then
    log "apache24 restarted on new certificate"
    for item in $pending; do
        n=${item%%=*}
        f=${item#*=}
        printf '%s\n' "$f" > "$STATE_DIR/$n.sha256"
    done
else
    log "ERROR: apache24 is NOT running after restart; state not updated, retry on next run"
    exit 1
fi
