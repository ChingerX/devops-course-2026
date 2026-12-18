#!/usr/bin/env bash
set -uo pipefail

PASS=0; FAIL=0

check() {
    local desc="$1" expected="$2" actual="$3"
    if [[ "$actual" == "$expected" ]]; then
        echo "  [OK]   $desc"; ((PASS++))
    else
        echo "  [FAIL] $desc (ожидалось: '$expected', получено: '$actual')"; ((FAIL++))
    fi
}

echo "Аудит конфигурации: $(hostname -f), $(date '+%Y-%m-%d %H:%M')"

echo "[1] Служба SSH"
check "Вход от имени root запрещён"            "no"  "$(sudo sshd -T | awk '/^permitrootlogin/{print $2}')"
check "Парольная аутентификация отключена"     "no"  "$(sudo sshd -T | awk '/^passwordauthentication/{print $2}')"
SSH_PORT="$(sudo sshd -T | awk '/^port/{print $2}')"
check "Порт SSH отличен от 22 (текущий: ${SSH_PORT})" "ok" "$([[ "$SSH_PORT" != "22" && -n "$SSH_PORT" ]] && echo ok || echo "$SSH_PORT")"
check "Параметр MaxAuthTries равен 3"          "3"   "$(sudo sshd -T | awk '/^maxauthtries/{print $2}')"

echo "[2] Межсетевой экран"
check "Межсетевой экран активен" "active" "$(sudo ufw status | awk '/^Status:/{print $2}')"
check "Политика по умолчанию для входящего трафика — deny" "deny" "$(sudo ufw status verbose | awk '/^Default:/{print $2}')"

echo "[3] Учётные записи"
awk -F: '$3>=1000 && $3<65534 {printf "  %s (uid=%s)\n",$1,$3}' /etc/passwd

echo "[4] Веб-сервер"
check "Служба nginx активна" "active" "$(systemctl is-active nginx 2>/dev/null || echo inactive)"
check "Конфигурация nginx синтаксически корректна" "0" "$(sudo nginx -t >/dev/null 2>&1; echo $?)"
CERT_DAYS_SEC="${CERT_CHECK_SEC:-2592000}"
check "Сертификат devops.crt действителен не менее 30 дней" "0" "$(openssl x509 -in /etc/ssl/certs/devops.crt -noout -checkend "${CERT_DAYS_SEC}" >/dev/null 2>&1; echo $?)"
OW_FILES="$(find /var/www/devops-site -perm -o+w 2>/dev/null)"
KEY_PERM="$(sudo stat -c '%a' /etc/ssl/private/devops.key 2>/dev/null || echo missing)"
check "Нет файлов o+w в /var/www/devops-site и права ключа 600" "ok" "$([[ -z "$OW_FILES" && "$KEY_PERM" == "600" ]] && echo ok || echo "ow='${OW_FILES}',key=${KEY_PERM}")"

echo "[5] Контейнеризация"
check "Служба docker активна" "active" "$(systemctl is-active docker 2>/dev/null || echo inactive)"
check "Контейнер СУБД app-db-1 в состоянии healthy" "healthy" "$(docker inspect -f '{{.State.Health.Status}}' app-db-1 2>/dev/null || echo missing)"
EXPOSED_BAD="$(ss -tln | awk '$4 ~ /:(5000|5432)$/ && $4 !~ /^127\.0\.0\.1:/ {print $4}')"
check "Порты 5000 и 5432 не прослушиваются вне 127.0.0.1" "ok" "$([[ -z "$EXPOSED_BAD" ]] && echo ok || echo "$EXPOSED_BAD")"
ENV_PERM="$(stat -c '%a' /home/devops/app/.env 2>/dev/null || echo missing)"
check "Права файла ~/app/.env равны 600" "600" "${ENV_PERM}"

echo "[6] Контрольная работа № 2"
REDIS_CID="$(docker compose --project-directory /home/devops/kr2 ps -q redis 2>/dev/null || true)"
check "Контейнер redis КР2 в состоянии healthy" "healthy" "$([[ -n "$REDIS_CID" ]] && docker inspect -f '{{.State.Health.Status}}' "$REDIS_CID" 2>/dev/null || echo missing)"
KR2_PORT="$(docker compose --project-directory /home/devops/kr2 port app 8001 2>/dev/null || echo missing)"
check "Порт 8001 КР2 опубликован только на 127.0.0.1" "127.0.0.1:8001" "${KR2_PORT}"
KR2_ENV_PERM="$(stat -c '%a' /home/devops/kr2/.env 2>/dev/null || echo missing)"
check "Права файла ~/kr2/.env равны 600" "600" "${KR2_ENV_PERM}"
check "Сертификат kr2.crt действителен не менее 30 дней" "0" "$(openssl x509 -in /etc/ssl/certs/kr2.crt -noout -checkend 2592000 >/dev/null 2>&1; echo $?)"
check "Ресурс kr2 активирован в /etc/nginx/sites-enabled/" "yes" "$([[ -L /etc/nginx/sites-enabled/kr2 ]] && echo yes || echo no)"

echo "Пройдено: $PASS, не пройдено: $FAIL"
[[ $FAIL -eq 0 ]] && exit 0 || exit 1
