# 🐘 PostgreSQL High Availability Cluster

[![Docker Compose](https://img.shields.io/badge/Docker-Compose-2496ED?logo=docker&logoColor=white)](https://docs.docker.com/compose/)
[![PostgreSQL](https://img.shields.io/badge/PostgreSQL-15-4169E1?logo=postgresql&logoColor=white)](https://www.postgresql.org/)
[![Patroni](https://img.shields.io/badge/Patroni-3.0-3C8C40?logo=patroni&logoColor=white)](https://github.com/zalando/patroni)
[![etcd](https://img.shields.io/badge/etcd-3.5-FFAE57?logo=etcd&logoColor=white)](https://etcd.io/)
[![HAProxy](https://img.shields.io/badge/HAProxy-2.6-FF6600?logo=haproxy&logoColor=white)](http://www.haproxy.org/)
[![PgBouncer](https://img.shields.io/badge/PgBouncer-1.20-326C6C?logo=postgresql&logoColor=white)](https://www.pgbouncer.org/)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](https://opensource.org/licenses/MIT)

### 🏗️ Architecture

```mermaid
flowchart TD
    Client[("Clients / Applications")]

    subgraph Balancers ["Load Balancers"]
        HA1["HAProxy1<br>write:5433 / read:5434 / stats:7000"]
        HA2["HAProxy2<br>write:5435 / read:5436 / stats:7001"]
    end

    subgraph PgBouncerLayer ["PgBouncer"]
        PB["PgBouncer :6432<br>pools:<br>testdb_write → HA1:5433<br>testdb_read → HA1:5434"]
    end

    subgraph PatroniPostgres ["Patroni + PostgreSQL"]
        direction LR
        P1["patroni1<br>master :5432<br>/master 200"]
        P2["patroni2<br>replica :5432<br>/replica 200"]
        P3["patroni3<br>replica :5432<br>/replica 200"]
    end

    subgraph Etcd ["etcd Cluster (3 nodes)"]
        E1["etcd1 :2379"]
        E2["etcd2 :2379"]
        E3["etcd3 :2379"]
    end

    Client -->|direct| HA1
    Client -->|direct| HA2
    Client -->|via pool| PB

    PB -->|only HA1| HA1

    HA1 -->|check /master| P1
    HA1 -->|check /replica| P2
    HA1 -->|check /replica| P3
    HA2 -->|check /master| P1
    HA2 -->|check /replica| P2
    HA2 -->|check /replica| P3

    P1 -->|replication| P2
    P1 -->|replication| P3

    P1 -.->|state sync| E1
    P1 -.->|state sync| E2
    P1 -.->|state sync| E3
    P2 -.->|state sync| E1
    P2 -.->|state sync| E2
    P2 -.->|state sync| E3
    P3 -.->|state sync| E1
    P3 -.->|state sync| E2
    P3 -.->|state sync| E3
```

Brief explanation:

**Two HAProxy instances** – provide load balancing and failover.
HAProxy1 serves ports 5433 (write) and 5434 (read); HAProxy2 serves 5435 (write) and 5436 (read) as a backup.

**PgBouncer** – connection pooler that only uses HAProxy1 (demonstration purpose).
In production, a second PgBouncer would be added for full redundancy.

**Patroni** – manages PostgreSQL: elects a master, handles failover, and exposes REST API (/master, /replica) for HAProxy health checks.

**PostgreSQL replication** – asynchronous streaming from the master to replicas.

**etcd** – distributed key‑value store used by Patroni for cluster state coordination (dashed lines indicate control/data exchange, not client traffic).

### 📸 Screenshots

**`make status` – full cluster health overview**

![Status](docs/screenshots/status.png)

**`make test-failover` – automatic master failover**

![Failover](docs/screenshots/failover.png)

**`make test-pgbouncer-pooling` – connection pooling demonstration**

![Pooling](docs/screenshots/pooling.png)



**English** | [Русский](#русская-версия)

---

## English Version

Fully automated PostgreSQL High Availability cluster deployed with Docker Compose.  
Components: **Patroni** + **etcd** (coordination), **HAProxy** (load balancing & failover), **PgBouncer** (connection pooling).

### 🎯 Features

- ✅ **High availability** – automatic master failover.
- ✅ **Traffic splitting** – write port (`5433`) → only master, read port (`5434`) → replicas (round‑robin).
- ✅ **Two HAProxy instances** – eliminates single point of failure on the balancer level.
- ✅ **Connection pooling** – PgBouncer with separate pools for write and read.
- ✅ **Full automation** – Makefile for management, monitoring, backups, testing.
- ✅ **etcd monitoring** – health, quorum, leader checks, failover tests.


**Components:**
- **etcd** (3 nodes) – distributed storage for cluster state (leader, replicas, configuration).
- **Patroni** (3 nodes) – manages PostgreSQL: elects master, configures replication, handles failover.
- **PostgreSQL** (3 nodes) – one master (writes), two replicas (reads).
- **HAProxy** (2 instances) – TCP load balancing:
  - port `5433` / `5435` → only master (checks `/master`)
  - port `5434` / `5436` → round‑robin among replicas (checks `/replica`)
- **PgBouncer** (1 instance) – connection pool with two logical databases:
  - `testdb_write` → HAProxy:5433 (master)
  - `testdb_read`  → HAProxy:5434 (replicas)

> **Note:** In this demonstration, PgBouncer uses only the first HAProxy. For production‑grade fault tolerance, you would either:
> - add a second PgBouncer instance pointing to the second HAProxy, or
> - define additional pools (`testdb_write2`/`testdb_read2`) and place both HAProxy behind a load balancer.

### 🚀 Quick Start
```bash
# 1. Clone the repository
git clone https://github.com/RMagafurov/postgres-ha-docker.git
cd postgres-ha-cluster

# 2. Create .env file from example
make init

# 3. Start the cluster
make up

# 4. Initialize test database and tables
make init-test-data

# 5. Sync PgBouncer users from PostgreSQL
make sync-pgbouncer

# 6. Check cluster status
make status

# 7. Test automatic failover
make test-failover

# 8. See all available commands
make help
```

### 📋 Management Commands (via Makefile)

| Command | Description |
|---------|-------------|
| `make status` | Full cluster status (Patroni, etcd, HAProxy, PgBouncer) |
| `make health` | Quick health checks |
| `make test-failover` | Simulate master failure and automatic failover |
| `make test-write` / `make test-read` | Test write/read via HAProxy |
| `make test-pgbouncer-pooling` | Demonstrate PgBouncer connection pooling |
| `make backup` | Create SQL dump of `testdb` |
| `make restore` | Restore from dump (with confirmation) |
| `make clean` | Remove all containers, volumes, networks (destructive!) |

### 🧪 Failover Test Demonstration

```bash
# Show current master
make get-master

# Stop the master node (simulate crash)
make test-failover

# After ~20 seconds, a new master is elected
# Write port (5433) continues to work
make status
```

### 🔧 Requirements

* Linux / macOS / WSL2
* Docker Engine 20.10+
* Docker Compose 2.0+
* GNU Make
* curl


### 📝 Environment Variables (.env)

Create `.env` from `.env.example`. Key variables:

| Variable | Purpose |
|----------|---------|
| `PATRONI_SUPERUSER_USERNAME` | PostgreSQL admin user |
| `PATRONI_SUPERUSER_PASSWORD` | Admin password |
| `PATRONI_REPLICATION_USERNAME` | Replication user |
| `PATRONI_REPLICATION_PASSWORD` | Replication password |
| `SCOPE` | Patroni cluster name |
| `NETWORK_NAME` | Docker network name (must match docker-compose.yml) |


### 📁 Repository Structure

```
postgres-ha-cluster/
  ├── .gitignore
  ├── LICENSE
  ├── README.md
  ├── Makefile
  ├── docker-compose.yml
  ├── .env.example
  ├── patroni.yml
  ├── Dockerfile.patroni
  ├── Dockerfile.haproxy
  ├── haproxy/
  │  └── haproxy.cfg
  ├── pgbouncer/
  │  └── pgbouncer.ini
  ├── docs/                 (optional: architecture diagram, screenshots)
  └── backups/              (created automatically for dumps)

```

### ⚠️ Known Limitations
- ***PgBouncer uses only first HAProxy*** – For simplicity, PgBouncer is configured to point only to haproxy-write and haproxy-read. High availability of the pooler itself is not implemented in this demo.

### ✅ Tested On

- **OS:** RED OS 8.0 (RHEL‑based)
- **Hypervisor:** Microsoft Hyper‑V (virtual machine)
- **Docker Engine:** 20.10+
- **Docker Compose:** 2.0+

All tests (starting the cluster, failover, connection pooling) were performed in this environment.

### 📄 License

Distributed under the MIT License. See [LICENSE](LICENSE) file for more information.

### 🙏 Acknowledgements

- [Patroni](https://github.com/zalando/patroni) – PostgreSQL HA management.
- [etcd](https://github.com/etcd-io/etcd) – distributed key‑value store.
- [HAProxy](https://www.haproxy.org/) – TCP/HTTP load balancer.
- [PgBouncer](https://www.pgbouncer.org/) – connection pooler.

---

## Русская версия

Полностью автоматизированный отказоустойчивый кластер PostgreSQL, развёрнутый в Docker Compose.  
Компоненты: **Patroni** + **etcd** (координация), **HAProxy** (балансировка и failover), **PgBouncer** (пул соединений).

> **Пояснение к архитектуре и диаграмме см. в разделе [«Архитектура»](#-architecture) выше.**
> 
### 🎯 Особенности

- ✅ **Высокая доступность** – автоматическое переключение мастера при сбое.
- ✅ **Разделение трафика** – порт для записи (`5433`) → только мастер, порт для чтения (`5434`) → реплики (round-robin).
- ✅ **Два HAProxy** – устранение единой точки отказа на уровне балансировщика.
- ✅ **Пулинг соединений** – PgBouncer с отдельными пулами для write и read.
- ✅ **Полная автоматизация** – Makefile для управления, мониторинга, бэкапов, тестирования.
- ✅ **Мониторинг etcd** – проверка здоровья, кворума, лидера, тесты отказоустойчивости.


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

> **Примечание:** В демонстрационной конфигурации PgBouncer использует только первый HAProxy. Для production-отказоустойчивости следует добавить второй PgBouncer (или второй набор пулов) и разместить оба HAProxy за балансировщиком.

### 🚀 Быстрый старт

```bash
# 1. Клонируйте репозиторий
git clone https://github.com/RMagafurov/postgres-ha-docker.git
cd postgres-ha-cluster

# 2. Создайте .env файл из примера
make init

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

# 8. Все доступные команды
make help

```

### 📋 Команды управления (через Makefile)

| Команда | Описание |
|---------|-------------|
| `make status` | Полный статус кластера (Patroni, etcd, HAProxy, PgBouncer) |
| `make health` | Быстрые проверки здоровья |
| `make test-failover` | Имитация падения мастера и автоматическое переключение |
| `make test-write` / `make test-read` | Проверка записи/чтения через HAProxy |
| `make test-pgbouncer-pooling` | Демонстрация пулинга соединений PgBouncer |
| `make backup` | Создание SQL-дампа testdb |
| `make restore` | Восстановление из дампа (с подтверждением) |
| `make clean` | Удаление всех контейнеров, томов, сетей (необратимо!) |

### 🧪 Демонстрация отказоустойчивости

```bash
# Показать текущего мастера
make get-master

# Остановить мастер (имитация аварии)
make test-failover

# ~ через 20 секунд выбирается новый мастер
# Порт записи (5433) продолжает работать
make status
```

### 🔧 Требования

* Linux / macOS / WSL2
* Docker Engine 20.10+
* Docker Compose 2.0+
* GNU Make
* curl


### 📝 Переменные окружения (.env)

Создайте .env из .env.example. Основные переменные:

| Переменная | Назначение                                              |
|----------|---------------------------------------------------------|
| `PATRONI_SUPERUSER_USERNAME` | Администратор PostgreSQL                                |
| `PATRONI_SUPERUSER_PASSWORD` | Пароль администратора                                   |
| `PATRONI_REPLICATION_USERNAME` | Пользователь репликации                                 |
| `PATRONI_REPLICATION_PASSWORD` | Пароль репликации                                       |
| `SCOPE` | Имя кластера Patroni                                    |
| `NETWORK_NAME` | Имя Docker сети (должно совпадать с docker-compose.yml) |


### 📁 Структура репозитория

```
postgres-ha-cluster/
  ├── .gitignore
  ├── LICENSE
  ├── README.md
  ├── Makefile
  ├── docker-compose.yml
  ├── .env.example
  ├── patroni.yml
  ├── Dockerfile.patroni
  ├── Dockerfile.haproxy
  ├── haproxy/
  │  └── haproxy.cfg
  ├── pgbouncer/
  │  └── pgbouncer.ini
  ├── docs/                 (опционально: схема, скриншоты)
  └── backups/              (создаётся автоматически для дампов)

```

### ⚠️ Известные ограничения
- **PgBouncer использует только первый HAProxy** – для простоты PgBouncer настроен только на haproxy-write и haproxy-read. Высокая доступность самого пулера в данной демонстрации не реализована.

### ✅ Тестирование

- **ОС:** РЕД ОС 8.0 (совместима с RHEL)
- **Гипервизор:** Microsoft Hyper‑V (виртуальная машина)
- **Docker Engine:** 20.10+
- **Docker Compose:** 2.0+

Все проверки (запуск кластера, отказоустойчивость, пулинг соединений) выполнены в этом окружении.

### 📄 License

Распространяется под лицензией MIT. Подробнее в файле [LICENSE](LICENSE)

### 🙏 Благодарности

- [Patroni](https://github.com/zalando/patroni) – управление HA PostgreSQL.
- [etcd](https://github.com/etcd-io/etcd) – распределённое хранилище.
- [HAProxy](https://www.haproxy.org/) – балансировщик.
- [PgBouncer](https://www.pgbouncer.org/) – пул соединений.
