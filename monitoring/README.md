# Стек мониторинга DevOps VM (ПР №14)

Конфигурация стека наблюдаемости для VM `devops-vm` (Ubuntu 24.04):
- **Prometheus** (`127.0.0.1:9090`) – сбор метрик по модели pull, хранение временных рядов (7d / 1GB) в томе `prometheus-data`.
- **Grafana** (`127.0.0.1:3000`) – визуализация и дашборд `DevOps VM – Чиркин` (5 панелей), база настроек в томе `grafana-data`.
- **Node Exporter** (`127.0.0.1:9100`) – метрики ОС (CPU, RAM, диски).
- **cAdvisor** (`127.0.0.1:18080`) – метрики Docker-контейнеров.
- **demo** (`monitoring-demo`) – изолированный контейнер без сети (`cpus: 0.5`, `mem_limit: 128m`) для нагрузочных экспериментов.

## Проверка и запуск на VM

```bash
sudo docker compose config -q
sudo docker compose run --rm --no-deps --entrypoint /bin/promtool \
  prometheus check config /etc/prometheus/prometheus.yml
sudo docker compose up -d
sudo docker compose ps
sudo ss -tlnp | grep -E ':(3000|9090|9100|18080)\b'
```

## Доступ через SSH-туннель с хоста

```bash
ssh -i ~/.ssh/devops_vm -N -o ExitOnForwardFailure=yes \
  -L 127.0.0.1:9090:127.0.0.1:9090 \
  -L 127.0.0.1:3000:127.0.0.1:3000 devops@192.168.56.101
```

Интерфейсы доступны локально по адресам `http://127.0.0.1:9090` (Prometheus) и `http://127.0.0.1:3000` (Grafana). При первом входе в Grafana (`admin` / `admin`) обязательно сменить пароль; пароли и содержимое Docker-томов в репозиторий не включаются.

## Импорт дашборда

В Grafana: **Dashboards -> New -> Import**, загрузить `dashboard.json` и выбрать источник данных `Prometheus` (`uid: prometheus-lab`).

## Остановка без потери данных

```bash
sudo docker compose down
```
