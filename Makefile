# ============================================
# PostgreSQL HA Cluster Makefile
# ============================================

# Loading variables from .env if the file exists
-include .env
export

.PHONY: help build up down restart status logs ps
.PHONY: backup restore clean test-failover
.PHONY: sync-pgbouncer init test-write test-read test-read-pgbouncer health
.PHONY: show-topology get-master get-replica
.PHONY: create-test-db drop-test-db init-test-data show-test-data reset-test-db
.PHONY: add-test-user delete-test-user
.PHONY: psql psql-master psql-replica psql-pgbouncer show-scram
.PHONY: etcd-health etcd-status etcd-members etcd-leader etcd-quorum
.PHONY: etcd-test-rw etcd-diagnostic etcd-failover-test

# Default target
help:
	@echo "============================================================"
	@echo "     PostgreSQL HA Cluster Management Commands"
	@echo "============================================================"
	@echo ""
	@echo "Build & Deploy:"
	@echo "  make build        - Build Patroni Docker image"
	@echo "  make up           - Build (if needed) and start cluster"
	@echo "  make down         - Stop cluster"
	@echo "  make restart      - Restart cluster"
	@echo "  make rebuild      - Rebuild image and restart cluster"
	@echo ""
	@echo "Monitoring:"
	@echo "  make status       - Show cluster status"
	@echo "  make logs         - Follow all logs"
	@echo "  make ps           - Show container status"
	@echo "  make health       - Health checks"
	@echo "  make show-topology - Show detailed cluster topology"
	@echo ""
	@echo "Database Access:"
	@echo "  make psql         - Connect to testdb via HAProxy (load balanced)"
	@echo "  make psql-master  - Connect to current MASTER dynamically"
	@echo "  make psql-replica - Connect to REPLICA (choose or random)"
	@echo "  make psql-pgbouncer - Connect to testdb via PgBouncer"
	@echo "  make get-master   - Show current master node name"
	@echo "  make get-replica  - Show current replica node name"
	@echo "  make show-scram   - Show SCRAM hashes for admin and replicator"
	@echo ""
	@echo "Test Database (testdb):"
	@echo "  make create-test-db   - Create testdb database"
	@echo "  make drop-test-db     - Drop testdb (with confirmation)"
	@echo "  make init-test-data   - Create users table with sample records"
	@echo "  make show-test-data   - Show all users from testdb"
	@echo "  make reset-test-db    - Reset testdb (drop and recreate with data)"
	@echo "  make add-test-user    - Add a new test user (interactive)"
	@echo "  make delete-test-user - Delete a user by username (interactive)"
	@echo ""
	@echo "etcd Management:"
	@echo "  make etcd-health       - Check health of all etcd nodes"
	@echo "  make etcd-status       - Show etcd cluster status"
	@echo "  make etcd-members      - List etcd cluster members"
	@echo "  make etcd-leader       - Show current etcd leader"
	@echo "  make etcd-quorum       - Check if etcd has quorum"
	@echo "  make etcd-test-rw      - Test read/write operations in etcd"
	@echo "  make etcd-diagnostic   - Full etcd diagnostics"
	@echo "  make etcd-failover-test - Test etcd failover (stops leader)"
	@echo ""
	@echo "PgBouncer Management:"
	@echo "  make test-write-pgbouncer - Check PgBouncer write pool (master)"
	@echo "  make test-read-pgbouncer  - Check PgBouncer read pool (replica)"
	@echo "  make pgbouncer-stats      - Show PgBouncer pool statistics"
	@echo "  make test-pgbouncer-pooling - Demonstrate connection pooling"
	@echo ""
	@echo "Backup & Recovery:"
	@echo "  make backup       - Backup testdb database (with --clean)"
	@echo "  make restore      - Restore testdb from backup (replaces data)"
	@echo "  make sync-pgbouncer - Sync PgBouncer users from PostgreSQL"
	@echo ""
	@echo "Testing:"
	@echo "  make test-failover     - Test automatic failover (stops master)"
	@echo "  make test-write        - Test write via HAProxy (adds test_user_*)"
	@echo "  make test-read         - Test read via HAProxy (counts users)"
	@echo ""
	@echo "Utilities:"
	@echo "  make init         - Initialize .env file from template"
	@echo "  make clean        - Remove all containers, networks, and volumes"
	@echo ""


# ============================================
# Build & Deploy
# ============================================

build:
	@echo "Building Patroni Docker image..."
	docker build -t postgres-patroni-cluster:latest -f Dockerfile.patroni .
	@echo "Image built successfully"

up: build
	@if [ ! -f pgbouncer/userlist.txt ]; then \
		echo "⚠️  pgbouncer/userlist.txt not found. Creating minimal version..."; \
		mkdir -p pgbouncer; \
		echo "\"admin\" \"$(PATRONI_SUPERUSER_PASSWORD)\"" > pgbouncer/userlist.txt; \
		echo "\"replicator\" \"$(PATRONI_REPLICATION_PASSWORD)\"" >> pgbouncer/userlist.txt; \
		echo "✅ Created. Run 'make sync-pgbouncer' after cluster starts."; \
	fi
	@echo "Starting PostgreSQL HA cluster..."
	@if [ ! -f .env ]; then \
		echo "Error: .env file not found!"; \
		echo "Run 'make init' to create it"; \
		exit 1; \
	fi
	docker compose up -d
	@echo "Waiting for cluster initialization..."
	@sleep 15
	@echo "============================================================"
	@echo "Patroni Cluster Status:"
	@docker exec patroni1 patronictl -c /etc/patroni/patroni.yml list 2>/dev/null || echo "Cluster not running"
	@echo ""
	@echo "etcd Cluster Status:"
	@docker exec etcd1 etcdctl endpoint status --cluster -w table 2>/dev/null || echo "etcd not running"
	@echo "============================================================"

down:
	@echo "Stopping cluster..."
	docker compose down
	@echo "Cluster stopped"

restart: down up

rebuild: down build up

# ============================================
# Monitoring
# ============================================

show-topology:
	@echo "============================================================"
	@echo "Current Cluster Topology:"
	@echo "============================================================"
	@docker exec patroni1 patronictl -c /etc/patroni/patroni.yml list
	@echo ""
	@echo "Master:"
	@docker exec patroni1 patronictl -c /etc/patroni/patroni.yml list | grep Leader | awk '{print "  " $$2 " (Port: " $$4 ")"}' || echo "  None"
	@echo ""
	@echo "Replicas:"
	@docker exec patroni1 patronictl -c /etc/patroni/patroni.yml list | grep Replica | awk '{print "  " $$2 " (Port: " $$4 ")"}' || echo "  None"
	@echo "============================================================"

status:
	@echo "============================================================"
	@echo "                 PostgreSQL HA Cluster Status"
	@echo "============================================================"
	@echo ""
	@echo "--- Patroni Cluster ---"
	@docker exec patroni1 patronictl -c /etc/patroni/patroni.yml list 2>/dev/null || echo "Cluster not running"
	@echo ""
	@echo "--- etcd Cluster ---"
	@docker exec etcd1 etcdctl endpoint status --cluster -w table 2>/dev/null || echo "etcd not running"
	@echo ""
	@echo "--- HAProxy Instances ---"
	@echo -n "  HAProxy1 (haproxy): "
	@docker ps --format '{{.Names}}' | grep -q "^haproxy$$" && echo "✅ running" || echo "❌ stopped"
	@echo -n "    Write port 5433:  "
	@docker run --rm --network $(NETWORK_NAME) -e PGPASSWORD=$(PATRONI_SUPERUSER_PASSWORD) postgres:15 psql -h haproxy -p 5433 -U admin -d testdb -c "SELECT 1" >/dev/null 2>&1 && echo "✅ reachable" || echo "❌ unreachable"
	@echo -n "    Read  port 5434:  "
	@docker run --rm --network $(NETWORK_NAME) -e PGPASSWORD=$(PATRONI_SUPERUSER_PASSWORD) postgres:15 psql -h haproxy -p 5434 -U admin -d testdb -c "SELECT 1" >/dev/null 2>&1 && echo "✅ reachable" || echo "❌ unreachable"
	@echo -n "    Stats port 7000:  "
	@curl -s -o /dev/null -w "%{http_code}"  http://localhost:7000/stats 2>/dev/null | grep -q 200 && echo "✅ OK" || echo "❌ FAILED"
	@echo -n "  HAProxy2 (haproxy2): "
	@docker ps --format '{{.Names}}' | grep -q "^haproxy2$$" && echo "✅ running" || echo "❌ stopped"
	@echo -n "    Write port 5435:  "
	@docker run --rm --network $(NETWORK_NAME) -e PGPASSWORD=$(PATRONI_SUPERUSER_PASSWORD) postgres:15 psql -h haproxy2 -p 5433 -U admin -d testdb -c "SELECT 1" >/dev/null 2>&1 && echo "✅ reachable" || echo "❌ unreachable"
	@echo -n "    Read  port 5436:  "
	@docker run --rm --network $(NETWORK_NAME) -e PGPASSWORD=$(PATRONI_SUPERUSER_PASSWORD) postgres:15 psql -h haproxy2 -p 5434 -U admin -d testdb -c "SELECT 1" >/dev/null 2>&1 && echo "✅ reachable" || echo "❌ unreachable"
	@echo -n "    Stats port 7001:  "
	@curl -s -o /dev/null -w "%{http_code}"  http://localhost:7001/stats 2>/dev/null | grep -q 200 && echo "✅ OK" || echo "❌ FAILED"
	@echo ""
	@echo "--- PgBouncer ---"
	@echo -n "  Container: "
	@docker ps --format '{{.Names}}' | grep -q "^pgbouncer$$" && echo "✅ running" || echo "❌ stopped"
	@echo -n "  Port 6432:        "
	@docker run --rm --network $(NETWORK_NAME) -e PGPASSWORD=$(PATRONI_SUPERUSER_PASSWORD) postgres:15 psql -h pgbouncer -p 6432 -U admin -d testdb -c "SELECT 1" >/dev/null 2>&1 && echo "✅ reachable" || echo "❌ unreachable"
	@echo ""
	@echo "--- Load Balancing Summary ---"
	@echo "  Write requests (INSERT/UPDATE/DELETE) → HAProxy :5433 or :5435 → Master"
	@echo "  Read  requests (SELECT)              → HAProxy :5434 or :5436 → Replicas (round-robin)"
	@echo "============================================================"

logs:
	@echo "Following logs (Ctrl+C to exit)..."
	docker compose logs -f --tail=50

ps:
	docker compose ps

health:
	@echo "Health checks:"
	@echo -n "  Patroni REST API (port 8008): "
	@curl -s -o /dev/null -w "%{http_code}" http://localhost:8008/patroni 2>/dev/null | grep -q 200 && echo "OK" || echo "FAILED"
	@echo -n "  HAProxy1 Write (5433): "
	@docker run --rm --network $(NETWORK_NAME) -e PGPASSWORD=$(PATRONI_SUPERUSER_PASSWORD) postgres:15 psql -h haproxy -p 5433 -U admin -d testdb -c "SELECT 1" >/dev/null 2>&1 && echo "OK" || echo "FAILED"
	@echo -n "  HAProxy1 Read (5434): "
	@docker run --rm --network $(NETWORK_NAME) -e PGPASSWORD=$(PATRONI_SUPERUSER_PASSWORD) postgres:15 psql -h haproxy -p 5434 -U admin -d testdb -c "SELECT 1" >/dev/null 2>&1 && echo "OK" || echo "FAILED"
	@echo -n "  HAProxy2 Write (5435): "
	@docker run --rm --network $(NETWORK_NAME) -e PGPASSWORD=$(PATRONI_SUPERUSER_PASSWORD) postgres:15 psql -h haproxy2 -p 5433 -U admin -d testdb -c "SELECT 1" >/dev/null 2>&1 && echo "OK" || echo "FAILED"
	@echo -n "  HAProxy2 Read (5436): "
	@docker run --rm --network $(NETWORK_NAME) -e PGPASSWORD=$(PATRONI_SUPERUSER_PASSWORD) postgres:15 psql -h haproxy2 -p 5434 -U admin -d testdb -c "SELECT 1" >/dev/null 2>&1 && echo "OK" || echo "FAILED"
	@echo -n "  PgBouncer (port 6432): "
	@docker run --rm --network $(NETWORK_NAME) -e PGPASSWORD=$(PATRONI_SUPERUSER_PASSWORD) postgres:15 psql -h pgbouncer -p 6432 -U admin -d testdb -c "SELECT 1" >/dev/null 2>&1 && echo "OK" || echo "FAILED"

test-write-route:
	@echo "Write request (via HAProxy1:5433) will go to MASTER:"
	@docker run --rm --network $(NETWORK_NAME) -e PGPASSWORD=$(PATRONI_SUPERUSER_PASSWORD) postgres:15 psql -h haproxy -p 5433 -U admin -d testdb -c "SELECT inet_server_addr() as server;"

test-read-route:
	@echo "Read request (via HAProxy1:5434) may go to any REPLICA:"
	@docker run --rm --network $(NETWORK_NAME) -e PGPASSWORD=$(PATRONI_SUPERUSER_PASSWORD) postgres:15 psql -h haproxy -p 5434 -U admin -d testdb -c "SELECT inet_server_addr() as server;"

# Аналогично для второго HAProxy
test-write-route2:
	@echo "Write request (via HAProxy2:5435) will go to MASTER:"
	@docker run --rm --network $(NETWORK_NAME) -e PGPASSWORD=$(PATRONI_SUPERUSER_PASSWORD) postgres:15 psql -h haproxy2 -p 5433 -U admin -d testdb -c "SELECT inet_server_addr() as server;"

test-read-route2:
	@echo "Read request (via HAProxy2:5436) may go to any REPLICA:"
	@docker run --rm --network $(NETWORK_NAME) -e PGPASSWORD=$(PATRONI_SUPERUSER_PASSWORD) postgres:15 psql -h haproxy2 -p 5434 -U admin -d testdb -c "SELECT inet_server_addr() as server;"

# ============================================
# Test Database Management (testdb)
# ============================================

create-test-db:
	@echo "Creating test database..."
	@MASTER=$$(docker exec patroni1 patronictl -c /etc/patroni/patroni.yml list | grep Leader | awk '{print $$2}'); \
	if [ -z "$$MASTER" ]; then \
		echo "❌ No master found!"; \
		exit 1; \
	fi; \
	docker exec $$MASTER psql -U admin -d postgres -c "CREATE DATABASE testdb;" 2>/dev/null && echo "✅ Database 'testdb' created" || echo "⚠️ Database 'testdb' already exists"

drop-test-db:
	@echo "⚠️  WARNING: This will delete testdb and all its data!"
	@read -p "Are you sure? (yes/no): " CONFIRM; \
	if [ "$$CONFIRM" != "yes" ]; then \
		echo "❌ Drop cancelled"; \
		exit 1; \
	fi
	@MASTER=$$(docker exec patroni1 patronictl -c /etc/patroni/patroni.yml list | grep Leader | awk '{print $$2}'); \
	if [ -z "$$MASTER" ]; then \
		echo "❌ No master found!"; \
		exit 1; \
	fi; \
	docker exec $$MASTER psql -U admin -d postgres -c "DROP DATABASE IF EXISTS testdb;" && echo "✅ Database 'testdb' dropped"

init-test-data: create-test-db
	@echo "Initializing test data..."
	@MASTER=$$(docker exec patroni1 patronictl -c /etc/patroni/patroni.yml list | grep Leader | awk '{print $$2}'); \
	if [ -z "$$MASTER" ]; then \
		echo "❌ No master found!"; \
		exit 1; \
	fi; \
	docker exec $$MASTER psql -U admin -d testdb -c "CREATE TABLE IF NOT EXISTS users (id SERIAL PRIMARY KEY, username VARCHAR(100) NOT NULL UNIQUE, email VARCHAR(255) NOT NULL, created_at TIMESTAMPTZ DEFAULT NOW());" 2>/dev/null || true; \
	docker exec $$MASTER psql -U admin -d testdb -c "INSERT INTO users (username, email) VALUES ('ivanov', 'ivanov@example.com'), ('petrov', 'petrov@example.com'), ('sidorov', 'sidorov@example.com') ON CONFLICT (username) DO NOTHING;" && echo "✅ Test data initialized (users table with 3 records)"

show-test-data:
	@echo "============================================================"
	@echo "📊 Database: testdb - Users Table"
	@echo "============================================================"
	@MASTER=$$(docker exec patroni1 patronictl -c /etc/patroni/patroni.yml list | grep Leader | awk '{print $$2}'); \
	if [ -z "$$MASTER" ]; then \
		echo "❌ No master found!"; \
		exit 1; \
	fi; \
	docker exec $$MASTER psql -U admin -d testdb -c "SELECT id, username, email, TO_CHAR(created_at, 'YYYY-MM-DD HH24:MI:SS') as created_at FROM users ORDER BY id;" 2>/dev/null || echo "❌ Table 'users' not found"
	@echo "============================================================"
	@MASTER=$$(docker exec patroni1 patronictl -c /etc/patroni/patroni.yml list | grep Leader | awk '{print $$2}'); \
	docker exec $$MASTER psql -U admin -d testdb -c "SELECT COUNT(*) as total_users FROM users;" 2>/dev/null || echo ""

reset-test-db: drop-test-db init-test-data
	@echo "✅ Test database reset complete"

add-test-user:
	@read -p "Enter username: " USERNAME; \
	read -p "Enter email: " EMAIL; \
	MASTER=$$(docker exec patroni1 patronictl -c /etc/patroni/patroni.yml list | grep Leader | awk '{print $$2}'); \
	if [ -z "$$MASTER" ]; then \
		echo "❌ No master found!"; \
		exit 1; \
	fi; \
	docker exec $$MASTER psql -U admin -d testdb -c "INSERT INTO users (username, email) VALUES ('$$USERNAME', '$$EMAIL') ON CONFLICT (username) DO UPDATE SET email = EXCLUDED.email RETURNING *;" && echo "✅ User '$$USERNAME' added/updated"

delete-test-user:
	@read -p "Enter username to delete: " USERNAME; \
	read -p "Are you sure? (yes/no): " CONFIRM; \
	if [ "$$CONFIRM" = "yes" ]; then \
		MASTER=$$(docker exec patroni1 patronictl -c /etc/patroni/patroni.yml list | grep Leader | awk '{print $$2}'); \
		if [ -z "$$MASTER" ]; then \
			echo "❌ No master found!"; \
			exit 1; \
		fi; \
		docker exec $$MASTER psql -U admin -d testdb -c "DELETE FROM users WHERE username = '$$USERNAME' RETURNING *;" && echo "✅ User '$$USERNAME' deleted"; \
	else \
		echo "❌ Delete cancelled"; \
	fi

# ============================================
# Database Access (testdb)
# ============================================

psql:
	@echo "🔌 Connecting to testdb via HAProxy (port 5433)..."
	@docker run --rm -it --network $(NETWORK_NAME) -e PGPASSWORD=$(PATRONI_SUPERUSER_PASSWORD) postgres:15 psql -h haproxy -p 5433 -U admin -d testdb

get-master:
	@docker exec patroni1 patronictl -c /etc/patroni/patroni.yml list | grep Leader | awk '{print $$2}'

get-replica:
	@docker exec patroni1 patronictl -c /etc/patroni/patroni.yml list | grep Replica | awk '{print $$2}' | head -1

psql-master:
	@echo "🔌 Connecting to MASTER (dynamic detection)..."
	@MASTER=$$(docker exec patroni1 patronictl -c /etc/patroni/patroni.yml list | grep Leader | awk '{print $$2}'); \
	if [ -z "$$MASTER" ]; then \
		echo "❌ No master found!"; \
		exit 1; \
	fi; \
	echo "Current master: $$MASTER"; \
	docker run --rm -it --network $(NETWORK_NAME) -e PGPASSWORD=$(PATRONI_SUPERUSER_PASSWORD) postgres:15 psql -h $$MASTER -p 5432 -U admin -d testdb

psql-replica:
	@echo "============================================================"
	@echo "Available Replicas:"
	@echo "============================================================"
	@docker exec patroni1 patronictl -c /etc/patroni/patroni.yml list | grep Replica | awk '{print "  " $$2 " (Lag: " $$7 ")"}'
	@echo "============================================================"
	@read -p "Enter replica name (or press Enter for random): " REPLICA; \
	if [ -z "$$REPLICA" ]; then \
		REPLICA=$$(docker exec patroni1 patronictl -c /etc/patroni/patroni.yml list | grep Replica | awk '{print $$2}' | shuf | head -1); \
		echo "Randomly selected: $$REPLICA"; \
	fi; \
	if [ -z "$$REPLICA" ]; then \
		echo "❌ No replica found!"; \
		exit 1; \
	fi; \
	echo "🔌 Connecting to replica: $$REPLICA"; \
	docker run --rm -it --network $(NETWORK_NAME) -e PGPASSWORD=$(PATRONI_SUPERUSER_PASSWORD) postgres:15 psql -h $$REPLICA -p 5432 -U admin -d testdb

psql-pgbouncer:
	@echo "🔌 Connecting to testdb via PgBouncer (port 6432)..."
	@docker run --rm -it --network $(NETWORK_NAME) -e PGPASSWORD=$(PATRONI_SUPERUSER_PASSWORD) postgres:15 psql -h pgbouncer -p 6432 -U admin -d testdb

sync-pgbouncer:
	@echo "Syncing PgBouncer userlist from PostgreSQL..."
	@docker exec patroni1 psql -U admin -d postgres -t -c "SELECT '\"' || usename || '\"' || ' ' || '\"' || passwd || '\"' FROM pg_shadow WHERE usename IN ('admin', 'replicator');" > pgbouncer/userlist.txt
	@docker compose restart pgbouncer
	@echo "✅ PgBouncer userlist updated and restarted"

show-scram:
	@echo "SCRAM hashes for admin and replicator:"
	@docker exec patroni1 psql -U admin -d postgres -t -c "SELECT '\"' || usename || '\"' || ' ' || '\"' || passwd || '\"' FROM pg_shadow WHERE usename IN ('admin', 'replicator');"


# ============================================
# etcd Cluster Management
# ============================================

# Checking the health of all etcd nodes
etcd-health:
	@echo "============================================================"
	@echo "etcd Cluster Health Check:"
	@echo "============================================================"
	@for node in etcd1 etcd2 etcd3; do \
		echo -n "  $$node: "; \
		docker exec $$node etcdctl endpoint health 2>/dev/null | grep -q "healthy" && echo "✅ healthy" || echo "❌ unhealthy"; \
	done
	@echo "============================================================"

# ETCD cluster status
etcd-status:
	@echo "============================================================"
	@echo "etcd Cluster Status:"
	@echo "============================================================"
	@docker exec etcd1 etcdctl endpoint status --cluster -w table 2>/dev/null || echo "etcd not running"
	@echo "============================================================"

# ETCD cluster members
etcd-members:
	@echo "============================================================"
	@echo "etcd Cluster Members:"
	@echo "============================================================"
	@docker exec etcd1 etcdctl member list -w table 2>/dev/null || echo "etcd not running"
	@echo "============================================================"

# Checking the etcd leader
etcd-leader:
	@echo "============================================================"
	@echo "etcd Cluster Leader:"
	@echo "============================================================"
	@docker exec etcd1 etcdctl endpoint status --cluster -w table 2>/dev/null | awk -F'|' 'NR>1 && $$6 ~ /true/ {gsub(/^[ \t]+|[ \t]+$$/, "", $$2); gsub(/^[ \t]+|[ \t]+$$/, "", $$3); print "  Leader endpoint: " $$2 "\n  Leader ID: " $$3}'
	@echo "============================================================"

# etcd write/read test
etcd-test-rw:
	@echo "============================================================"
	@echo "Testing etcd Read/Write Operations:"
	@echo "============================================================"
	@TEST_KEY="/test/$$(date +%s)"; \
	TEST_VALUE="test_value_$$(date +%s)"; \
	echo "  Writing: $$TEST_KEY = $$TEST_VALUE"; \
	docker exec etcd1 etcdctl put $$TEST_KEY "$$TEST_VALUE" >/dev/null && echo "  ✅ Write successful" || echo "  ❌ Write failed"; \
	echo "  Reading: $$TEST_KEY"; \
	READ_VALUE=$$(docker exec etcd1 etcdctl get $$TEST_KEY --print-value-only 2>/dev/null); \
	if [ "$$READ_VALUE" = "$$TEST_VALUE" ]; then \
		echo "  ✅ Read successful (value matches)"; \
	else \
		echo "  ❌ Read failed (expected: $$TEST_VALUE, got: $$READ_VALUE)"; \
	fi; \
	docker exec etcd1 etcdctl del $$TEST_KEY >/dev/null && echo "  ✅ Cleanup successful" || echo "  ⚠️  Cleanup failed"
	@echo "============================================================"

# Checking the etcd quorum
etcd-quorum:
	@echo "============================================================"
	@echo "etcd Cluster Quorum Check:"
	@echo "============================================================"
	@HEALTHY_NODES=$$(for node in etcd1 etcd2 etcd3; do \
		docker exec $$node etcdctl endpoint health 2>/dev/null | grep -q "healthy" && echo "1"; \
	done | wc -l); \
	echo "  Healthy nodes: $$HEALTHY_NODES/3"; \
	if [ $$HEALTHY_NODES -ge 2 ]; then \
		echo "  ✅ Quorum achieved (need 2+ nodes)"; \
	else \
		echo "  ❌ No quorum! Cluster may be unavailable"; \
	fi
	@echo "============================================================"

# Complete etcd diagnostics
etcd-diagnostic:
	@echo "============================================================"
	@echo "etcd FULL DIAGNOSTIC"
	@echo "============================================================"
	@$(MAKE) --no-print-directory etcd-status
	@echo ""
	@$(MAKE) --no-print-directory etcd-health
	@echo ""
	@$(MAKE) --no-print-directory etcd-members
	@echo ""
	@$(MAKE) --no-print-directory etcd-quorum
	@echo ""
	@$(MAKE) --no-print-directory etcd-test-rw


# etcd fault tolerance test
etcd-failover-test:
	@echo "============================================================"
	@echo "Testing etcd Failover (stopping leader)"
	@echo "============================================================"
	@LEADER_ENDPOINT=$$(docker exec etcd1 etcdctl endpoint status --cluster -w table 2>/dev/null | awk -F'|' 'NR>1 && $$6 ~ /true/ {gsub(/^[ \t]+|[ \t]+$$/, "", $$2); print $$2}'); \
	if [ -z "$$LEADER_ENDPOINT" ]; then \
		echo "❌ Cannot determine current leader"; \
		exit 1; \
	fi; \
	echo "Current leader endpoint: $$LEADER_ENDPOINT"; \
	LEADER_NODE=$$(echo $$LEADER_ENDPOINT | sed 's|http://||' | cut -d: -f1); \
	echo "Leader node: $$LEADER_NODE"; \
	echo ""; \
	echo "Stopping leader node..."; \
	docker stop $$LEADER_NODE; \
	echo "⏳ Waiting for new leader election (15 seconds)..."; \
	sleep 15; \
	echo ""; \
	echo "New cluster status:"; \
	docker exec etcd1 etcdctl endpoint status --cluster -w table 2>/dev/null || echo "etcd cluster degraded"; \
	echo ""; \
	echo "Starting stopped node..."; \
	docker start $$LEADER_NODE; \
	sleep 5; \
	echo "✅ Failover test completed"; \
	$(MAKE) --no-print-directory etcd-health


# ============================================
# Backup & Recovery
# ============================================

backup:
	@echo "Creating backup of testdb..."
	@BACKUP_DIR="./backups"; \
	mkdir -p $$BACKUP_DIR; \
	BACKUP_FILE="$$BACKUP_DIR/testdb_$$(date +%Y%m%d_%H%M%S).sql"; \
	MASTER=$$(docker exec patroni1 patronictl -c /etc/patroni/patroni.yml list | grep Leader | awk '{print $$2}'); \
	if [ -z "$$MASTER" ]; then \
		echo "❌ No master found!"; \
		exit 1; \
	fi; \
	docker exec $$MASTER pg_dump --clean --if-exists -U admin -d testdb > $$BACKUP_FILE && \
	echo "✅ Backup saved to: $$BACKUP_FILE" || echo "❌ Backup failed"

restore:
	@echo "Available backups:"
	@ls -la ./backups/*.sql 2>/dev/null || echo "No backups found"
	@echo ""
	@read -p "Enter backup filename to restore (full path): " BACKUP_FILE; \
	if [ ! -f "$$BACKUP_FILE" ]; then \
		echo "❌ Backup file not found: $$BACKUP_FILE"; \
		exit 1; \
	fi; \
	MASTER=$$(docker exec patroni1 patronictl -c /etc/patroni/patroni.yml list | grep Leader | awk '{print $$2}'); \
	if [ -z "$$MASTER" ]; then \
		echo "❌ No master found!"; \
		exit 1; \
	fi; \
	echo "⚠️  WARNING: This will REPLACE all data in testdb!"; \
	read -p "Are you sure? (yes/no): " CONFIRM; \
	if [ "$$CONFIRM" != "yes" ]; then \
		echo "❌ Restore cancelled"; \
		exit 1; \
	fi; \
	echo "Dropping and recreating testdb..."; \
	docker exec $$MASTER psql -U admin -d postgres -c "DROP DATABASE IF EXISTS testdb WITH (FORCE);"; \
	docker exec $$MASTER psql -U admin -d postgres -c "CREATE DATABASE testdb;"; \
	echo "Restoring from: $$BACKUP_FILE"; \
	docker exec -i $$MASTER psql -U admin -d testdb < $$BACKUP_FILE && \
	echo "✅ Restore completed successfully" || echo "❌ Restore failed"

# ============================================
# Testing
# ============================================

test-failover:
	@echo "============================================================"
	@echo "🔄 Testing automatic failover..."
	@echo "============================================================"
	@CURRENT_MASTER=$$(docker exec patroni1 patronictl -c /etc/patroni/patroni.yml list | grep Leader | awk '{print $$2}'); \
	echo "Current master: $$CURRENT_MASTER"; \
	echo "Stopping master node..."; \
	docker stop $$CURRENT_MASTER; \
	echo "⏳ Waiting for failover (20 seconds)..."; \
	sleep 20; \
	WORKING_NODE=$$(docker ps --format '{{.Names}}' | grep -E 'patroni[123]' | head -1); \
	echo "New cluster state (via $$WORKING_NODE):"; \
	docker exec $$WORKING_NODE patronictl -c /etc/patroni/patroni.yml list; \
	echo "Testing write operation via HAProxy after failover..."; \
	TEST_VALUE="failover_test_$$(date +%s)"; \
	if docker run --rm --network $(NETWORK_NAME) -e PGPASSWORD=$(PATRONI_SUPERUSER_PASSWORD) postgres:15 psql -h haproxy -p 5433 -U admin -d testdb -c "INSERT INTO users (username, email) VALUES ('$$TEST_VALUE', '$$TEST_VALUE@test.com') ON CONFLICT DO NOTHING" 2>/dev/null; then \
		echo "✅ Write successful - new master is accepting writes."; \
	else \
		echo "❌ Write failed - cluster not healthy after failover."; \
	fi; \
	echo "Restarting old master node..."; \
	docker start $$CURRENT_MASTER; \
	sleep 5; \
	echo "Final cluster state (after restart):"; \
	docker exec $$WORKING_NODE patronictl -c /etc/patroni/patroni.yml list; \
	echo "✅ Failover test completed"

test-write:
	@echo "📝 Testing write operation (adding test user)..."
	@TIMESTAMP=$$(date +%s); \
	docker run --rm --network $(NETWORK_NAME) -e PGPASSWORD=$(PATRONI_SUPERUSER_PASSWORD) postgres:15 psql -h haproxy -p 5433 -U admin -d testdb -c "INSERT INTO users (username, email) VALUES ('test_user_$$TIMESTAMP', 'test_$$TIMESTAMP@example.com') ON CONFLICT (username) DO NOTHING RETURNING id, username, email;" && echo "✅ Write successful" || echo "❌ Write failed"

test-read:
	@echo "Testing haproxy SELECT operation"
	@docker run --rm --network $(NETWORK_NAME) -e PGPASSWORD=$(PATRONI_SUPERUSER_PASSWORD) postgres:15 psql -h haproxy -p 5434 -U admin -d testdb -c  "SELECT id, username, email, TO_CHAR(created_at, 'YYYY-MM-DD HH24:MI:SS') as created_at FROM users ORDER BY id;" 2>/dev/null || echo "❌ Table 'users' not found"
	@echo "📖 Testing read operation (counting users)..."
	@docker run --rm --network $(NETWORK_NAME) -e PGPASSWORD=$(PATRONI_SUPERUSER_PASSWORD) postgres:15 psql -h haproxy -p 5434 -U admin -d testdb -c "SELECT COUNT(*) as total_users FROM users;" && echo "✅ Read successful" || echo "❌ Read failed"

test-read-pgbouncer:
	@echo "Testing pgbouncer SELECT operation"
	@docker run --rm --network $(NETWORK_NAME) -e PGPASSWORD=$(PATRONI_SUPERUSER_PASSWORD) postgres:15 psql -h pgbouncer -p 6432 -U admin -d testdb_read -c "SELECT id, username, email, TO_CHAR(created_at, 'YYYY-MM-DD HH24:MI:SS') as created_at FROM users ORDER BY id;" 2>/dev/null || echo "❌ Table 'users' not found"
	@echo "📖 Testing read operation via PgBouncer (counting users)..."
	@docker run --rm --network $(NETWORK_NAME) -e PGPASSWORD=$(PATRONI_SUPERUSER_PASSWORD) postgres:15 psql -h pgbouncer -p 6432 -U admin -d testdb_read -c "SELECT COUNT(*) as total_users FROM users;" && echo "✅ Read via PgBouncer successful" || echo "❌ Read via PgBouncer failed"

test-write-pgbouncer:
	@echo "📝 Testing write operation via PgBouncer write pool (adds test_user_*)"
	@TIMESTAMP=$$(date +%s); \
	docker run --rm --network $(NETWORK_NAME) -e PGPASSWORD=$(PATRONI_SUPERUSER_PASSWORD) postgres:15 psql -h pgbouncer -p 6432 -U admin -d testdb_write -c "INSERT INTO users (username, email) VALUES ('test_user_pb_$$TIMESTAMP', 'test_pb_$$TIMESTAMP@example.com') ON CONFLICT (username) DO NOTHING RETURNING id, username, email;" && echo "✅ Write via PgBouncer successful" || echo "❌ Write via PgBouncer failed"

pgbouncer-stats:
	@echo "============================================================"
	@echo "PgBouncer Pool Statistics (SHOW POOLS)"
	@echo "============================================================"
	@docker exec -e PGPASSWORD=$(PATRONI_SUPERUSER_PASSWORD) pgbouncer psql -U admin -h 127.0.0.1 -p 6432 -d pgbouncer -c "SHOW POOLS;" 2>/dev/null || echo "Cannot connect to pgbouncer admin console"
	@echo ""
	@echo "Note: cl_active = active client connections, sv_active = active server connections"
	@echo "If sv_active < cl_active, pooling is working."

test-pgbouncer-pooling:
	@echo "============================================================"
	@echo "Demonstrating PgBouncer connection pooling"
	@echo "============================================================"
	@echo "Starting 10 concurrent clients (sleep 5 seconds)..."
	@for i in {1..10}; do \
		docker run --rm --network $(NETWORK_NAME) -e PGPASSWORD=$(PATRONI_SUPERUSER_PASSWORD) postgres:15 psql -h pgbouncer -p 6432 -U admin -d testdb_read -c "SELECT pg_sleep(5)" & \
	done
	@sleep 1
	@echo ""
	@echo "Pool statistics (while clients are active):"
	@docker exec -e PGPASSWORD=$(PATRONI_SUPERUSER_PASSWORD) pgbouncer psql -U admin -h 127.0.0.1 -p 6432 -d pgbouncer -c "SHOW POOLS;"
	@echo ""
	@sleep 6
	@echo "Pool statistics (after clients finished):"
	@docker exec -e PGPASSWORD=$(PATRONI_SUPERUSER_PASSWORD) pgbouncer psql -U admin -h 127.0.0.1 -p 6432 -d pgbouncer -c "SHOW POOLS;"
	@echo "============================================================"	
# ============================================
# Utilities
# ============================================

init:
	@echo "Creating .env file from template..."
	@if [ ! -f .env.example ]; then \
		echo "Creating .env.example..."; \
		echo '# PostgreSQL Superuser' > .env.example; \
		echo 'PATRONI_SUPERUSER_USERNAME=admin' >> .env.example; \
		echo 'PATRONI_SUPERUSER_PASSWORD=strongpassword' >> .env.example; \
		echo '' >> .env.example; \
		echo '# PostgreSQL Replication' >> .env.example; \
		echo 'PATRONI_REPLICATION_USERNAME=replicator' >> .env.example; \
		echo 'PATRONI_REPLICATION_PASSWORD=repsecret' >> .env.example; \
		echo '' >> .env.example; \
		echo '# HAProxy' >> .env.example; \
		echo 'HAPROXY_STATS_USER=admin' >> .env.example; \
		echo 'HAPROXY_STATS_PASSWORD=haproxy_stats_pass' >> .env.example; \
		echo '' >> .env.example; \
		echo '# PgBouncer' >> .env.example; \
		echo 'PGBOUNCER_ADMIN_USER=admin' >> .env.example; \
		echo 'PGBOUNCER_ADMIN_PASSWORD=strongpassword' >> .env.example; \
		echo '' >> .env.example; \
		echo '# Cluster Settings' >> .env.example; \
		echo 'SCOPE=postgres-cluster' >> .env.example; \
		echo 'NAMESPACE=/service/' >> .env.example; \
		echo 'NETWORK_NAME=pg_network' >> .env.example; \
		echo 'PATRONI_ETCD_HOSTS=etcd1:2379,etcd2:2379,etcd3:2379' >> .env.example; \
	fi
	@if [ ! -f .env ]; then \
		cp .env.example .env; \
		echo "✅ .env file created from .env.example"; \
	else \
		echo "⚠️ .env file already exists, skipping"; \
	fi
	@echo "⚠️  Please review and edit .env file if needed (especially passwords!)"

clean:
	@echo "⚠️  WARNING: This will remove all containers, networks, and volumes!"
	@read -p "Are you sure? (yes/no): " CONFIRM; \
	if [ "$$CONFIRM" = "yes" ]; then \
		docker compose down -v; \
		docker system prune -f; \
		echo "✅ Cleanup completed"; \
	else \
		echo "❌ Cleanup cancelled"; \
	fi
