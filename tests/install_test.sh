#!/usr/bin/env bash
# Offline tests for the pure parts of install.sh: no network, no Docker, no npm.
# Run: bash tests/install_test.sh   (also run by ".github/workflows/ci.yml")
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC2034  # read by install.sh when it is sourced below
TRADESFLOW_SOURCE_ONLY=1
# shellcheck source=../install.sh
source "$HERE/../install.sh"

tmp="$(mktemp -d /tmp/tradesflow-install-test.XXXXXX)"
trap 'rm -rf "$tmp"' EXIT

passed=0
failed=0
ok()   { passed=$((passed + 1)); echo "ok   $1"; }
fail() { failed=$((failed + 1)); echo "FAIL $1: $2"; }
assert_eq() {   # $1 name, $2 expected, $3 actual
  if [[ "$2" == "$3" ]]; then ok "$1"; else fail "$1" "expected [$2], got [$3]"; fi
}

# --- secrets and hashing
h="$(rand_hex 32)"
if [[ ${#h} -eq 64 && "$h" =~ ^[0-9a-f]+$ ]]; then ok "rand_hex 32 -> 64 hex characters"; else fail "rand_hex 32" "got [$h]"; fi
if [[ "$(rand_hex 16)" != "$(rand_hex 16)" ]]; then ok "rand_hex differs between calls"; else fail "rand_hex" "two equal values"; fi
assert_eq "sha256_text abc" "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad" "$(sha256_text abc)"
printf 'abc' > "$tmp/abc"
assert_eq "sha256_file abc" "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad" "$(sha256_file "$tmp/abc")"

# --- the one answer
assert_eq "is_pg_url postgresql" 0 "$(is_pg_url 'postgresql://u:p@h:5432/d?schema=public' && echo 0 || echo 1)"
assert_eq "is_pg_url postgres"   0 "$(is_pg_url 'postgres://h/d' && echo 0 || echo 1)"
assert_eq "is_pg_url https"      1 "$(is_pg_url 'https://h/d' && echo 0 || echo 1)"
assert_eq "is_pg_url bare host"  1 "$(is_pg_url 'db.internal' && echo 0 || echo 1)"
assert_eq "trim" "x y" "$(trim '  x y ')"
assert_eq "mask_url with password" "postgresql://u:***@h:5432/d" "$(mask_url 'postgresql://u:p@ss@h:5432/d')"
assert_eq "mask_url without password" "postgresql://h:5432/d" "$(mask_url 'postgresql://h:5432/d')"
assert_eq "mask_url not a url" "not a url" "$(mask_url 'not a url')"

# --- .env writing
f="$tmp/.env"
na_key=NEXTAUTH_SECRET
db_key=DATABASE_URL
write_env_file "$f" "$db_key=\"postgresql://u:pw@127.0.0.1:5433/d\"" "$na_key=\"s3cr3tvalue\""
assert_eq "write_env_file mode" "600" "$(stat -c %a "$f" 2>/dev/null || stat -f %Lp "$f")"
assert_eq "write_env_file line count" "3" "$(wc -l < "$f" | tr -d ' ')"
assert_eq "env_get quoted value" "s3cr3tvalue" "$(env_get "$na_key" "$f")"
assert_eq "env_get url with @ and :" "postgresql://u:pw@127.0.0.1:5433/d" "$(env_get "$db_key" "$f")"
if env_get MISSING "$f" >/dev/null 2>&1; then fail "env_get missing key" "returned 0"; else ok "env_get missing key fails"; fi
set_env_key "$f" NEXTAUTH_URL "\"http://localhost:3001\""
set_env_key "$f" NEXTAUTH_URL "\"http://localhost:3002\""
assert_eq "set_env_key replaces, keeps the rest" "4" "$(wc -l < "$f" | tr -d ' ')"
assert_eq "set_env_key value" "http://localhost:3002" "$(env_get NEXTAUTH_URL "$f")"
assert_eq "set_env_key keeps the secret" "s3cr3tvalue" "$(env_get "$na_key" "$f")"
assert_eq "set_env_key mode" "600" "$(stat -c %a "$f" 2>/dev/null || stat -f %Lp "$f")"

# --- install stamps (what makes a second run a no-op)
STAMP_FILE="$tmp/stamp"
if stamp_get DEPS 2>/dev/null; then fail "stamp_get before any stamp" "returned 0"; else ok "stamp_get before any stamp fails"; fi
stamp_set DEPS aaa
stamp_set CLIENT "bbb ccc"
stamp_set DEPS ddd
assert_eq "stamp_set round trip" "ddd" "$(stamp_get DEPS)"
assert_eq "stamp_set keeps other keys" "bbb ccc" "$(stamp_get CLIENT)"
assert_eq "stamp_set one line per key" "2" "$(wc -l < "$STAMP_FILE" | tr -d ' ')"

# --- ports and the Node version
major="$(node -v)"; major="${major#v}"
assert_eq "node_major" "${major%%.*}" "$(node_major)"
if command -v node >/dev/null 2>&1 && node -e '
  const s = require("net").createServer();
  s.listen(0, "127.0.0.1", () => { console.log(s.address().port); s.close(); });' > "$tmp/port" 2>/dev/null; then
  p="$(cat "$tmp/port")"
  if port_in_use "$p"; then fail "port_in_use on a closed port" "said in use"; else ok "port_in_use on a closed port is false"; fi
  node -e 'const s=require("net").createServer();s.listen(process.argv[1],"127.0.0.1",()=>{console.log("listening");setTimeout(()=>process.exit(0),4000);});' "$p" > "$tmp/listening" 2>&1 &
  listener=$!
  for _ in 1 2 3 4 5 6 7 8 9 10; do grep -q listening "$tmp/listening" 2>/dev/null && break; sleep 0.2; done
  if port_in_use "$p"; then ok "port_in_use on a listening port is true"; else fail "port_in_use on a listening port" "said free"; fi
  if [[ "$(next_free_port "$p")" -gt "$p" ]]; then ok "next_free_port skips a taken port"; else fail "next_free_port" "returned the taken port"; fi
  kill "$listener" 2>/dev/null || true
  wait "$listener" 2>/dev/null || true
else
  fail "port tests" "node could not open a listener"
fi

# --- the documented line points at this file
if grep -q 'raw.githubusercontent.com/simongonzalezdc/tradesflow/main/install.sh' "$HERE/../README.md"; then
  ok "README quick start fetches install.sh from main"
else
  fail "README quick start" "the install.sh line is not in README.md"
fi

echo "$passed passed, $failed failed"
[[ "$failed" -eq 0 ]]
