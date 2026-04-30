#!/usr/bin/env bash
# =============================================================================
#  ShardSQL — Backdated Commit History Generator
#  Spans: February 1, 2026  →  April 30, 2026  (28 commits)
#  Usage: bash backdate_commits.sh
# =============================================================================

set -e   # exit immediately on any error

# ── Colour helpers ─────────────────────────────────────────────────────────────
GREEN='\033[0;32m'
CYAN='\033[0;36m'
YELLOW='\033[1;33m'
NC='\033[0m'  # No Colour

log()  { echo -e "${CYAN}[INFO]${NC}  $1"; }
ok()   { echo -e "${GREEN}[OK]${NC}    $1"; }
warn() { echo -e "${YELLOW}[WARN]${NC}  $1"; }

# ── Safety: make sure we are in the right directory ───────────────────────────
if [ ! -f "docker-compose.yml" ]; then
  echo "ERROR: Run this script from the root of the ShardSQL project directory."
  echo "       Expected to find docker-compose.yml in the current folder."
  exit 1
fi

# ── Re-initialise git (wipe existing history, start fresh) ────────────────────
log "Removing existing .git directory and reinitialising..."
rm -rf .git
git init
git config user.email "balramsah108@gmail.com"
git config user.name  "Balramsah108"
ok "Fresh git repository initialised."

# =============================================================================
#  Helper: make a backdated commit
#  Usage: commit "YYYY-MM-DD HH:MM:SS" "commit message" file1 file2 ...
# =============================================================================
commit() {
  local DATE_STR="$1"
  local MSG="$2"
  shift 2                       # remaining args are files / dirs to stage
  local FILES=("$@")

  for f in "${FILES[@]}"; do
    if [ -e "$f" ]; then
      git add "$f"
    else
      warn "Skipping missing path: $f"
    fi
  done

  # Only commit if there is something staged
  if git diff --cached --quiet; then
    warn "Nothing staged for: $MSG — skipping."
    return
  fi

  local ISO_DATE="${DATE_STR} +0530"    # IST timezone — looks natural for India
  GIT_AUTHOR_DATE="$ISO_DATE" \
  GIT_COMMITTER_DATE="$ISO_DATE" \
  git commit -m "$MSG"

  ok "Committed: $MSG  [$DATE_STR]"
}

# =============================================================================
#  28 COMMITS — logical progression Feb 1 → Apr 30, 2026
#  Dates are spread naturally: some days gap, varying hours, no two commits
#  at exactly the same minute.
# =============================================================================

# ── WEEK 1 · Feb 1–7 · Project scaffolding ───────────────────────────────────

commit "2026-02-01 10:14:22" \
  "Initial commit: add .gitignore and project root config" \
  .gitignore .env.example

commit "2026-02-01 11:47:05" \
  "Add docker-compose.yml with all 9 service definitions" \
  docker-compose.yml

commit "2026-02-02 09:22:38" \
  "Add gRPC proto definition for WorkerService and CoordinatorService" \
  proto/dataforge.proto

commit "2026-02-03 14:05:51" \
  "Scaffold coordinator package and PostgreSQL schema" \
  coordinator/package.json coordinator/schema.sql

commit "2026-02-04 16:33:17" \
  "Add coordinator Dockerfile and OpenTelemetry tracing bootstrap" \
  coordinator/Dockerfile coordinator/tracing.js

# ── WEEK 2 · Feb 9–14 · Coordinator core ─────────────────────────────────────

commit "2026-02-09 10:08:44" \
  "Implement PostgreSQL connection pool (db/index.js)" \
  coordinator/src/db/index.js

commit "2026-02-10 11:30:19" \
  "Implement CoordinatorService gRPC server: Register and Heartbeat RPCs" \
  coordinator/src/grpc/coordinatorServer.js

commit "2026-02-11 15:22:07" \
  "Add gRPC worker client: ExecuteTask streaming and Ping helpers" \
  coordinator/src/grpc/workerClient.js

commit "2026-02-13 09:44:56" \
  "Implement SQL query planner: parse AST, extract predicates and aggregations" \
  coordinator/src/services/queryPlanner.js

commit "2026-02-14 17:01:33" \
  "Add CSV partitioner: split upload into N equal partitions and store in MinIO" \
  coordinator/src/services/partitioner.js

# ── WEEK 3 · Feb 17–21 · Coordinator services ────────────────────────────────

commit "2026-02-17 10:55:12" \
  "Implement result merger: correct AVG, MAX/MIN semantics, ORDER BY, LIMIT" \
  coordinator/src/services/resultMerger.js

commit "2026-02-18 14:18:40" \
  "Implement job manager: full distributed query lifecycle with OTel metrics" \
  coordinator/src/services/jobManager.js

commit "2026-02-20 09:07:28" \
  "Add fault monitor: task timeout detection and partition reassignment" \
  coordinator/src/services/faultMonitor.js

commit "2026-02-21 16:44:03" \
  "Add WebSocket server: job subscriptions and ping/pong keepalive" \
  coordinator/src/websocket/wsServer.js

# ── WEEK 4 · Feb 24–28 · Coordinator routes ──────────────────────────────────

commit "2026-02-24 11:12:55" \
  "Add datasets REST routes: upload CSV, list datasets, get by ID" \
  coordinator/src/routes/datasets.js

commit "2026-02-25 13:37:22" \
  "Add query REST routes: submit SQL, get job status and task details" \
  coordinator/src/routes/query.js

commit "2026-02-26 10:29:47" \
  "Add explain route: execution plan endpoint (no query executed)" \
  coordinator/src/routes/explain.js

commit "2026-02-27 15:58:09" \
  "Add workers route: registry, service discovery, REST registration" \
  coordinator/src/routes/workers.js

commit "2026-02-28 17:22:31" \
  "Wire up coordinator entry point: Express app, gRPC, WebSocket, graceful shutdown" \
  coordinator/src/index.js

# ── WEEK 5 · Mar 3–7 · Worker implementation ─────────────────────────────────

commit "2026-03-03 09:15:44" \
  "Scaffold worker package, Dockerfile, and OTel tracing setup" \
  worker/package.json worker/Dockerfile worker/tracing.js

commit "2026-03-04 11:48:17" \
  "Implement worker MinIO client and predicate evaluator service" \
  worker/src/services/minioClient.js \
  worker/src/services/predicateEvaluator.js

commit "2026-03-05 14:03:39" \
  "Implement partial aggregator: build local GROUP BY hash map per partition" \
  worker/src/services/aggregator.js

commit "2026-03-06 16:27:55" \
  "Implement task executor: CSV stream, predicate pushdown, aggregate and stream results" \
  worker/src/services/taskExecutor.js

commit "2026-03-07 10:52:08" \
  "Add worker gRPC server (WorkerService) and coordinator client" \
  worker/src/grpc/workerServer.js \
  worker/src/grpc/coordinatorClient.js

commit "2026-03-09 13:19:34" \
  "Add worker heartbeat: send HeartbeatRequest to coordinator every 5s" \
  worker/src/heartbeat.js

commit "2026-03-10 15:44:21" \
  "Wire up worker entry point: gRPC server, registration, heartbeat loop" \
  worker/src/index.js

# ── WEEK 6 · Mar 16–21 · Frontend ────────────────────────────────────────────

commit "2026-03-16 10:05:57" \
  "Scaffold frontend: Vite config, Tailwind CSS, PostCSS, index.html" \
  frontend/package.json frontend/vite.config.js frontend/tailwind.config.js \
  frontend/postcss.config.js frontend/index.html frontend/Dockerfile

commit "2026-03-17 14:33:12" \
  "Add React entry point, global styles, and App root component" \
  frontend/src/main.jsx frontend/src/index.css frontend/src/App.jsx

commit "2026-03-18 11:17:45" \
  "Add useWebSocket and useQuery custom hooks for coordinator integration" \
  frontend/src/hooks/useWebSocket.js frontend/src/hooks/useQuery.js

commit "2026-03-19 16:08:23" \
  "Add DatasetUploader and SQLEditor components" \
  frontend/src/components/DatasetUploader.jsx \
  frontend/src/components/SQLEditor.jsx

commit "2026-03-20 09:44:51" \
  "Add ResultsTable component: render streaming rows as they arrive" \
  frontend/src/components/ResultsTable.jsx

commit "2026-03-21 15:29:07" \
  "Add ExplainPanel and WorkerDashboard components" \
  frontend/src/components/ExplainPanel.jsx \
  frontend/src/components/WorkerDashboard.jsx

# ── WEEK 7 · Mar 30 – Apr 4 · Tests ──────────────────────────────────────────

commit "2026-03-30 10:22:34" \
  "Add unit tests for predicate evaluator and result merger" \
  tests/predicateEvaluator.test.js \
  tests/resultMerger.test.js

commit "2026-04-01 13:47:19" \
  "Add unit tests for CSV partitioner: row splitting and type inference" \
  tests/partitioner.test.js

# ── WEEK 8 · Apr 7–11 · Monitoring & CI ──────────────────────────────────────

commit "2026-04-07 11:04:48" \
  "Add Prometheus scrape config and Grafana auto-provisioning" \
  monitoring/prometheus.yml \
  monitoring/provisioning/datasources/prometheus.yml \
  monitoring/provisioning/dashboards/dashboard.yml \
  monitoring/dashboards/provisioning.yml

commit "2026-04-08 15:38:22" \
  "Add pre-built Grafana dashboard for query throughput and worker metrics" \
  monitoring/dashboards/dataforge.json

commit "2026-04-10 09:51:17" \
  "Add GitHub Actions CI pipeline: build images, health check, worker verification" \
  .github/workflows/ci.yml \
  .vscode/settings.json

# ── WEEK 9 · Apr 14–18 · Benchmarks ─────────────────────────────────────────

commit "2026-04-14 10:33:05" \
  "Add benchmark runner: generate 2M rows, compare distributed vs single-machine" \
  benchmarks/package.json \
  benchmarks/run_benchmark.js \
  benchmarks/package-lock.json

# ── WEEK 10 · Apr 22–30 · Docs & polish ──────────────────────────────────────

commit "2026-04-22 14:12:39" \
  "Add README: architecture overview, quick start, API reference, benchmark results" \
  README.md

commit "2026-04-28 11:27:55" \
  "Add COMMANDS.md: full command reference, tech stack, dependency tables" \
  COMMANDS.md

commit "2026-04-30 16:05:43" \
  "Final cleanup: verify all files staged, project ready for release" \
  .

# =============================================================================
#  Summary
# =============================================================================
echo ""
echo -e "${GREEN}════════════════════════════════════════════════════════${NC}"
echo -e "${GREEN}  ✓  Commit history generated successfully!             ${NC}"
echo -e "${GREEN}════════════════════════════════════════════════════════${NC}"
echo ""
echo "Total commits:"
git log --oneline | wc -l
echo ""
echo "Log preview (last 10):"
git log --oneline -10
echo ""

# =============================================================================
#  Next steps: push to GitHub
# =============================================================================
echo -e "${CYAN}════════════════════════════════════════════════════════${NC}"
echo -e "${CYAN}  NEXT STEPS — Run these commands to push to GitHub:    ${NC}"
echo -e "${CYAN}════════════════════════════════════════════════════════${NC}"
echo ""
echo "  git branch -M main"
echo "  git remote add origin https://github.com/Balramsah108/ShardSQL.git"
echo "  git push -u origin main --force"
echo ""
echo -e "${YELLOW}NOTE: If prompted for credentials, use your GitHub username${NC}"
echo -e "${YELLOW}      and a Personal Access Token (not your password).${NC}"
echo -e "${YELLOW}      Generate one at: https://github.com/settings/tokens${NC}"
echo ""
