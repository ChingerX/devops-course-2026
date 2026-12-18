#!/usr/bin/env bash
# Доставка статического ресурса на devops-vm
# Использование: scripts/deploy.sh [--dry-run]
set -euo pipefail

REMOTE="devops"
REMOTE_DIR="/var/www/devops-site"
SITE_URL="https://devops.local"
CA_CERT="${HOME}/devops.crt"

REPO_ROOT="$(git rev-parse --show-toplevel)"
if command -v cygpath >/dev/null 2>&1; then
    LOCAL_DIR="$(cygpath -u "${REPO_ROOT}/site/")"
    CA_CERT="$(cygpath -w "${HOME}/devops.crt" 2>/dev/null || echo "${HOME}/devops.crt")"
else
    LOCAL_DIR="${REPO_ROOT}/site/"
fi

DRY_RUN=false
if [[ $# -gt 0 ]]; then
    if [[ "$1" == "--dry-run" && $# -eq 1 ]]; then
        DRY_RUN=true
    else
        echo "Использование: $0 [--dry-run]" >&2
        exit 1
    fi
fi

# Требование 4: проверка наличия site/index.html
if [[ ! -f "${LOCAL_DIR}index.html" ]]; then
    echo "ОШИБКА: файл site/index.html отсутствует, деплой отменён." >&2
    exit 1
fi

# Требование 5: проверка отсутствия незафиксированных изменений (вкл. индекс)
if [[ -n "$(git -C "${REPO_ROOT}" status --porcelain)" ]]; then
    echo "ОШИБКА: в репозитории есть незафиксированные изменения, деплой отменён." >&2
    exit 1
fi

SSH_OPTS="ssh -o BatchMode=yes -o ConnectTimeout=5"
[[ -f /d/Tools/rsync/ssh_config ]] && SSH_OPTS="ssh -F /d/Tools/rsync/ssh_config -o BatchMode=yes -o ConnectTimeout=5"
RSYNC_OPTS=(-avz --delete --chmod=D755,F644 -e "${SSH_OPTS}")
if [[ "${DRY_RUN}" == "true" ]]; then
    RSYNC_OPTS+=(--dry-run)
fi

rsync "${RSYNC_OPTS[@]}" "${LOCAL_DIR}" "${REMOTE}:${REMOTE_DIR}/"

if [[ "${DRY_RUN}" == "true" ]]; then
    echo "Пробный запуск (--dry-run) завершён, сервер не изменён."
    exit 0
fi

# Требование 6: проверка доступности с проверкой сертификата (без -k)
if ! curl -fsS --cacert "${CA_CERT}" "${SITE_URL}" > /dev/null; then
    echo "ОШИБКА: ресурс ${SITE_URL} недоступен после деплоя." >&2
    exit 1
fi

COMMIT_HASH="$(git -C "${REPO_ROOT}" rev-parse --short HEAD)"
echo "Деплой успешен! Доставлен коммит: ${COMMIT_HASH}"
exit 0
