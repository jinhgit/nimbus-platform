#!/usr/bin/env bash
set -euo pipefail

repo_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)
api_dir="$repo_dir/apps/api"
web_dir="$repo_dir/apps/web"
log_dir="$repo_dir/tmp/nimbus-local"
api_url=http://localhost:8380
web_url=http://localhost:3300
mode=stack
verify=false
open_browser=false
run_tests=false

for option in "$@"; do
  case "$option" in
    --h2) mode=h2 ;;
    --verify) verify=true ;;
    --open) open_browser=true ;;
    --test) run_tests=true; verify=true ;;
    -h|--help)
      printf 'Usage: bash scripts/start-local.sh [--h2] [--verify | --test] [--open]\n\nDefault: PostgreSQL, Redis, Prometheus, Grafana, API and Web.\n--h2: Only API and Web using an H2 file database.\n--verify: Also run OpenAPI and the demo flow, creating demo records.\n--test: Run Gradle tests and Chrome E2E in addition to --verify.\n--open: Open the login page in the system browser.\nCtrl+C stops this run and preserves its database and logs.\n'
      exit 0 ;;
    *) printf 'Unknown option: %s\n' "$option" >&2; exit 2 ;;
  esac
done

for program in node npm curl lsof; do
  command -v "$program" >/dev/null || { printf '%s is required.\n' "$program" >&2; exit 1; }
done
node -e 'if (+process.versions.node.split(".")[0] < 20) { console.error("Node.js 20+ is required."); process.exit(1); }'
if $verify && ! command -v python3 >/dev/null; then
  printf 'Python 3 is required for --verify and --test.\n' >&2
  exit 1
fi

java_has_version_21() {
  "$1" -version 2>&1 | grep -E '^.*version "21([."+-])' >/dev/null
}

if [[ -n ${JAVA_HOME:-} ]] && java_has_version_21 "$JAVA_HOME/bin/java"; then
  java_bin="$JAVA_HOME/bin/java"
elif [[ -x /usr/libexec/java_home ]] && JAVA_HOME=$(/usr/libexec/java_home -v 21 2>/dev/null) && java_has_version_21 "$JAVA_HOME/bin/java"; then
  export JAVA_HOME
  java_bin="$JAVA_HOME/bin/java"
elif java_has_version_21 java; then
  unset JAVA_HOME
  java_bin=java
else
  printf 'Java 21 is required. Set JAVA_HOME to a Java 21 JDK.\n' >&2
  exit 1
fi

for port in 8380 3300; do
  if lsof -nP -iTCP:"$port" -sTCP:LISTEN >/dev/null 2>&1; then
    printf 'Port %s is already in use. Stop the existing listener before starting Nimbus.\n' "$port" >&2
    exit 1
  fi
done

compose=(docker compose --project-name nimbus-local --file "$repo_dir/docker-compose.yml" --file "$repo_dir/infra/docker/compose.local.yml" --profile observability)
if [[ $mode == stack ]]; then
  command -v docker >/dev/null && docker info --format '{{.ServerVersion}}' >/dev/null || {
    printf 'Start Docker with Compose 2.24.4+ or use --h2.\n' >&2
    exit 1
  }
  "${compose[@]}" config --quiet
fi

mkdir -p "$log_dir"
api_pid=''
web_pid=''
compose_started=false
cleanup() {
  trap - EXIT
  if [[ -n $web_pid ]]; then kill "$web_pid" 2>/dev/null || true; fi
  if [[ -n $api_pid ]]; then kill "$api_pid" 2>/dev/null || true; fi
  if [[ -n $web_pid ]]; then wait "$web_pid" 2>/dev/null || true; fi
  if [[ -n $api_pid ]]; then wait "$api_pid" 2>/dev/null || true; fi
  if $compose_started; then "${compose[@]}" stop || true; fi
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

wait_for_http() {
  local url=$1 pid=$2 log=$3
  for ((attempt=1; attempt<=90; attempt++)); do
    if curl -fsS --max-time 2 "$url" >/dev/null 2>&1; then return 0; fi
    if ! kill -0 "$pid" 2>/dev/null; then break; fi
    sleep 2
  done
  printf 'Startup failed for %s. See %s\n' "$url" "$log" >&2
  return 1
}

printf 'Building the API and Web…\n'
gradle_tasks=(bootJar)
if $run_tests; then gradle_tasks+=(test); fi
(cd "$api_dir" && ./gradlew "${gradle_tasks[@]}")
(
  cd "$web_dir"
  install_key=$(node --version && cksum package.json package-lock.json)
  if [[ ! -x node_modules/.bin/next || ! -f node_modules/.nimbus-install-key || $(<node_modules/.nimbus-install-key) != "$install_key" ]]; then
    npm ci --prefer-offline
    printf '%s\n' "$install_key" >node_modules/.nimbus-install-key
  fi
  NEXT_PUBLIC_API_URL="$api_url" npm run build
)

api_args=(--server.address=127.0.0.1 --server.port=8380 '--nimbus.cors.allowed-origins=http://localhost:3300,http://127.0.0.1:3300' --nimbus.k8s.enabled=false --nimbus.auth.dev-login-enabled=true)
if [[ $mode == stack ]]; then
  compose_started=true
  "${compose[@]}" up -d --wait --wait-timeout 90
  api_args+=(--spring.profiles.active=default
    --spring.datasource.url=jdbc:postgresql://127.0.0.1:55433/nimbus
    --spring.datasource.username=nimbus --spring.datasource.password=nimbus
    --spring.data.redis.host=127.0.0.1 --spring.data.redis.port=56380
    --nimbus.observability.prometheus-url=http://localhost:19091
    --nimbus.observability.grafana-url=http://localhost:13002
    --nimbus.observability.loki-url=)
else
  api_args+=(--spring.profiles.active=local
    "--spring.datasource.url=jdbc:h2:file:$log_dir/data/nimbus;MODE=PostgreSQL;DATABASE_TO_LOWER=TRUE;DEFAULT_NULL_ORDERING=HIGH"
    --nimbus.observability.prometheus-url= --nimbus.observability.grafana-url= --nimbus.observability.loki-url=)
fi

(
  cd "$api_dir"
  exec "$java_bin" -jar build/libs/nimbus-api-0.0.1-SNAPSHOT.jar "${api_args[@]}"
) >"$log_dir/api.log" 2>&1 &
api_pid=$!
(
  cd "$web_dir"
  exec ./node_modules/.bin/next start --hostname 127.0.0.1 --port 3300
) >"$log_dir/web.log" 2>&1 &
web_pid=$!

wait_for_http "$api_url/actuator/health/readiness" "$api_pid" "$log_dir/api.log"
wait_for_http "$web_url/login" "$web_pid" "$log_dir/web.log"
printf '\nPortal  %s/login\nAPI     %s/api/v1/health\n' "$web_url" "$api_url"
if [[ $mode == stack ]]; then
  printf 'Prometheus  http://localhost:19091\nGrafana     http://localhost:13002\n'
fi
printf 'Logs    %s\n' "$log_dir"

if $open_browser; then
  if [[ $(uname -s) == Darwin ]]; then
    open "$web_url/login" || printf 'Open %s/login in your browser.\n' "$web_url"
  elif command -v xdg-open >/dev/null; then
    xdg-open "$web_url/login" || printf 'Open %s/login in your browser.\n' "$web_url"
  fi
fi

if $verify; then
  cd "$repo_dir"
  bash scripts/check-openapi-sync.sh
  API_URL="$api_url" bash scripts/verify-demo-flow.sh
fi
if $run_tests; then
  (cd "$web_dir" && CI= NEXT_PUBLIC_API_URL="$api_url" PLAYWRIGHT_BASE_URL="$web_url" npm run test:e2e)
fi

printf 'Nimbus is running. Press Ctrl+C to stop.\n'
while kill -0 "$api_pid" 2>/dev/null && kill -0 "$web_pid" 2>/dev/null; do sleep 2; done
printf 'A server exited unexpectedly. See %s\n' "$log_dir" >&2
exit 1
