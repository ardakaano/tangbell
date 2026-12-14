#!/bin/bash
# Integration tests for the local bridge and the CLI helpers.
# The app is started headless (no window interaction), the bridge contract is
# exercised over HTTP, then the app is stopped again.
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="$ROOT/build/Tangbell.app"
BIN="$APP/Contents/MacOS/Tangbell"
HOST="127.0.0.1:8779"
BASE="http://$HOST"
PID=""
PASS=0
FAIL=0
TMP="$(mktemp -d)"

cleanup() {
  [ -n "$PID" ] && kill "$PID" 2>/dev/null
  rm -rf "$TMP"
}
trap cleanup EXIT

ok()   { PASS=$((PASS + 1)); echo "ok   - $1"; }
fail() { FAIL=$((FAIL + 1)); echo "FAIL - $1"; }

check_code() { # name expected actual
  if [ "$2" = "$3" ]; then ok "$1 ($3)"; else fail "$1: expected $2, got $3"; fi
}

request() { # method path [curl args...] -> writes $TMP/body, echoes status code
  local method="$1" path="$2"; shift 2
  curl -sS -o "$TMP/body" -w '%{http_code}' -X "$method" "$@" "$BASE$path" 2>/dev/null || echo 000
}

if [ ! -x "$BIN" ]; then
  echo "missing $BIN: run ./scripts/build.sh first" >&2
  exit 2
fi

echo "# CLI helpers"
STATUS_OUT="$("$BIN" --status 2>&1)"
echo "$STATUS_OUT" | grep -q "OpenCode" && ok "--status reports OpenCode" || fail "--status: $STATUS_OUT"
echo "$STATUS_OUT" | grep -q "Claude Code" && ok "--status reports Claude Code" || fail "--status: $STATUS_OUT"

mkdir -p "$TMP/project"
"$BIN" --locate-test "$TMP/project" >/dev/null 2>&1
check_code "--locate-test exits 0" 0 "$?"

echo "# bridge startup"
"$BIN" >"$TMP/app.log" 2>&1 &
PID=$!
UP=0
for _ in $(seq 1 30); do
  if [ "$(curl -sS -o /dev/null -w '%{http_code}' -H "Host: $HOST" "$BASE/state" 2>/dev/null)" = "200" ]; then
    UP=1; break
  fi
  sleep 0.5
done
if [ "$UP" != "1" ]; then
  echo "bridge did not come up; app log:" >&2
  cat "$TMP/app.log" >&2
  exit 1
fi
ok "bridge listens on $HOST"

echo "# GET /state"
check_code "GET /state" 200 "$(request GET /state -H "Host: $HOST")"
grep -q 'tangbell-menu-v1' "$TMP/body" && ok "state carries the snapshot marker" || fail "state payload: $(head -c 200 "$TMP/body")"
grep -q '"rows"' "$TMP/body" && ok "state has rows" || fail "state has no rows key"

echo "# host and origin checks"
check_code "wrong Host is rejected" 403 "$(request GET /state -H 'Host: example.com')"
check_code "Origin header is rejected" 403 "$(request GET /state -H "Host: $HOST" -H 'Origin: http://example.com')"
check_code "browser Origin on POST is rejected" 403 \
  "$(request POST /status -H "Host: $HOST" -H 'Origin: https://evil.test' -H 'Content-Type: application/json' -d '{"id":"x","state":"done"}')"

echo "# routing and method checks"
check_code "unknown path is 404" 404 "$(request GET /nope -H "Host: $HOST")"
check_code "DELETE /state is 405" 405 "$(request DELETE /state -H "Host: $HOST")"
check_code "GET /status is 404" 404 "$(request GET /status -H "Host: $HOST")"

echo "# POST /status validation"
check_code "wrong Content-Type is 415" 415 \
  "$(request POST /status -H "Host: $HOST" -H 'Content-Type: text/plain' -d '{}')"
check_code "empty body is 400" 400 \
  "$(request POST /status -H "Host: $HOST" -H 'Content-Type: application/json' --data-binary '')"
check_code "malformed JSON is 400" 400 \
  "$(request POST /status -H "Host: $HOST" -H 'Content-Type: application/json' -d 'not json')"
check_code "missing id is 400" 400 \
  "$(request POST /status -H "Host: $HOST" -H 'Content-Type: application/json' -d '{"state":"done"}')"
check_code "unknown state is 400" 400 \
  "$(request POST /status -H "Host: $HOST" -H 'Content-Type: application/json' -d '{"id":"t1","state":"melting"}')"
head -c 600000 /dev/zero | tr '\0' 'a' > "$TMP/big"
check_code "oversized body is 400" 400 \
  "$(request POST /status -H "Host: $HOST" -H 'Content-Type: application/json' --data-binary @"$TMP/big")"

echo "# accept a session and read it back"
check_code "valid session is accepted" 200 \
  "$(request POST /status -H "Host: $HOST" -H 'Content-Type: application/json' \
     -d '{"id":"test-1","project":"Tangbell Test","title":"Bridge contract test","agent":"opencode","state":"done","path":"/tmp"}')"
check_code "GET /state after ingest" 200 "$(request GET /state -H "Host: $HOST")"
grep -q 'Bridge contract test' "$TMP/body" && ok "session appears in /state" || fail "session missing from /state"
grep -q 'Tangbell Test' "$TMP/body" && ok "project appears in /state" || fail "project missing from /state"
check_code "re-sending the same state is accepted" 200 \
  "$(request POST /status -H "Host: $HOST" -H 'Content-Type: application/json' \
     -d '{"id":"test-1","project":"Tangbell Test","title":"Bridge contract test","agent":"opencode","state":"done","path":"/tmp"}')"
check_code "closing the session is accepted" 200 \
  "$(request POST /status -H "Host: $HOST" -H 'Content-Type: application/json' -d '{"id":"test-1","state":"closed"}')"
request GET /state -H "Host: $HOST" >/dev/null
grep -q 'Bridge contract test' "$TMP/body" && fail "closed session still listed" || ok "closed session is gone from /state"

echo "# Claude Code hook payload"
check_code "Stop hook is accepted" 200 \
  "$(request POST /status -H "Host: $HOST" -H 'Content-Type: application/json' \
     -d '{"hook_event_name":"Stop","session_id":"abc123","cwd":"/tmp/tangbell-test"}')"
request GET /state -H "Host: $HOST" >/dev/null
grep -q 'tangbell-test' "$TMP/body" && ok "hook session appears with its folder" || fail "hook session missing"

echo
echo "passed: $PASS  failed: $FAIL"
[ "$FAIL" = "0" ]
