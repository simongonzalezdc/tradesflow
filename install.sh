#!/usr/bin/env bash
# TradesFlow installer: one line installs the app, creates the schema and the secret, and starts it.
#
#   curl -fsSL https://raw.githubusercontent.com/simongonzalezdc/tradesflow/main/install.sh | bash
#   ./install.sh [POSTGRES_URL] [--port N]
#   curl … | bash -s -- [POSTGRES_URL] [--port N] [--ref GIT_REF]
#
# The user answers one question, "Where is Postgres?". Enter means a local Postgres that this
# script starts in Docker (compose.yaml in this repository); a URL means that database. The script
# then generates the session secret itself (never shown), writes .env at 0600, installs the
# dependencies, applies the Prisma schema and runs the dev server. A second run changes nothing
# except that it starts what is stopped.
#
# Piped form (no checkout): keeps its own copy of the repository under ~/.local/share/tradesflow.
# Checkout form (run as a file inside a clone): works on that checkout.
# Nothing this script prints contains a secret: the .env values it echoes are masked.
set -euo pipefail

REPO_URL="${TRADESFLOW_REPO_URL:-https://github.com/simongonzalezdc/tradesflow.git}"
DEFAULT_REF="${TRADESFLOW_REF:-main}"
DATA_HOME="${XDG_DATA_HOME:-$HOME/.local/share}/tradesflow"
DB_ENV_FILE="$DATA_HOME/db.env"   # the local database's password and port, one per machine, 0600
APP_DIR=""
ENV_FILE=""
STAMP_FILE=""
PORT=""
REF=""
DB_PORT=""

say() { printf '%s\n' "$*"; }
die() { printf '%s\n' "install.sh: $*" >&2; exit 1; }

trim() { local s="$1"; s="${s#"${s%%[![:space:]]*}"}"; printf '%s\n' "${s%"${s##*[![:space:]]}"}"; }

rand_hex() { od -An -N"$1" -tx1 /dev/urandom | tr -d ' \n'; }   # $1 bytes, as hex

sha256_file() {
  if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1" | cut -d' ' -f1
  else shasum -a 256 "$1" | cut -d' ' -f1; fi
}
sha256_text() {
  if command -v sha256sum >/dev/null 2>&1; then printf '%s' "$1" | sha256sum | cut -d' ' -f1
  else printf '%s' "$1" | shasum -a 256 | cut -d' ' -f1; fi
}

is_pg_url() { [[ "$1" =~ ^postgres(ql)?://[^[:space:]]+$ ]]; }

mask_url() {   # the URL with its password replaced by three asterisks
  local u="$1" head tail userinfo hostpath
  if [[ "$u" != *"://"* || "$u" != *"@"* ]]; then printf '%s\n' "$u"; return 0; fi
  head="${u%%://*}://"
  tail="${u#*://}"
  userinfo="${tail%@*}"      # everything before the last @
  hostpath="${tail##*@}"     # everything after the last @
  if [[ "$userinfo" != *:* ]]; then printf '%s\n' "$u"; return 0; fi
  printf '%s%s:***@%s\n' "$head" "${userinfo%%:*}" "$hostpath"
}

env_get() {   # $1 key, $2 file: the value without its quotes; fails when the key is absent
  local line v
  line=$(grep -m1 -E "^$1=" "$2" 2>/dev/null) || return 1
  v="${line#*=}"
  v="${v%\"}"; v="${v#\"}"; v="${v%\'}"; v="${v#\'}"
  printf '%s\n' "$v"
}
write_env_file() {   # $1 path, then KEY=VALUE lines, already quoted
  local f="$1"; shift
  local tmp="$f.tmp.$$" kv
  {
    printf '%s\n' "# Written by install.sh on $(date -u +%FT%TZ). Private to your user (0600); never commit it."
    for kv in "$@"; do printf '%s\n' "$kv"; done
  } > "$tmp"
  chmod 600 "$tmp"
  mv "$tmp" "$f"
}
set_env_key() {   # $1 file, $2 key, $3 value (already quoted): replaces the key's line, or appends it
  local f="$1" key="$2" val="$3" line replaced=0
  local tmp="$f.tmp.$$"
  : > "$tmp"
  while IFS= read -r line || [[ -n "$line" ]]; do
    if [[ "$line" == "$key="* ]]; then
      printf '%s=%s\n' "$key" "$val" >> "$tmp"; replaced=1
    else
      printf '%s\n' "$line" >> "$tmp"
    fi
  done < "$f"
  if [[ "$replaced" != 1 ]]; then printf '%s=%s\n' "$key" "$val" >> "$tmp"; fi
  chmod 600 "$tmp"
  mv "$tmp" "$f"
}
stamp_get() { [[ -f "$STAMP_FILE" ]] || return 1; env_get "$1" "$STAMP_FILE"; }
stamp_set() {   # $1 key, $2 value: the file keeps one line per key
  local tmp="$STAMP_FILE.tmp.$$"
  if [[ -f "$STAMP_FILE" ]]; then
    grep -v -E "^$1=" "$STAMP_FILE" > "$tmp" || true
  else
    : > "$tmp"
  fi
  printf '%s=%s\n' "$1" "$2" >> "$tmp"
  mv "$tmp" "$STAMP_FILE"
}

port_in_use()    { (exec 3<>"/dev/tcp/127.0.0.1/$1") 2>/dev/null; }
next_free_port() { local p="$1"; while port_in_use "$p"; do p=$((p + 1)); done; printf '%s\n' "$p"; }
node_major()     { local v; v=$(node -v 2>/dev/null) || return 1; v="${v#v}"; printf '%s\n' "${v%%.*}"; }

resolve_compose() {
  if docker compose version >/dev/null 2>&1; then COMPOSE=(docker compose)
  elif command -v docker-compose >/dev/null 2>&1; then COMPOSE=(docker-compose)
  else return 1; fi
}
compose() { "${COMPOSE[@]}" --project-directory "$APP_DIR" --env-file "$DB_ENV_FILE" -f "$APP_DIR/compose.yaml" "$@"; }
db_ready() { docker exec tradesflow-db pg_isready -U tradesflow -d tradesflow >/dev/null 2>&1; }

usage() {
  cat <<'EOF'
install.sh [POSTGRES_URL] [--port N] [--ref GIT_REF]

  POSTGRES_URL   answer to "Where is Postgres?" on the command line (skips the question)
  --port N       port for the app (default 3000, the next free one if it is taken)
  --ref GIT_REF  piped form only: commit or branch to fetch (default: main)
  --help         this text
EOF
}

parse_args() {
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --help|-h) usage; exit 0 ;;
      --port)    [[ $# -ge 2 && "$2" =~ ^[0-9]+$ ]] || die "--port needs a number"; PORT="$2"; shift 2 ;;
      --ref)     [[ $# -ge 2 ]] || die "--ref needs a commit or branch"; REF="$2"; shift 2 ;;
      --*)       die "unknown option $1 (try --help)" ;;
      *)         if [[ -n "$PG_URL_ARG" ]]; then die "unexpected argument $1"; fi; PG_URL_ARG="$(trim "$1")"; shift ;;
    esac
  done
}

ask_postgres() {   # sets PG_URL when the user gives one; Enter leaves it empty (the local default)
  local prompt='Where is Postgres? [default: a local one this installer starts] '
  local answer=''
  while true; do
    if ! printf '%s' "$prompt" > /dev/tty 2>/dev/null; then
      say "No terminal to ask on, so: the default, a local Postgres this installer starts."
      return 0
    fi
    answer=''
    IFS= read -r answer < /dev/tty || answer=''
    answer="$(trim "$answer")"
    if [[ -z "$answer" ]]; then return 0; fi
    if is_pg_url "$answer"; then PG_URL="$answer"; return 0; fi
    say "That is not a PostgreSQL URL (it starts with postgresql:// or postgres://). Paste one, or press Enter for the default."
  done
}

need_docker() {
  command -v docker >/dev/null 2>&1 || die "Docker is not installed, and the default needs it to start a local Postgres. Install Docker (with Compose) and run again, or run again with your Postgres URL as the argument."
  resolve_compose || die "Docker Compose is not available (try 'docker compose version'). Install it (Docker Desktop has it; on Linux: docker-compose-plugin) and run again, or run again with your Postgres URL as the argument."
  docker info >/dev/null 2>&1 || die "Docker is installed but not running or not usable by this user. Start it and run again, or run again with your Postgres URL as the argument."
}

ensure_local_db() {   # the machine-wide credentials, then the container, then until it answers
  local pw="" pg_pass_key=POSTGRES_PASSWORD db_port_key=TRADESFLOW_DB_PORT
  mkdir -p "$DATA_HOME"
  if [[ -f "$DB_ENV_FILE" ]]; then
    pw="$(env_get "$pg_pass_key" "$DB_ENV_FILE")" || pw=""
    DB_PORT="$(env_get "$db_port_key" "$DB_ENV_FILE")" || DB_PORT=""
  fi
  if [[ -z "$DB_PORT" ]] || ! [[ "$DB_PORT" =~ ^[0-9]+$ ]]; then DB_PORT="$(next_free_port 5433)"; fi
  if [[ -z "$pw" ]]; then
    pw="$(rand_hex 24)"
    say "→ Local database: password generated (never shown)"
  fi
  write_env_file "$DB_ENV_FILE" "$pg_pass_key=$pw" "$db_port_key=$DB_PORT"
  say "→ Local database: starting postgres:16-alpine on 127.0.0.1:$DB_PORT (first time: pulling the image)"
  compose up -d db
  local i
  for i in $(seq 1 90); do
    if db_ready; then say "  Postgres answers (pg_isready, after ${i} s)"; return 0; fi
    sleep 1
  done
  compose logs --tail 20 db || true
  die "Postgres did not answer within 90 s. See 'docker logs tradesflow-db'."
}

stop_child() {   # the dev server on Ctrl+C or SIGTERM: TERM its group, up to 10 s, then KILL
  local child="$1" i
  set +e
  kill -TERM "-$child" 2>/dev/null || kill -TERM "$child" 2>/dev/null
  for i in $(seq 1 20); do kill -0 "$child" 2>/dev/null || break; sleep 0.5; done
  kill -KILL "-$child" 2>/dev/null || kill -KILL "$child" 2>/dev/null
  wait "$child" 2>/dev/null
  say "Stopped."
  exit 0
}

run_dev_server() {
  local port="$1" child rc=0
  say "→ TradesFlow: http://localhost:$port   (stop with Ctrl+C; to start it again, run the same line)"
  set -m                       # the dev server gets its own process group, so one kill reaches it
  npm run dev -- -p "$port" -H 127.0.0.1 &
  child=$!
  set +m
  trap 'stop_child "$child"' INT TERM
  set +e
  wait "$child"
  rc=$?
  set -e
  trap - INT TERM
  if [[ "$rc" -ne 0 ]]; then die "the dev server exited with code $rc (see its output above)"; fi
}

main() {
  umask 077
  local PG_URL="" PG_URL_ARG=""
  parse_args "$@"
  command -v node >/dev/null 2>&1 || die "Node.js 20 or newer is needed (node not found)."
  command -v npm >/dev/null 2>&1 || die "npm is needed (npm not found)."
  [[ "$(node_major)" -ge 20 ]] || die "Node.js 20 or newer is needed (this is $(node -v))."

  if [[ -n "${BASH_SOURCE[0]:-}" && -f "${BASH_SOURCE[0]}" ]]; then
    APP_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
    [[ -z "$REF" ]] || die "--ref is for the piped form; this run works on the checkout it sits in."
    say "→ Checkout form: $APP_DIR at $(git -C "$APP_DIR" rev-parse --short HEAD 2>/dev/null || echo '?')"
  else
    APP_DIR="$DATA_HOME/repo"
    local ref="${REF:-$DEFAULT_REF}"
    command -v git >/dev/null 2>&1 || die "git is needed to fetch TradesFlow (git not found)."
    if [[ ! -d "$APP_DIR/.git" ]]; then
      say "→ Fetching TradesFlow ($ref) into $APP_DIR"
      mkdir -p "$APP_DIR"
      git -C "$APP_DIR" -c init.defaultBranch=main init -q
      git -C "$APP_DIR" remote add origin "$REPO_URL"
      git -C "$APP_DIR" fetch -q --depth 1 origin "$ref"
      git -C "$APP_DIR" checkout -q FETCH_HEAD
    else
      git -C "$APP_DIR" fetch -q --depth 1 origin "$ref"
      local want head_now
      want="$(git -C "$APP_DIR" rev-parse FETCH_HEAD)"
      head_now="$(git -C "$APP_DIR" rev-parse HEAD)"
      if [[ "$want" != "$head_now" ]]; then
        git -C "$APP_DIR" checkout -q FETCH_HEAD
        say "→ Updated to $want"
      else
        say "→ Already at $want (unchanged)"
      fi
    fi
    say "→ Piped form: $APP_DIR at $(git -C "$APP_DIR" rev-parse --short HEAD 2>/dev/null || echo '?')"
  fi
  cd "$APP_DIR"
  [[ -f package.json && -f prisma/schema.prisma && -f compose.yaml ]] || die "$APP_DIR is not a TradesFlow checkout (package.json, prisma/schema.prisma, compose.yaml)."
  ENV_FILE="$APP_DIR/.env"
  STAMP_FILE="$APP_DIR/node_modules/.tradesflow-install"

  local db_url_key=DATABASE_URL na_key=NEXTAUTH_SECRET na_url_key=NEXTAUTH_URL db_port_key=TRADESFLOW_DB_PORT
  local bundled=0 db_url="" secret=""
  if [[ -f "$ENV_FILE" ]]; then
    db_url="$(env_get "$db_url_key" "$ENV_FILE")" || db_url=""
    secret="$(env_get "$na_key" "$ENV_FILE")" || secret=""
    if [[ -z "$db_url" || -z "$secret" ]]; then
      die "$ENV_FILE exists but has no $db_url_key or $na_key line; remove it and run again."
    fi
    if [[ -n "$PG_URL_ARG" && "$PG_URL_ARG" != "$db_url" ]]; then
      die "$ENV_FILE already points at a database; to change it, remove $ENV_FILE and run again."
    fi
    if DB_PORT="$(env_get "$db_port_key" "$ENV_FILE" 2>/dev/null)"; then bundled=1; fi
    say "→ Already installed: .env exists, its secret is kept. Nothing is installed again."
  else
    PG_URL="$PG_URL_ARG"
    [[ -n "$PG_URL" ]] || ask_postgres
    if [[ -n "$PG_URL" ]]; then
      is_pg_url "$PG_URL" || die "that is not a PostgreSQL URL (it starts with postgresql:// or postgres://)."
      say "→ Database: your Postgres at $(mask_url "$PG_URL")"
      db_url="$PG_URL"
    else
      need_docker
      bundled=1
      ensure_local_db
      local pw="" ; pw="$(env_get POSTGRES_PASSWORD "$DB_ENV_FILE")" || pw=""
      db_url="postgresql://tradesflow:$pw@127.0.0.1:$DB_PORT/tradesflow?schema=public"
    fi
    secret="$(rand_hex 32)"
    local lines=("$db_url_key=\"$db_url\"" "$na_key=\"$secret\"" "$na_url_key=\"http://localhost:3000\"")
    if [[ "$bundled" == 1 ]]; then lines+=("$db_port_key=$DB_PORT"); fi
    write_env_file "$ENV_FILE" "${lines[@]}"
    say "  .env written (0600):"
    say "    $db_url_key=\"$(mask_url "$db_url")\""
    say "    $na_key=\"***\" (${#secret} characters, generated, never shown)"
    say "    $na_url_key=\"http://localhost:3000\""
    if [[ "$bundled" == 1 ]]; then say "    $db_port_key=$DB_PORT"; fi
  fi

  if [[ "$bundled" == 1 ]]; then
    need_docker
    if db_ready; then
      say "→ Local database: already running (127.0.0.1:$DB_PORT)"
    else
      ensure_local_db
    fi
  fi

  [[ -n "$PORT" ]] || PORT="$(next_free_port 3000)"
  if [[ "$(env_get "$na_url_key" "$ENV_FILE")" != "http://localhost:$PORT" ]]; then
    set_env_key "$ENV_FILE" "$na_url_key" "\"http://localhost:$PORT\""
    say "→ Port $PORT for the app (3000 is taken or was not requested); .env's $na_url_key follows."
  fi

  export DATABASE_URL="$db_url"   # the Prisma CLI reads it from the environment, not from .env
  local lock_sha schema_sha db_sha bin
  lock_sha="$(sha256_file package-lock.json)"
  schema_sha="$(sha256_file prisma/schema.prisma)"
  db_sha="$(sha256_text "$db_url")"
  bin="$APP_DIR/node_modules/.bin/prisma"
  if [[ "$(stamp_get DEPS 2>/dev/null || true)" == "$lock_sha" && -x "$bin" ]]; then
    say "→ Dependencies: already installed (package-lock.json unchanged)"
  else
    say "→ Dependencies: npm ci"
    npm ci
    stamp_set DEPS "$lock_sha"
  fi
  [[ -x "$bin" ]] || die "prisma is not in node_modules after npm ci."
  if [[ "$(stamp_get CLIENT 2>/dev/null || true)" == "$lock_sha $schema_sha" ]]; then
    say "→ Prisma client: already generated"
  else
    say "→ Prisma client: prisma generate"
    "$bin" generate
    stamp_set CLIENT "$lock_sha $schema_sha"
  fi
  if [[ "$(stamp_get SCHEMA 2>/dev/null || true)" == "$schema_sha $db_sha" ]]; then
    say "→ Schema: already applied (schema.prisma unchanged, same database)"
  else
    if ls prisma/migrations/*/migration.sql >/dev/null 2>&1; then
      say "→ Schema: prisma migrate deploy ($(find prisma/migrations -name migration.sql | wc -l | tr -d ' ') migrations)"
      "$bin" migrate deploy
    else
      say "→ Schema: prisma db push (this repository has no migrations folder)"
      "$bin" db push --skip-generate
    fi
    stamp_set SCHEMA "$schema_sha $db_sha"
  fi
  run_dev_server "$PORT"
}

if [[ "${TRADESFLOW_SOURCE_ONLY:-}" != "1" ]]; then
  main "$@"
fi
