# Конфигурация виртуальной машины devops-vm

## 1. Параметры машины
- **Гипервизор:** Oracle VM VirtualBox 7.1.8 (Windows 11, `--paravirtprovider hyperv --hpet on`)
- **Наименование ВМ:** `devops-vm`
- **ОС:** Ubuntu Server 24.04 LTS (64-bit, без графической подсистемы)
- **Оперативная память:** 2048 МБ
- **Процессор:** 2 ядра (vCPU)
- **Диск:** 25 ГБ, динамически расширяемый VDI (`D:\VirtualBoxVMs\devops-vm\devops-vm.vdi`)

## 2. Сетевые интерфейсы
| Интерфейс | Тип адаптера | IP-адрес | Назначение |
|---|---|---|---|
| `enp0s3` | NAT | `10.0.2.15/24` (DHCP) | Доступ ВМ в Интернет (обновления пакетов, образы Docker) и проброс SSH |
| `enp0s8` | Host-Only (`VirtualBox Host-Only Ethernet Adapter`) | `192.168.56.101/24` (DHCP) | Прямой изолированный доступ с хоста к веб-серверу (`devops.local`, `api.devops.local`) |

Локальное доменное имя узла: `devops-vm.devops.local` (`/etc/hosts`: `127.0.1.1 devops-vm.devops.local devops-vm`).

## 3. Правило проброса портов
- **Адаптер 1 (NAT), правило `ssh`:**
  - Протокол: `TCP`
  - Адрес хостовой системы: `127.0.0.1`
  - Порт хостовой системы: `2222`
  - Адрес гостевой системы: не заполняется
  - Порт гостевой системы: `2222` (изменён с `22` после усиления SSH в ПР №5)

## 4. Учётные записи
- **`student`** (`uid=1000`): начальная учётная запись установки, входит в `sudo`. Вход по SSH запрещён директивой `AllowUsers devops`.
- **`devops`** (`uid=1001`): рабочая административная учётная запись, входит в группы `devops`, `sudo` (и позже `docker`).
  - Аутентификация по SSH: исключительно по открытому ключу `ed25519` (`~/.ssh/devops_vm` на хосте → `/home/devops/.ssh/authorized_keys` на ВМ).
  - Права: `~/.ssh` — `700`, `~/.ssh/authorized_keys` — `600`.
  - Конфигурация клиента (`~/.ssh/config`): алиас `Host devops` (`HostName 127.0.0.1`, `Port 2222`, `User devops`, `IdentityFile ~/.ssh/devops_vm`, `IdentitiesOnly yes`).

## 5. Служба SSH
- **Порт:** `2222/tcp`
- **Режим активации:** юнит `ssh.socket` отключён (`systemctl disable --now ssh.socket`), включён `ssh.service` (`systemctl enable --now ssh.service`).
- **Резервная копия базового файла:** `/etc/ssh/sshd_config.backup`.
- **Файл `50-cloud-init.conf`:** строка `PasswordAuthentication yes` закомментирована, чтобы не перекрывать `99-hardening.conf`.
- **Файл усиления защиты:** `/etc/ssh/sshd_config.d/99-hardening.conf`:
  ```text
  Port 2222
  PermitRootLogin no
  PasswordAuthentication no
  PubkeyAuthentication yes
  PermitEmptyPasswords no
  MaxAuthTries 3
  LoginGraceTime 30
  AllowUsers devops
  X11Forwarding no
  ClientAliveInterval 300
  ClientAliveCountMax 2
  ```
- Проверка: `sudo sshd -t` (OK), `sudo sshd -T` (подтверждены все директивы), `sudo ss -tlnp | grep sshd` (`0.0.0.0:2222` и `[::]:2222`).

## 6. Правила межсетевого экрана (UFW)
- **Состояние:** `active`, журналирование `medium` (`/var/log/ufw.log`).
- **Политики по умолчанию:** `deny (incoming)`, `allow (outgoing)`, `disabled (routed)`.
- **Разрешающие и ограничивающие правила:**
  - `2222/tcp` — `LIMIT IN` (`SSH rate-limited`: блокировка при ≥6 попытках подключения за 30 секунд)
  - `80/tcp` — `ALLOW IN` (`HTTP`)
  - `443/tcp` — `ALLOW IN` (`HTTPS`)

## 7. Снимки состояния VirtualBox
| Снимок | Момент создания |
|---|---|
| `01-clean-install` | Чистая установка Ubuntu Server 24.04 LTS, обновлены пакеты (`apt upgrade`), настроены NAT + Host-Only |
| `02-keys-configured` | Создан пользователь `devops` (`sudo`), настроена ключевая SSH-аутентификация (`ssh devops`) |
| `03-ssh-hardened` | SSH перенесён на порт `2222`, отключён `root` и вход по паролю, обновлён проброс портов |

## 8. Веб-сервер
- **Пакет:** `nginx` (главный процесс — `root`, рабочие процессы — `www-data`).
- **Конфигурация ресурса:** `/etc/nginx/sites-available/devops-site`, активирован символической ссылкой `/etc/nginx/sites-enabled/devops-site`; стандартный ресурс `/etc/nginx/sites-enabled/default` отключён.
- **Перенаправление:** HTTP (`80`) → HTTPS (`443`) с кодом `301` (`return 301 https://$host$request_uri;`).
- **Каталог ресурса:** `/var/www/devops-site`, владелец `devops:devops`, права `755` на каталоги и `644` на файлы (доставляется скриптом `scripts/deploy.sh` через `rsync --delete --chmod=D755,F644`).
- **Журналы:** `/var/log/nginx/devops-site.access.log`, `/var/log/nginx/devops-site.error.log`.
- **TLS-сертификат и ключ:**
  - Сертификат: `/etc/ssl/certs/devops.crt` (права `644`, самоподписанный с `subjectAltName=DNS:devops.local`, срок действия 365 дней).
  - Закрытый ключ: `/etc/ssl/private/devops.key` (права `600`, владелец `root:root`).
  - Команда формирования:
    ```bash
    sudo openssl req -x509 -nodes -days 365 -newkey rsa:2048 \
      -keyout /etc/ssl/private/devops.key -out /etc/ssl/certs/devops.crt \
      -subj "/CN=devops.local" -addext "subjectAltName=DNS:devops.local"
    ```
- **Снимок состояния:** `04-nginx-https` (создан после перевода ресурса на HTTPS).

## 9. Контейнеризация
- **Способ установки и версия Docker Engine:** официальный репозиторий Docker (`download.docker.com/linux/ubuntu`), пакеты `docker-ce`, `docker-ce-cli`, `containerd.io`, `docker-buildx-plugin`, `docker-compose-plugin`. Версия сервера: `29.10.2` (≥ 28.0).
- **Участники группы `docker`:** `devops` (`sudo usermod -aG docker devops`).
- **Расположение проекта на сервере:** `~/app` (`Dockerfile`, `docker-compose.yml`, `app.py`, `requirements.txt`, `.dockerignore`, `.env.example`).
- **Файл секретов:** `~/app/.env` (создаётся только на сервере, права `600`, владелец `devops`, исключён из Git через `.gitignore` и из образа через `.dockerignore`).
- **Публикуемые порты и адреса:** сервис `app` (`devops-app:1.0`, пользователь `app`, не `root`) опубликован строго на `127.0.0.1:5000:5000`; порт СУБД PostgreSQL (`postgres:16-alpine`, `5432`) не опубликован, доступ только внутри изолированной сети `backend` по имени `db`.
- **Именованный том:** `app_db_data` (смонтирован в `/var/lib/postgresql/data`), сохраняет данные при `docker compose down`.
- **Обратный прокси-сервер:** в `/etc/nginx/sites-available/devops-site` добавлен `location /app/` → `proxy_pass http://127.0.0.1:5000/;` с заголовками `Host`, `X-Real-IP`, `X-Forwarded-For`, `X-Forwarded-Proto`. Статический сайт `/` сохранён.
- **Снимок состояния:** `05-docker-compose`.

## 10. Ansible

- **Расположение проекта:** каталог `ansible/` в репозитории `devops-course-2026` (внутри WSL `~/devops-course-2026/ansible`, не на `/mnt/c`).
- **Управляющий узел:** WSL Ubuntu 24.04 (`ansible-core 2.16.3`, `sshpass 1.09`, коллекции `ansible.posix:1.6.2`, `community.docker:4.5.0`, `community.general:9.5.0`).
- **Управляемый узел:** `devops-vm` (Ubuntu Server 24.04 amd64, Host-only `192.168.56.101`, порт SSH `22`, чистый снимок `01-clean-install`).
- **Inventory и учётные записи:**
  - `ansible/inventory/bootstrap.ini` – первичный запуск от `student` по паролю (`--ask-pass --ask-become-pass`);
  - `ansible/inventory/prod.ini` – последующие неинтерактивные запуски от `devops` по ключу `~/.ssh/devops_vm` (без парольной фразы) с `NOPASSWD:ALL`.
- **Роли и ответственность:**
  - `base` – проверка платформы Ubuntu 24.04 amd64, базовые пакеты (`python3-debian`, `python3-requests`), официальный репозиторий и служба Docker Engine;
  - `ssh` – пользователь `devops`, установка открытого ключа, `/etc/sudoers.d/devops` (`validate: visudo -cf %s`), hardening `/etc/ssh/sshd_config.d/00-ansible-hardening.conf` (`validate: sshd -t -f %s`), UFW (`22/tcp`, `80/tcp`, default deny incoming);
  - `nginx` – пакет Nginx, reverse proxy `devops-ci-app.conf.j2` на `127.0.0.1:5000`, отключение `default`, два обработчика (`nginx -t` → `reload`);
  - `app` – добавление `devops` в группу `docker`, загрузка образа по SHA, запуск контейнера с публикацией `127.0.0.1:5000:5000`, ожидание `http://127.0.0.1:5000/health`.
- **Образ GHCR:** `ghcr.io/chingerx/devops-ci-app` (пакет Public, анонимное чтение).
- **Полный SHA:** `f532d495a3dcc0d014ebb52124fe0bb7e04bda5f`.
- **Порт контейнера и проверка:** `127.0.0.1:5000 -> 5000/tcp`, внешний доступ через Nginx `http://192.168.56.101/`, health endpoint `/health`.
- **Команды запуска (из `ansible/`):**
  - первичный запуск: `ansible-playbook -i inventory/bootstrap.ini site.yml --ask-pass --ask-become-pass`;
  - повторный/рабочий запуск: `ansible-playbook site.yml`;
  - read-only аудит: `ansible-playbook verify.yml`.
