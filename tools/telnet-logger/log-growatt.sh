#!/usr/bin/env bash
# Continuously log the firmware's telnet debug stream (TLog's
# TelnetSerialStream, a plain-text TCP stream on port 23 - no telnet IAC
# negotiation) to a file, reconnecting automatically.
#
# The stick is only powered while there's sun, so the connection can be down
# for anywhere from a few hours to most of a winter day. This loop backs off
# while down and only logs state transitions (lost/reconnected), not every
# retry attempt, to keep the log readable over weeks of runtime.
#
# There is deliberately only ONE socat invocation per loop iteration, piped
# straight into the log file. An earlier version used a separate "probe"
# socat pointed at /dev/null to check reachability before reconnecting for
# real, but socat has no connect-and-exit mode: once a TCP connection
# succeeds it just relays bytes forever, exactly like the real logging
# invocation. If that probe ever connected, it would run forever discarding
# the stick's actual output into /dev/null, and the retry loop would never
# get back to the real logging pipeline. Instead, connect-timeout bounds how
# long a failed attempt takes, and the elapsed wall-clock time of each
# invocation is used to tell "never connected" (still down) apart from
# "connected, streamed for a while, then disconnected" (was genuinely up).
#
# Requires: socat, moreutils (for `ts`)
set -uo pipefail

HOST="${GROWATT_HOST:?set GROWATT_HOST to the stick hostname or IP}"
PORT="${GROWATT_PORT:-23}"
LOGFILE="${GROWATT_LOGFILE:-/var/log/growatt/growatt.log}"
MAX_RETRY_INTERVAL="${GROWATT_MAX_RETRY_INTERVAL:-120}"
CONNECT_TIMEOUT="${GROWATT_CONNECT_TIMEOUT:-5}"

mkdir -p "$(dirname "$LOGFILE")"

log() { printf '%s [logger] %s\n' "$(date -Is)" "$1" >> "$LOGFILE"; }

down_since=""
retry_interval=5

while true; do
  start_ts=$(date +%s)

  socat -u "TCP:${HOST}:${PORT},connect-timeout=${CONNECT_TIMEOUT},keepalive,keepidle=10,keepintvl=5,keepcnt=3" - \
    | ts '%Y-%m-%dT%H:%M:%.S%z' >> "$LOGFILE"

  elapsed=$(( $(date +%s) - start_ts ))

  if [ "$elapsed" -gt "$CONNECT_TIMEOUT" ]; then
    # Ran longer than the connect timeout, so it actually connected and
    # streamed for a while before the pipe ended - a real disconnect.
    if [ -n "$down_since" ]; then
      log "reconnected (was down since ${down_since}), disconnected again after ${elapsed}s"
    else
      log "disconnected after being up for ${elapsed}s"
    fi
    down_since="$(date -Is)"
    retry_interval=5
    sleep 1
  else
    # Never actually connected (or dropped almost immediately) - still down.
    if [ -z "$down_since" ]; then
      down_since="$(date -Is)"
      log "connection lost/unavailable, retrying with backoff (up to ${MAX_RETRY_INTERVAL}s)"
    fi
    sleep "$retry_interval"
    retry_interval=$(( retry_interval < MAX_RETRY_INTERVAL ? retry_interval * 2 : MAX_RETRY_INTERVAL ))
  fi
done
