# ShardSQL — Commands, Libraries & Tech Stack Reference

> Quick-reference doc for every command, dependency, and technology used in the project.

---

## Table of Contents

- [Prerequisites](#prerequisites)
- [Docker Commands](#docker-commands)
- [Local Development Commands](#local-development-commands)
- [Testing Commands](#testing-commands)
- [Benchmark Commands](#benchmark-commands)
- [API cURL Commands](#api-curl-commands)
- [Database Commands](#database-commands)
- [MinIO Commands](#minio-commands)
- [Tech Stack Overview](#tech-stack-overview)
- [Coordinator Dependencies](#coordinator-dependencies)
- [Worker Dependencies](#worker-dependencies)
- [Frontend Dependencies](#frontend-dependencies)
- [Benchmark Dependencies](#benchmark-dependencies)
- [Infrastructure Images](#infrastructure-images)
- [Node Scripts](#node-scripts)
- [Port Reference](#port-reference)
- [Environment Variables Cheatsheet](#environment-variables-cheatsheet)

---

## Prerequisites

| Tool | Minimum Version | Install |
|------|----------------|---------|
| Docker | 24.x | https://docs.docker.com/get-docker/ |
| Docker Compose | 2.x (bundled with Docker Desktop) | https://docs.docker.com/compose/install/ |
| Node.js *(local dev only)* | 20.x | https://nodejs.org/ |
| npm *(local dev only)* | 10.x | Bundled with Node.js |

Check versions:
```bash
docker --version
docker compose version
node --version
npm --version
```

---

## Docker Commands

### Start & Build

```bash
# Build all images and start all 9 services (first time or after code changes)
docker compose up --build

# Start in detached (background) mode
docker compose up --build -d

# Start without rebuilding images (faster if code hasn't changed)
docker compose up -d

# Build all images without starting
docker compose build

# Build a specific service only
docker compose build coordinator
docker compose build worker
docker compose build frontend
```

### Stop & Clean

```bash
# Stop all running services (keeps containers and volumes)
docker compose stop

# Stop and remove containers (keeps volumes/data)
docker compose down

# Stop, remove containers AND all data volumes (full reset)
docker compose down -v

# Remove all stopped containers, unused images, build cache
docker system prune -f

# Remove everything including volumes (nuclear option)
docker system prune --volumes -f
```

### Individual Service Control

```bash
# Start / stop / restart a single service
docker compose start coordinator
docker compose stop coordinator
docker compose restart coordinator

# Restart all workers
docker compose restart worker-1 worker-2 worker-3

# Simulate worker failure (fault recovery demo)
docker compose stop worker-2
docker compose start worker-2
```

### Scaling

```bash
# Scale workers to 4 (requires matching partition count at upload)
docker compose up --scale worker=4 -d
```

### Logs

```bash
# Follow logs for all services
docker compose logs -f

# Follow logs for a specific service
docker compose logs -f coordinator
docker compose logs -f worker-1
docker compose logs -f worker-2
docker compose logs -f worker-3
docker compose logs -f frontend
docker compose logs -f postgres
docker compose logs -f minio

# Last 100 lines without following
docker compose logs --tail=100 coordinator

# Logs from multiple services at once
docker compose logs -f coordinator worker-1 worker-2 worker-3
```

### Inspection

```bash
# List all running containers with status
docker compose ps

# Show resource usage (CPU, memory) per container
docker stats

# Inspect container details
docker inspect shardsql-coordinator-1

# Open a shell inside a running container
docker exec -it shardsql-coordinator-1 sh
docker exec -it shardsql-worker-1-1 sh
docker exec -it shardsql-postgres-1 sh

# View exposed ports
docker compose port coordinator 3000
```

---

## Local Development Commands

Run services locally (without Docker) for faster iteration.

### Coordinator

```bash
cd coordinator

# Install dependencies
npm install

# Start with OpenTelemetry tracing
node -r ./tracing.js src/index.js

# Start in dev mode (same as above via npm script)
npm run dev

# Start without tracing (simpler output)
node src/index.js
```

### Worker

```bash
cd worker

# Install dependencies
npm install

# Start a worker (set env vars first)
WORKER_ID=worker-1 WORKER_PORT=50051 COORDINATOR_ADDRESS=localhost:50050 \
  node -r ./tracing.js src/index.js

# Or via npm script
npm run dev
```

### Frontend

```bash
cd frontend

# Install dependencies
npm install

# Start Vite dev server (hot reload)
npm run dev

# Build for production
npm run build

# Preview production build
npm run preview
```

---

## Testing Commands

Tests use **Jest** and live in the `tests/` directory.

```bash
# Navigate to coordinator (tests run from here)
cd coordinator

# Install all dependencies (includes Jest)
npm install

# Run all tests
npx jest

# Run all tests with verbose output
npx jest --verbose

# Run a specific test file
npx jest ../tests/resultMerger.test.js
npx jest ../tests/predicateEvaluator.test.js
npx jest ../tests/partitioner.test.js

# Run tests matching a pattern
npx jest --testPathPattern=resultMerger

# Run with coverage report
npx jest --coverage

# Run tests in watch mode (re-runs on file change)
npx jest --watch

# Run tests once (no watch — good for CI)
npx jest --runInBand
```

### What each test file covers

| File | Module tested | What it verifies |
|------|--------------|-----------------|
| `resultMerger.test.js` | `resultMerger.js` | Correct AVG (sum/count not avg-of-avgs), MAX/MIN merging, ORDER BY ASC/DESC, LIMIT slicing |
| `predicateEvaluator.test.js` | `predicateEvaluator.js` | All 6 operators (`>`, `<`, `=`, `>=`, `<=`, `!=`) on numeric and string values |
| `partitioner.test.js` | `partitioner.js` | CSV parsing, equal row splitting, column type inference (number vs string) |

---

## Benchmark Commands

```bash
cd benchmarks

# Install benchmark dependencies
npm install

# Run full benchmark (generates 2M rows, uploads, queries distributed + single-machine)
node run_benchmark.js

# Via npm script
npm run bench
```

Expected output:
```
Generating 2,000,000 rows...
Uploading dataset...
Running distributed query (3 workers)...
Running single-machine query...

Dataset size:             2,000,000 rows
Distributed (3 workers):  3,512 ms
Single-machine:           5,958 ms
Speedup:                  1.70×
Throughput:               ~570,000 rows/sec
```

---

## API cURL Commands

Replace `<DATASET_ID>` and `<JOB_ID>` with actual UUIDs from previous responses.

### Upload a CSV dataset

```bash
curl -X POST http://localhost:3000/api/datasets/upload \
  -F "file=@/path/to/your/data.csv"
```

Response:
```json
{
  "datasetId": "550e8400-e29b-41d4-a716-446655440000",
  "rowCount": 2000000,
  "schema": { "columns": [{ "name": "name", "type": "string" }, { "name": "salary", "type": "number" }] },
  "partitionCount": 3
}
```

### List all datasets

```bash
curl http://localhost:3000/api/datasets
```

### Get dataset details + partitions

```bash
curl http://localhost:3000/api/datasets/<DATASET_ID>
```

### Submit a SQL query

```bash
curl -X POST http://localhost:3000/api/query \
  -H "Content-Type: application/json" \
  -d '{
    "sql": "SELECT department, COUNT(*) as total, AVG(salary) as avg_sal FROM employees WHERE age > 25 GROUP BY department ORDER BY total DESC",
    "datasetId": "<DATASET_ID>"
  }'
```

Response (HTTP 202):
```json
{ "jobId": "7c9e6679-7425-40de-944b-e07fc1f90ae7" }
```

### Check job status

```bash
curl http://localhost:3000/api/query/jobs/<JOB_ID>
```

### Get EXPLAIN plan (no query executed)

```bash
curl -X POST http://localhost:3000/api/explain \
  -H "Content-Type: application/json" \
  -d '{
    "sql": "SELECT department, COUNT(*), AVG(salary) FROM employees WHERE age > 25 GROUP BY department",
    "datasetId": "<DATASET_ID>"
  }'
```

### List all workers

```bash
curl http://localhost:3000/api/workers
```

### Discover active workers only

```bash
curl http://localhost:3000/api/workers/discover
```

### Health check

```bash
curl http://localhost:3000/api/health
```

### WebSocket — subscribe to job results (wscat)

```bash
# Install wscat globally
npm install -g wscat

# Connect and subscribe
wscat -c ws://localhost:3000/ws
# Then type:
{"type":"subscribe","jobId":"<JOB_ID>"}
```

---

## Database Commands

```bash
# Open a PostgreSQL shell inside the running container
docker exec -it shardsql-postgres-1 psql -U postgres -d dataforge

# Or connect from host (requires psql installed locally)
psql postgresql://postgres:password@localhost:5432/dataforge
```

### Useful SQL queries

```sql
-- List all datasets
SELECT id, name, row_count, partition_count, created_at FROM datasets ORDER BY created_at DESC;

-- List all partitions for a dataset
SELECT * FROM partitions WHERE dataset_id = '<DATASET_ID>' ORDER BY partition_index;

-- List all jobs with status
SELECT id, status, result_row_count, execution_time_ms, created_at FROM jobs ORDER BY created_at DESC;

-- List tasks for a job
SELECT id, worker_id, status, rows_processed, started_at, completed_at FROM tasks WHERE job_id = '<JOB_ID>';

-- View registered workers
SELECT id, address, port, status, last_heartbeat FROM workers;

-- Jobs completed in last hour
SELECT id, sql_query, status, execution_time_ms FROM jobs
WHERE created_at > NOW() - INTERVAL '1 hour'
ORDER BY created_at DESC;

-- Average query execution time
SELECT AVG(execution_time_ms) as avg_ms, MAX(execution_time_ms) as max_ms
FROM jobs WHERE status = 'completed';

-- Task failure rate
SELECT status, COUNT(*) FROM tasks GROUP BY status;

-- Reset all data (dangerous — use in dev only)
TRUNCATE tasks, jobs, partitions, datasets, workers CASCADE;
```

---

## MinIO Commands

### Access MinIO Console
Open http://localhost:9001 in your browser.  
Login: `minioadmin` / `minioadmin`

### Using MinIO Client (mc)

```bash
# Install mc (MinIO CLI)
# macOS
brew install minio/stable/mc

# Linux
curl https://dl.min.io/client/mc/release/linux-amd64/mc -o /usr/local/bin/mc
chmod +x /usr/local/bin/mc

# Configure alias
mc alias set local http://localhost:9000 minioadmin minioadmin

# List buckets
mc ls local

# List datasets bucket
mc ls local/datasets

# List partitions bucket
mc ls local/partitions

# View a specific partition file
mc cat local/partitions/<DATASET_ID>/partition-0.csv | head -20

# Get file info
mc stat local/partitions/<DATASET_ID>/partition-0.csv

# Remove a dataset manually (removes from MinIO only — DB still has metadata)
mc rm -r --force local/datasets/<DATASET_ID>
mc rm -r --force local/partitions/<DATASET_ID>
```

---

## Tech Stack Overview

```
┌─────────────────────────────────────────────────────────┐
│  Layer              │  Technology                        │
├─────────────────────┼────────────────────────────────────┤
│  Frontend           │  React 18, Vite 5, Tailwind CSS 3  │
│  HTTP API           │  Express 4, CORS, Multer           │
│  Real-time          │  WebSocket (ws 8)                  │
│  Inter-service      │  gRPC (@grpc/grpc-js 1.14)         │
│  Schema             │  Protocol Buffers 3                │
│  SQL Parsing        │  node-sql-parser 4                 │
│  Object Storage     │  MinIO 8 (S3-compatible)           │
│  Metadata DB        │  PostgreSQL 15 (pg 8)              │
│  Observability      │  OpenTelemetry, Prometheus, Grafana│
│  Runtime            │  Node.js 20 (Alpine Docker)        │
│  Containerisation   │  Docker Compose v2                 │
│  Testing            │  Jest                              │
│  CI                 │  GitHub Actions                    │
└─────────────────────┴────────────────────────────────────┘
```

---

## Coordinator Dependencies

**Package:** `dataforge-coordinator` | **Runtime:** Node.js 20

### Production dependencies

| Package | Version | Purpose |
|---------|---------|---------|
| `@grpc/grpc-js` | `^1.14.4` | gRPC client + server — dispatches tasks to workers, exposes CoordinatorService |
| `@grpc/proto-loader` | `^0.7.15` | Loads `dataforge.proto` at runtime (no codegen needed) |
| `@opentelemetry/api` | `^1.9.0` | OTel API — tracer + meter interfaces |
| `@opentelemetry/auto-instrumentations-node` | `^0.57.0` | Auto-instruments Express, pg, HTTP without manual spans |
| `@opentelemetry/exporter-prometheus` | `^0.219.0` | Exposes metrics on `:9464/metrics` for Prometheus scraping |
| `@opentelemetry/sdk-metrics` | `^2.0.0` | Histograms, counters, observable gauges |
| `@opentelemetry/sdk-node` | `^0.219.0` | SDK bootstrap — wires exporters + resource detection |
| `cors` | `^2.8.5` | CORS middleware for Express — allows frontend on :5173 to call API on :3000 |
| `csv-parse` | `^5.5.0` | Streaming CSV parser — reads uploaded files row-by-row |
| `csv-stringify` | `^6.4.0` | Serialises row objects back to CSV strings for partition files |
| `dotenv` | `^16.0.0` | Loads `.env` file into `process.env` |
| `express` | `^4.18.0` | HTTP REST API framework |
| `minio` | `^8.0.7` | MinIO/S3 SDK — uploads raw CSV and partition files, creates buckets |
| `multer` | `^2.0.0` | Multipart file upload middleware — handles CSV file uploads into memory buffer |
| `node-sql-parser` | `^4.18.0` | Parses SQL to AST (PostgreSQL dialect) — extracts predicates, GROUP BY, aggregations |
| `pg` | `^8.11.0` | PostgreSQL client (node-postgres) — connection pool for metadata queries |
| `uuid` | `^9.0.0` | Generates RFC 4122 v4 UUIDs for job/task/dataset/partition IDs |
| `ws` | `^8.14.0` | WebSocket server — streams result rows + progress events to the frontend |

### Start script

```bash
# Tracing module loaded before app via Node.js -r (require) flag
node -r ./tracing.js src/index.js
```

---

## Worker Dependencies

**Package:** `dataforge-worker` | **Runtime:** Node.js 20

### Production dependencies

| Package | Version | Purpose |
|---------|---------|---------|
| `@grpc/grpc-js` | `^1.14.4` | gRPC server (WorkerService) + client (CoordinatorService for registration/heartbeat) |
| `@grpc/proto-loader` | `^0.7.15` | Loads shared `dataforge.proto` at runtime |
| `@opentelemetry/api` | `^1.9.0` | OTel API for custom spans on task execution |
| `@opentelemetry/auto-instrumentations-node` | `^0.57.0` | Auto-instruments gRPC, HTTP |
| `@opentelemetry/exporter-prometheus` | `^0.219.0` | Worker metrics on `:9464/metrics` |
| `@opentelemetry/sdk-metrics` | `^2.0.0` | rows_scanned / rows_passed counters |
| `@opentelemetry/sdk-node` | `^0.219.0` | SDK bootstrap |
| `csv-parse` | `^5.5.0` | Streams partition CSV row-by-row, enabling predicate pushdown during parsing |
| `dotenv` | `^16.0.0` | Loads `WORKER_ID`, `COORDINATOR_ADDRESS`, MinIO credentials from env |
| `minio` | `^8.0.7` | Downloads partition files from MinIO by object key |
| `uuid` | `^9.0.0` | Generates temp file names for downloaded partition files |

### Start script

```bash
node -r ./tracing.js src/index.js
```

---

## Frontend Dependencies

**Package:** `dataforge-frontend` | **Runtime:** Node.js 20 (build), Browser (runtime)

### Production dependencies

| Package | Version | Purpose |
|---------|---------|---------|
| `react` | `^18.0.0` | UI library — component model, hooks, concurrent rendering |
| `react-dom` | `^18.0.0` | React DOM renderer |
| `axios` | `^1.6.0` | HTTP client — REST calls to coordinator API (datasets, query, explain, workers) |

### Dev dependencies

| Package | Version | Purpose |
|---------|---------|---------|
| `vite` | `^5.0.0` | Build tool + dev server with hot module replacement |
| `@vitejs/plugin-react` | `^4.0.0` | Vite plugin for React JSX transform + Fast Refresh |
| `tailwindcss` | `^3.4.0` | Utility-first CSS framework |
| `postcss` | `^8.4.0` | CSS transformation pipeline (required by Tailwind) |
| `autoprefixer` | `^10.4.0` | PostCSS plugin — adds vendor prefixes automatically |
| `@types/react` | `^18.0.0` | TypeScript types for React |
| `@types/react-dom` | `^18.0.0` | TypeScript types for React DOM |

### Scripts

```bash
npm run dev      # Start Vite dev server on :5173 with hot reload
npm run build    # Production build → dist/
npm run preview  # Serve production build locally
```

---

## Benchmark Dependencies

**Package:** `dataforge-benchmarks`

| Package | Version | Purpose |
|---------|---------|---------|
| `csv-parse` | `^5.5.0` | Parse generated CSV to verify row counts |
| `csv-stringify` | `^6.4.0` | Generate 2M-row CSV dataset |
| `form-data` | `^4.0.0` | Multipart form construction for file upload to coordinator |
| `ws` | `^8.14.0` | WebSocket client — receives streaming results for timing |

### Script

```bash
npm run bench    # Runs run_benchmark.js
```

---

## Infrastructure Images

| Service | Docker Image | Version | Purpose |
|---------|-------------|---------|---------|
| `postgres` | `postgres` | `15` | Relational metadata store — datasets, partitions, jobs, tasks, workers |
| `minio` | `minio/minio` | `latest` | S3-compatible object storage — raw CSV files + partition files |
| `prometheus` | `prom/prometheus` | `latest` | Metrics scraper — collects from coordinator + all workers on `:9464` |
| `grafana` | `grafana/grafana` | `latest` | Metrics dashboard — auto-provisioned with ShardSQL dashboard |
| `coordinator` | custom (`node:20-alpine`) | — | Built from `coordinator/Dockerfile` |
| `worker-1/2/3` | custom (`node:20-alpine`) | — | Built from `worker/Dockerfile` (same image, different `WORKER_ID`) |
| `frontend` | custom (`node:20-alpine`) | — | Built from `frontend/Dockerfile` |

---

## Node Scripts

### Coordinator (`coordinator/package.json`)

```bash
npm start    # node -r ./tracing.js src/index.js
npm run dev  # node -r ./tracing.js src/index.js  (same as start)
```

### Worker (`worker/package.json`)

```bash
npm start    # node -r ./tracing.js src/index.js
npm run dev  # node -r ./tracing.js src/index.js
```

### Frontend (`frontend/package.json`)

```bash
npm run dev      # vite --host 0.0.0.0  (dev server, hot reload)
npm run build    # vite build  (production bundle → dist/)
npm run preview  # vite preview  (serve dist/ locally)
```

### Benchmarks (`benchmarks/package.json`)

```bash
npm run bench  # node run_benchmark.js
```

---

## Port Reference

| Port | Service | Protocol | Description |
|------|---------|----------|-------------|
| `3000` | coordinator | HTTP / WebSocket | REST API + WebSocket (`/ws`) |
| `50050` | coordinator | gRPC | CoordinatorService — workers register + heartbeat here |
| `50051` | worker-1/2/3 | gRPC | WorkerService — coordinator dispatches tasks here |
| `5173` | frontend | HTTP | Vite dev server |
| `5432` | postgres | TCP | PostgreSQL (internal only — not exposed to host by default) |
| `9000` | minio | HTTP | MinIO S3 API |
| `9001` | minio | HTTP | MinIO Web Console |
| `9090` | prometheus | HTTP | Prometheus UI + API |
| `3001` | grafana | HTTP | Grafana dashboards |
| `9464` | coordinator/workers | HTTP | OpenTelemetry Prometheus metrics endpoint |

---

## Environment Variables Cheatsheet

```bash
# ── Coordinator ────────────────────────────────────────────────────────────────
PORT=3000
DATABASE_URL=postgresql://postgres:password@postgres:5432/dataforge
MINIO_ENDPOINT=minio
MINIO_PORT=9000
MINIO_ACCESS_KEY=minioadmin
MINIO_SECRET_KEY=minioadmin
WORKER_ADDRESSES=worker-1:50051,worker-2:50051,worker-3:50051
OTEL_SERVICE_NAME=coordinator
PROTO_PATH=/proto/dataforge.proto

# ── Worker ─────────────────────────────────────────────────────────────────────
WORKER_ID=worker-1
WORKER_PORT=50051
COORDINATOR_ADDRESS=coordinator:50050
MINIO_ENDPOINT=minio
MINIO_PORT=9000
MINIO_ACCESS_KEY=minioadmin
MINIO_SECRET_KEY=minioadmin
OTEL_SERVICE_NAME=worker-1

# ── Frontend ───────────────────────────────────────────────────────────────────
VITE_COORDINATOR_URL=http://localhost:3000
VITE_WS_URL=ws://localhost:3000

# ── PostgreSQL (Docker image) ──────────────────────────────────────────────────
POSTGRES_DB=dataforge
POSTGRES_USER=postgres
POSTGRES_PASSWORD=password

# ── MinIO (Docker image) ───────────────────────────────────────────────────────
MINIO_ROOT_USER=minioadmin
MINIO_ROOT_PASSWORD=minioadmin

# ── Grafana (Docker image) ─────────────────────────────────────────────────────
GF_SECURITY_ADMIN_PASSWORD=admin
GF_PATHS_PROVISIONING=/etc/grafana/provisioning
```

---

## Quick Reference Card

```bash
# ── Start / Stop ───────────────────────────────────────
docker compose up --build        # build + start everything
docker compose up --build -d     # same, detached
docker compose down              # stop + remove containers
docker compose down -v           # + remove all volumes

# ── Logs ───────────────────────────────────────────────
docker compose logs -f                        # all services
docker compose logs -f coordinator worker-1   # specific

# ── Rebuild one service ────────────────────────────────
docker compose up --build coordinator

# ── Fault recovery demo ────────────────────────────────
docker compose stop worker-2
docker compose start worker-2

# ── Tests ──────────────────────────────────────────────
cd coordinator && npm install && npx jest --verbose

# ── Benchmark ──────────────────────────────────────────
cd benchmarks && npm install && node run_benchmark.js

# ── DB shell ───────────────────────────────────────────
docker exec -it shardsql-postgres-1 psql -U postgres -d dataforge

# ── API smoke test ─────────────────────────────────────
curl http://localhost:3000/api/health
curl http://localhost:3000/api/workers
```
