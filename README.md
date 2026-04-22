# ShardSQL — Distributed SQL Query Engine

> A production-grade distributed SQL engine that processes million-row CSV datasets across parallel worker nodes.  
> Upload a dataset, write SQL, and ShardSQL shards execution across 3 workers — returning results faster than any single-machine setup.
>
> **Architected after AWS Athena · Google BigQuery · Apache Drill**

---

## Benchmark Results

| Metric | Value |
|--------|-------|
| Dataset size | 2,000,000 rows |
| Single-machine time | 5,958 ms |
| Distributed (3 workers) | 3,512 ms |
| **Speedup** | **1.70× faster** |
| Throughput | ~570,000 rows/sec |
| Max tested | 5,000,000 rows ✓ |

Query used:
```sql
SELECT department, COUNT(*), AVG(salary), MAX(salary), MIN(salary), SUM(salary)
FROM employees
WHERE age > 20
GROUP BY department
ORDER BY total DESC
```

---

## Table of Contents

- [Architecture](#architecture)
- [Key Features](#key-features)
- [Tech Stack](#tech-stack)
- [Project Structure](#project-structure)
- [Quick Start](#quick-start)
- [Environment Variables](#environment-variables)
- [SQL Support](#sql-support)
- [API Reference](#api-reference)
- [WebSocket Protocol](#websocket-protocol)
- [Query Execution Flow](#query-execution-flow)
- [Fault Recovery](#fault-recovery)
- [Observability](#observability)
- [Running the Benchmark](#running-the-benchmark)
- [Running Tests](#running-tests)
- [Architecture Decisions](#architecture-decisions)

---

## Architecture

```
┌──────────────────────────────────────────────────────────────────────┐
│                     Frontend  (React + Vite)                          │
│         Upload · SQL Editor · ⚡ Explain · Live Worker Dashboard       │
└──────────────────────────┬───────────────────────────────────────────┘
                           │  REST + WebSocket
┌──────────────────────────▼───────────────────────────────────────────┐
│                    Coordinator  (Node.js)                              │
│                                                                        │
│  SQL Parser → Execution Plan → Job Manager → Result Merger            │
│  EXPLAIN endpoint · Fault Monitor · WebSocket broadcaster             │
│  CoordinatorService gRPC server  (workers register + heartbeat here)  │
└───────────┬──────────────────┬───────────────────┬────────────────────┘
            │ gRPC             │ gRPC              │ gRPC
     ┌──────▼──────┐   ┌───────▼──────┐   ┌───────▼──────┐
     │  Worker 1   │   │   Worker 2   │   │   Worker 3   │
     │             │   │              │   │              │
     │ ① Download  │   │ ① Download   │   │ ① Download   │
     │   partition │   │   partition  │   │   partition  │
     │ ② Filter    │   │ ② Filter     │   │ ② Filter     │
     │   (WHERE)   │   │   (WHERE)    │   │   (WHERE)    │
     │ ③ Local     │   │ ③ Local      │   │ ③ Local      │
     │   GROUP BY  │   │   GROUP BY   │   │   GROUP BY   │
     │ ④ Stream    │   │ ④ Stream     │   │ ④ Stream     │
     │   results   │   │   results    │   │   results    │
     └──────┬──────┘   └───────┬──────┘   └───────┬──────┘
            └──────────────────┼───────────────────┘
                               │ All read from
                    ┌──────────▼──────────┐
                    │    MinIO  (S3)       │
                    │  datasets/          │
                    │  partitions/        │
                    └─────────────────────┘
           PostgreSQL ── metadata, jobs, tasks, workers
           Prometheus + Grafana ── metrics, dashboards
```

**9 Docker services, zero manual setup:**
`coordinator` · `worker-1` · `worker-2` · `worker-3` · `postgres` · `minio` · `frontend` · `prometheus` · `grafana`

---

## Key Features

### ① Predicate Pushdown
WHERE filters are applied **row-by-row during CSV streaming** on the worker, before any rows enter memory. Non-matching rows are discarded immediately and never sent to the coordinator.

```
Worker reads CSV:
  row 1: age=22 → WHERE age > 25 → ✗ discarded  (never in memory)
  row 2: age=31 → WHERE age > 25 → ✓ kept
  row 3: age=19 → WHERE age > 25 → ✗ discarded
```

### ② Partial Aggregation (MapReduce-style)
For GROUP BY queries, each worker builds a **local hash map** on its partition. The coordinator receives 3 compact maps and merges them — not millions of raw rows.

```
Worker 1 sends:  { Engineering: { count: 180000, sum: 14B } }   ← 8 objects
Worker 2 sends:  { Engineering: { count: 181000, sum: 14.1B } } ← 8 objects
Worker 3 sends:  { Engineering: { count: 180667, sum: 14B } }   ← 8 objects

Coordinator merges → final AVG = total_sum / total_count
                    (NOT average of averages — mathematically correct)
```

### ③ Automatic Fault Recovery
Workers send heartbeats every 5 seconds. If a worker misses 3 heartbeats (15 s), the coordinator marks it dead and reassigns its partition to a healthy worker. Maximum 3 reassignment attempts per partition.

### ④ EXPLAIN Endpoint
`POST /api/explain` returns the full execution plan before running — shows which predicates are pushed down, partition-to-worker assignment, and the aggregation strategy for each function. Works like PostgreSQL's `EXPLAIN`.

### ⑤ Real-time Streaming Results
Results stream to the frontend over WebSocket as workers complete — no waiting for all workers to finish before seeing any rows.

### ⑥ OpenTelemetry Observability
Every coordinator and worker exposes metrics on `:9464/metrics`. Custom spans on `query.plan`, `job.execute`, `task.execute` with `rows.scanned` vs `rows.passed_filter` attributes. Pre-built Grafana dashboard included.

---

## Tech Stack

| Layer | Technology |
|-------|-----------|
| **Coordinator** | Node.js 20, Express 4, `@grpc/grpc-js`, `ws` (WebSocket) |
| **Workers** | Node.js 20, gRPC server-side streaming |
| **SQL Parsing** | `node-sql-parser` (PostgreSQL dialect) |
| **Inter-service comms** | gRPC + Protocol Buffers (`dataforge.proto`) |
| **Object Storage** | MinIO (S3-compatible) |
| **Metadata Store** | PostgreSQL 15 |
| **Observability** | OpenTelemetry SDK, Prometheus, Grafana |
| **Containerisation** | Docker Compose (9 services) |
| **Frontend** | React 18, Vite 5, Tailwind CSS 3 |
| **Testing** | Jest |
| **CI** | GitHub Actions |

---

## Project Structure

```
ShardSQL/
├── coordinator/                  # Coordinator node
│   ├── src/
│   │   ├── index.js              # Entry point — Express + gRPC + WebSocket + fault monitor
│   │   ├── db/
│   │   │   └── index.js          # PostgreSQL connection pool (pg)
│   │   ├── grpc/
│   │   │   ├── coordinatorServer.js  # CoordinatorService: Register + Heartbeat RPCs
│   │   │   └── workerClient.js       # WorkerService client: ExecuteTask + Ping
│   │   ├── routes/
│   │   │   ├── datasets.js       # POST /upload, GET /, GET /:id
│   │   │   ├── query.js          # POST /api/query, GET /api/query/jobs/:id
│   │   │   ├── workers.js        # GET /api/workers, /discover, POST /register
│   │   │   └── explain.js        # POST /api/explain
│   │   ├── services/
│   │   │   ├── queryPlanner.js   # SQL → AST → execution plan (predicates, aggs, ORDER BY)
│   │   │   ├── partitioner.js    # CSV upload → split → MinIO → PostgreSQL metadata
│   │   │   ├── jobManager.js     # Job/Task lifecycle, parallel gRPC dispatch, OTel metrics
│   │   │   ├── resultMerger.js   # Merge partial results: correct AVG, MAX, MIN, ORDER BY, LIMIT
│   │   │   └── faultMonitor.js   # Background task timeout checker + partition reassignment
│   │   └── websocket/
│   │       └── wsServer.js       # WebSocket server: job subscriptions, ping/pong keepalive
│   ├── schema.sql                # PostgreSQL DDL (datasets, partitions, workers, jobs, tasks)
│   ├── tracing.js                # OpenTelemetry SDK bootstrap (loaded via -r flag)
│   ├── package.json
│   └── Dockerfile
│
├── worker/                       # Worker node (identical image, different WORKER_ID env)
│   ├── src/
│   │   ├── index.js              # Startup: gRPC server → register → heartbeat
│   │   ├── heartbeat.js          # Sends HeartbeatRequest to coordinator every 5 s
│   │   ├── grpc/
│   │   │   ├── workerServer.js       # WorkerService: ExecuteTask + Ping RPCs
│   │   │   └── coordinatorClient.js  # CoordinatorService client: Register + Heartbeat
│   │   └── services/
│   │       ├── taskExecutor.js       # Download partition → stream CSV → filter → aggregate → stream back
│   │       ├── predicateEvaluator.js # Evaluates >, <, =, >=, <=, != on number/string columns
│   │       ├── aggregator.js         # Builds partial aggregation hash map (__max__, __min__ keys)
│   │       └── minioClient.js        # MinIO object download client
│   ├── tracing.js
│   ├── package.json
│   └── Dockerfile
│
├── frontend/                     # React + Tailwind UI
│   ├── src/
│   │   ├── App.jsx               # Root component — layout and state orchestration
│   │   ├── components/
│   │   │   ├── SQLEditor.jsx         # SQL input with submit + explain buttons
│   │   │   ├── DatasetUploader.jsx   # Drag-and-drop CSV uploader
│   │   │   ├── ResultsTable.jsx      # Streaming results renderer
│   │   │   ├── ExplainPanel.jsx      # Execution plan visualiser
│   │   │   └── WorkerDashboard.jsx   # Live worker status + heartbeat display
│   │   └── hooks/
│   │       ├── useWebSocket.js   # WS connection + job subscription + row streaming
│   │       └── useQuery.js       # REST query submission hook
│   ├── vite.config.js
│   ├── tailwind.config.js
│   ├── package.json
│   └── Dockerfile
│
├── proto/
│   └── dataforge.proto           # gRPC service definitions (WorkerService + CoordinatorService)
│
├── monitoring/
│   ├── prometheus.yml            # Scrape config for coordinator + all workers
│   ├── provisioning/
│   │   ├── datasources/          # Grafana auto-provisioned Prometheus datasource
│   │   └── dashboards/           # Grafana dashboard provisioning config
│   └── dashboards/
│       └── dataforge.json        # Pre-built Grafana dashboard
│
├── tests/
│   ├── partitioner.test.js       # Unit tests for CSV partitioning logic
│   ├── predicateEvaluator.test.js # Unit tests for WHERE predicate evaluation
│   └── resultMerger.test.js      # Unit tests for partial result merging
│
├── benchmarks/
│   └── run_benchmark.js          # Generates 2M rows, runs distributed vs single-machine comparison
│
├── docker-compose.yml            # 9-service composition
├── .env.example                  # Environment variable template
└── .github/
    └── workflows/
        └── ci.yml                # GitHub Actions CI pipeline
```

---

## Quick Start

### Prerequisites
- [Docker](https://docs.docker.com/get-docker/) and [Docker Compose](https://docs.docker.com/compose/install/) installed
- Ports `3000`, `5173`, `9000`, `9001`, `9090`, `3001` free on your machine

### Start everything

```bash
git clone https://github.com/Jigyashu-Tejaswy/ShardSQL
cd ShardSQL
docker compose up --build
```

All 9 services start automatically. On first run, Docker builds the images and PostgreSQL initialises the schema — takes ~2 minutes.

### Service URLs

| Service | URL | Credentials |
|---------|-----|-------------|
| **Frontend** | http://localhost:5173 | — |
| **Coordinator API** | http://localhost:3000 | — |
| **MinIO Console** | http://localhost:9001 | `minioadmin` / `minioadmin` |
| **Prometheus** | http://localhost:9090/targets | — |
| **Grafana** | http://localhost:3001 | `admin` / `admin` |

### Stop everything

```bash
docker compose down
```

### Stop and remove all data volumes

```bash
docker compose down -v
```

### Rebuild a single service after code changes

```bash
docker compose up --build coordinator
docker compose up --build worker-1 worker-2 worker-3
docker compose up --build frontend
```

### View logs

```bash
# All services
docker compose logs -f

# Single service
docker compose logs -f coordinator
docker compose logs -f worker-1
```

### Scale workers (add a 4th worker)

```bash
docker compose up --scale worker=4
```

---

## Environment Variables

Copy `.env.example` to `.env` to override defaults for local development.

### Coordinator

| Variable | Default | Description |
|----------|---------|-------------|
| `PORT` | `3000` | HTTP + WebSocket listen port |
| `DATABASE_URL` | `postgresql://postgres:password@postgres:5432/dataforge` | PostgreSQL connection string |
| `MINIO_ENDPOINT` | `minio` | MinIO hostname |
| `MINIO_PORT` | `9000` | MinIO port |
| `MINIO_ACCESS_KEY` | `minioadmin` | MinIO access key |
| `MINIO_SECRET_KEY` | `minioadmin` | MinIO secret key |
| `WORKER_ADDRESSES` | `worker-1:50051,worker-2:50051,worker-3:50051` | Comma-separated worker gRPC addresses |
| `OTEL_SERVICE_NAME` | `coordinator` | OpenTelemetry service name |
| `PROTO_PATH` | auto-detected | Path to `dataforge.proto` |

### Worker

| Variable | Default | Description |
|----------|---------|-------------|
| `WORKER_ID` | `worker-unknown` | Unique worker identifier (e.g. `worker-1`) |
| `WORKER_PORT` | `50051` | gRPC listen port |
| `COORDINATOR_ADDRESS` | — | Coordinator gRPC address (e.g. `coordinator:50050`) |
| `MINIO_ENDPOINT` | `minio` | MinIO hostname |
| `MINIO_PORT` | `9000` | MinIO port |
| `MINIO_ACCESS_KEY` | `minioadmin` | MinIO access key |
| `MINIO_SECRET_KEY` | `minioadmin` | MinIO secret key |
| `OTEL_SERVICE_NAME` | `worker-1` | OpenTelemetry service name |

### Frontend

| Variable | Default | Description |
|----------|---------|-------------|
| `VITE_COORDINATOR_URL` | `http://localhost:3000` | Coordinator REST base URL |
| `VITE_WS_URL` | `ws://localhost:3000` | Coordinator WebSocket URL |

---

## SQL Support

```sql
-- Filtered scan with predicate pushdown
SELECT name, salary FROM employees WHERE salary > 60000

-- GROUP BY with multiple aggregations
SELECT department,
       COUNT(*) AS total,
       AVG(salary) AS avg_sal,
       MAX(salary) AS max_sal,
       MIN(salary) AS min_sal,
       SUM(salary) AS total_sal
FROM employees
WHERE age > 25
GROUP BY department
ORDER BY total DESC

-- COUNT with string filter
SELECT COUNT(*) AS total FROM employees WHERE city = 'Mumbai'

-- ORDER BY + LIMIT
SELECT name, salary FROM employees ORDER BY salary DESC LIMIT 10

-- SELECT *
SELECT * FROM employees WHERE department = 'Engineering'
```

**Supported aggregations:** `COUNT`, `SUM`, `AVG`, `MAX`, `MIN`  
**Supported operators:** `>`, `<`, `=`, `>=`, `<=`, `!=`  
**Supported clauses:** `WHERE` (AND-joined predicates), `GROUP BY`, `ORDER BY`, `LIMIT`  
**Statement type:** `SELECT` only — `INSERT`, `UPDATE`, `DELETE`, `DROP` are rejected

---

## API Reference

### Datasets

| Method | Endpoint | Body | Description |
|--------|----------|------|-------------|
| `POST` | `/api/datasets/upload` | `multipart/form-data` field `file` (CSV) | Upload CSV → partition → store. Returns `{ datasetId, rowCount, schema, partitionCount }` |
| `GET` | `/api/datasets` | — | List all datasets ordered by upload time |
| `GET` | `/api/datasets/:id` | — | Dataset metadata + partition details |

### Query

| Method | Endpoint | Body | Description |
|--------|----------|------|-------------|
| `POST` | `/api/query` | `{ sql, datasetId }` | Submit SQL query. Returns `{ jobId }` immediately (HTTP 202). Results stream via WebSocket. |
| `GET` | `/api/query/jobs/:id` | — | Job status + per-task metrics |

### Explain

| Method | Endpoint | Body | Description |
|--------|----------|------|-------------|
| `POST` | `/api/explain` | `{ sql, datasetId }` | Returns full execution plan JSON — no query executed |

### Workers

| Method | Endpoint | Body | Description |
|--------|----------|------|-------------|
| `GET` | `/api/workers` | — | All registered workers with live heartbeat status |
| `GET` | `/api/workers/discover` | — | Active workers only (used for service discovery) |
| `POST` | `/api/workers/register` | `{ worker_id, address, port }` | REST-based worker registration (alternative to gRPC) |

### Health

| Method | Endpoint | Description |
|--------|----------|-------------|
| `GET` | `/api/health` | Coordinator health check — returns `{ status, ts }` |

---

## WebSocket Protocol

Connect to `ws://localhost:3000/ws`

### 1. Subscribe to a job
Send this immediately after receiving a `jobId` from `POST /api/query`:

```json
{ "type": "subscribe", "jobId": "550e8400-e29b-41d4-a716-446655440000" }
```

### 2. Receive events

```json
// Subscription confirmed
{ "type": "subscribed", "jobId": "..." }

// A single result row (sent once per row)
{ "type": "row", "data": { "department": "Engineering", "total": 541667, "avg_sal": 77312.4 } }

// Worker progress update
{ "type": "progress", "completedTasks": 2, "totalTasks": 3 }

// Query complete
{ "type": "complete", "totalRows": 8, "executionTimeMs": 3512, "workerMetrics": [...] }

// Worker reassignment (fault recovery in progress)
{ "type": "reassignment", "oldTaskId": "...", "newTaskId": "...", "newWorkerId": "worker-3" }

// Error
{ "type": "error", "message": "No active workers available" }
```

The WebSocket uses ping/pong keepalive — stale connections are terminated after 30 seconds of inactivity.

---

## Query Execution Flow

```
1.  POST /api/query  { sql, datasetId }
2.  Validate dataset exists in PostgreSQL
3.  Pre-generate jobId → return HTTP 202 { jobId } immediately
4.  node-sql-parser → AST (PostgreSQL dialect)
5.  Extract: predicates, GROUP BY, aggregations, ORDER BY, LIMIT → execution plan
6.  Look up dataset + 3 partitions in PostgreSQL
7.  Create Job record (status: 'running') + 3 Task records in PostgreSQL
8.  Dispatch 3 gRPC ExecuteTask calls in parallel (Promise.all) with 30 s deadline
9.  Each worker: getObject(MinIO) → write to /tmp/{taskId}.csv
10. Each worker: stream CSV row-by-row → apply WHERE predicates (predicate pushdown)
11. Each worker: build local GROUP BY hash map (partial aggregation)
12. Each worker: stream AggregationGroup messages back to coordinator
13. Coordinator: collect all PartialResult messages from all workers
14. Coordinator: merge hash maps (SUM totals, MAX of MAXes, MIN of MINs, COUNT sums)
15. Coordinator: compute final AVG = total_sum / total_count (mathematically correct)
16. Coordinator: apply ORDER BY on merged result set
17. Coordinator: apply LIMIT
18. Coordinator: push each row via WebSocket → frontend renders rows as they arrive
19. Coordinator: UPDATE jobs SET status='completed', execution_time_ms=...
20. WebSocket: { type: 'complete', totalRows, executionTimeMs }
21. OTel spans closed with rows.scanned / rows.passed_filter attributes
22. Prometheus metrics updated (query duration histogram, tasks counter, active workers gauge)
```

---

## Fault Recovery

### How it works

Workers send a `Heartbeat` gRPC call to the coordinator every **5 seconds**. The coordinator marks a worker dead after **15 seconds** of missed heartbeats (3 missed heartbeats).

A background `faultMonitor` checks every 5 seconds for tasks that have been `running` for more than **30 seconds**. When it finds one:

1. Increments the reassignment counter for that partition
2. If the counter has reached 3 — marks the job as `failed`
3. Otherwise, picks a different active worker
4. Marks the old task as `reassigned`
5. Creates a new task on the replacement worker
6. Re-parses the original SQL to reconstruct the execution plan
7. Dispatches the task to the new worker

### Demo

```bash
# Start a long-running query, then kill a worker mid-execution
docker compose stop worker-2

# Coordinator detects missing heartbeat → reassigns worker-2's partition
# Query completes with 2 workers — you'll see a 'reassignment' WebSocket event

# Bring worker-2 back online
docker compose start worker-2
# Worker re-registers automatically and resumes accepting tasks
```

---

## Observability

### Prometheus metrics

Metrics are exposed at `http://<service>:9464/metrics` for coordinator and all workers.

| Metric | Type | Description |
|--------|------|-------------|
| `dataforge_query_duration_ms` | Histogram | End-to-end query execution time |
| `dataforge_tasks_total` | Counter | Total tasks, labelled by `status` (running/completed/failed) |
| `dataforge_active_workers` | Observable Gauge | Number of currently active workers |

OTel spans:
- `query.plan` — SQL parse + execution plan extraction
- `job.execute` — Full job lifecycle with `job.id`, `dataset.id`, `job.result_rows`, `job.duration_ms`
- `task.execute` — Per-worker task with `rows.scanned`, `rows.passed_filter`

### Grafana

Pre-built dashboard at http://localhost:3001 (auto-provisioned on startup).

Panels include: query throughput, task success/failure rate, active worker count, query duration distribution.

### Prometheus targets

View scrape status at http://localhost:9090/targets — all 4 targets (coordinator + 3 workers) should be `UP`.

---

## Running the Benchmark

The benchmark generates a 2-million-row CSV, uploads it, runs the GROUP BY query distributed across 3 workers, then runs the same query on a single machine — and prints the speedup.

```bash
cd benchmarks
npm install
node run_benchmark.js
```

Expected output:
```
Dataset size:          2,000,000 rows
Distributed (3 workers): 3,512 ms
Single-machine:          5,958 ms
Speedup:                 1.70×
Throughput:              ~570,000 rows/sec
```

---

## Running Tests

Tests are co-located in the `tests/` directory and use Jest.

```bash
# From the project root (requires Node.js installed locally)
cd coordinator
npm install
npm test

# Run a specific test file
npx jest tests/resultMerger.test.js
npx jest tests/predicateEvaluator.test.js
npx jest tests/partitioner.test.js

# Run with coverage
npx jest --coverage
```

### Test coverage

| Test file | What it tests |
|-----------|---------------|
| `resultMerger.test.js` | Correct AVG, MAX/MIN semantics, ORDER BY, LIMIT on merged partial results |
| `predicateEvaluator.test.js` | All 6 comparison operators on number and string columns |
| `partitioner.test.js` | CSV parsing, row splitting, column type inference |

---

## Architecture Decisions

**Why gRPC between coordinator and workers, not REST?**  
gRPC supports server-side streaming natively — workers stream partial results back as they process, without buffering everything first. REST would require workers to finish completely before sending anything, removing the streaming benefit entirely.

**Why MinIO and not a shared filesystem?**  
A shared filesystem doesn't work across distributed nodes in different containers. MinIO gives each worker independent object access — worker-1 reads partition-0, worker-2 reads partition-1, both simultaneously, with no coordination needed.

**Why partial aggregation instead of sending all rows?**  
For a GROUP BY on 2M rows with 8 distinct groups, sending raw rows means ~666,667 rows per worker × 3 workers = 2M rows through the coordinator. Partial aggregation sends 8 hash map entries per worker = 24 objects total. The difference is ~100 MB vs ~200 bytes over the network.

**Why is AVG computed as total_sum / total_count and not average of averages?**  
If worker-1 has 100 rows averaging 50, and worker-2 has 900 rows averaging 90 — the naive average of averages gives 70. The correct answer is (100×50 + 900×90) / 1000 = 86. ShardSQL always computes `total_sum / total_count`.

**What's the current bottleneck?**  
The coordinator is both a single point of failure and the merge bottleneck. For production this would be sharded across multiple coordinator instances, similar to how Presto uses a coordinator cluster.

**How would you scale beyond 3 workers?**  
Partition count equals worker count at upload time. The round-robin assignment `worker = activeWorkers[i % activeWorkers.length]` already handles N workers — changing `partitionCount` from 3 to N at upload time is the only required code change.

---

## Database Schema

```sql
-- Stores uploaded dataset metadata
datasets (id, name, original_filename, minio_path, schema_json, row_count, partition_count, created_at)

-- One row per partition (3 per dataset by default)
partitions (id, dataset_id, partition_index, minio_path, row_count, created_at)

-- Live worker registry (also mirrored in-memory for performance)
workers (id, address, port, status, last_heartbeat, registered_at)

-- One job per SQL query submission
jobs (id, sql_query, dataset_id, status, result_row_count, execution_time_ms, created_at, completed_at)

-- One task per worker per job (job has 3 tasks for 3 workers)
tasks (id, job_id, worker_id, partition_id, status, started_at, completed_at, rows_processed, error_message)
```

Job status values: `pending` → `running` → `completed` | `failed`  
Task status values: `pending` → `running` → `completed` | `failed` | `reassigned`

---

## gRPC Protocol

Defined in `proto/dataforge.proto`.

```
WorkerService (coordinator calls workers)
  ExecuteTask(TaskRequest) → stream PartialResult
  Ping(PingRequest)        → PingResponse

CoordinatorService (workers call coordinator)
  Register(WorkerInfo)          → RegisterResponse
  Heartbeat(HeartbeatRequest)   → HeartbeatResponse
```

`AggregationGroup.sums` is a `map<string, double>` that carries SUM values normally and encodes MAX/MIN with `__max__<col>` / `__min__<col>` key prefixes — avoiding the need for additional proto fields.

---

*Built by [Balram kumar](https://github.com/Balramsah108/ShardSQL.git) — B.Tech ELECTRICAL AND ELECTRONICS, IIITM Gwalior*
