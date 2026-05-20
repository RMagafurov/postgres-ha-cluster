# 🐘 PostgreSQL High Availability Cluster
[![Docker Compose](https://img.shields.io/badge/Docker-Compose-2496ED?logo=docker&logoColor=white)](https://docs.docker.com/compose/)
[![PostgreSQL](https://img.shields.io/badge/PostgreSQL-15-4169E1?logo=postgresql&logoColor=white)](https://www.postgresql.org/)
[![Patroni](https://img.shields.io/badge/Patroni-3.0-3C8C40?logo=patroni&logoColor=white)](https://github.com/zalando/patroni)
[![etcd](https://img.shields.io/badge/etcd-3.5-FFAE57?logo=etcd&logoColor=white)](https://etcd.io/)
[![HAProxy](https://img.shields.io/badge/HAProxy-2.6-FF6600?logo=haproxy&logoColor=white)](http://www.haproxy.org/)
[![PgBouncer](https://img.shields.io/badge/PgBouncer-1.20-326C6C?logo=postgresql&logoColor=white)](https://www.pgbouncer.org/)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](https://opensource.org/licenses/MIT)

Полностью автоматизированный отказоустойчивый кластер PostgreSQL, развёрнутый в Docker Compose.  
Компоненты: **Patroni** + **etcd** (координация), **HAProxy** (балансировка и failover), **PgBouncer** (пул соединений).  

## 🎯 Особенности

- ✅ **Высокая доступность** – автоматическое переключение мастера при сбое.
- ✅ **Разделение трафика** – порт для записи (`5433`) → только мастер, порт для чтения (`5434`) → реплики (round-robin).
- ✅ **Два HAProxy** – устранение единой точки отказа на уровне балансировщика.
- ✅ **Пулинг соединений** – PgBouncer с отдельными пулами для write и read.
- ✅ **Полная автоматизация** – Makefile для управления, мониторинга, бэкапов, тестирования.
- ✅ **Мониторинг etcd** – проверка здоровья, кворума, лидера, тесты отказоустойчивости.

## 🏗️ Архитектура

![Architecture](docs/architecture.png)

**Компоненты:**
- **etcd** (3 узла) – распределённое хранилище состояния кластера (лидер, реплики, конфигурация).
- **Patroni** (3 узла) – управляет PostgreSQL: выбирает мастера, настраивает репликацию, обрабатывает failover.
- **PostgreSQL** (3 узла) – один мастер (запись), две реплики (чтение).
- **HAProxy** (2 экземпляра) – балансировка TCP-трафика:
  - порт `5433` / `5435` → только мастер (проверка `/master`)
  - порт `5434` / `5436` → round‑robin между репликами (проверка `/replica`)
- **PgBouncer** (1 экземпляр) – пул соединений с двумя логическими БД:
  - `testdb_write` → HAProxy:5433 (мастер)
  - `testdb_read`  → HAProxy:5434 (реплики)

## 🚀 Быстрый старт

```bash
# 1. Клонируйте репозиторий
git clone https://github.com/RMagafurov/postgres-ha-cluster.git
cd postgres-ha-cluster

# 2. Создайте .env файл из примера
make init
# (при необходимости отредактируйте пароли в .env)

# 3. Запустите кластер
make up

# 4. Инициализируйте тестовую базу данных и таблицы
make init-test-data

# 5. Синхронизируйте пользователей для PgBouncer
make sync-pgbouncer

# 6. Проверьте статус
make status

# 7. Тестирование failover
make test-failover

# 8. Help PostgreSQL HA Cluster Makefile
make help
