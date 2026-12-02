#!/usr/bin/env bash
# Common helpers shared by the scripts of this action.

: "${FBSD_WORKDIR:=${RUNNER_TEMP:-/tmp}/freebsd-vm}"
export FBSD_WORKDIR
FBSD_SSH_PORT="${FBSD_SSH_PORT:-2222}"

log() { echo "[freebsd-vm] $*"; }
die() { echo "::error::[freebsd-vm] $*" >&2; exit 1; }

group() { if [ -n "${GITHUB_ACTIONS:-}" ]; then echo "::group::$*"; else log "== $* =="; fi; }
endgroup() { if [ -n "${GITHUB_ACTIONS:-}" ]; then echo "::endgroup::"; fi; }

# Options shared by ssh and scp. No host key checking: the VM is throw-away
# and only reachable through the loopback forward.
FBSD_SSH_OPTS=(
  -i "$FBSD_WORKDIR/id_ed25519"
  -o StrictHostKeyChecking=no
  -o UserKnownHostsFile=/dev/null
  -o LogLevel=ERROR
  -o ServerAliveInterval=30
  -o ServerAliveCountMax=20
  -o BatchMode=yes
)

vm_ssh() { ssh "${FBSD_SSH_OPTS[@]}" -p "$FBSD_SSH_PORT" root@127.0.0.1 "$@"; }
vm_scp() { scp "${FBSD_SSH_OPTS[@]}" -P "$FBSD_SSH_PORT" "$@"; }

# wait_ssh <timeout-seconds>: block until the VM accepts ssh logins.
wait_ssh() {
  local limit="$1" start
  start=$(date +%s)
  until vm_ssh -o ConnectTimeout=5 true 2>/dev/null; do
    # qemu writes its pidfile only after daemonizing: no file yet is not a death.
    if [ -s "$FBSD_WORKDIR/qemu.pid" ] && ! kill -0 "$(cat "$FBSD_WORKDIR/qemu.pid")" 2>/dev/null; then
      tail -n 50 "$FBSD_WORKDIR/console.log" || true
      die "qemu exited unexpectedly"
    fi
    if [ $(( $(date +%s) - start )) -gt "$limit" ]; then
      tail -n 50 "$FBSD_WORKDIR/console.log" || true
      die "timed out waiting for ssh"
    fi
    sleep 5
  done
  log "ssh is up after $(( $(date +%s) - start ))s"
}

# detect_base_release: print the newest snapshot image published under
# download.freebsd.org/snapshots/VM-IMAGES/, e.g. "15.2-STABLE". The source
# tree does not matter: the VM is always based on the newest prebuilt world the
# project ships. FBSD_SNAPSHOT_URL overrides the listing (mirrors, tests).
FBSD_SNAPSHOT_URL="${FBSD_SNAPSHOT_URL:-https://download.freebsd.org/snapshots/VM-IMAGES/}"
export FBSD_SNAPSHOT_URL

detect_base_release() {
  local listing newest
  listing="$(curl -fsSL --retry 3 "$FBSD_SNAPSHOT_URL")" \
    || die "cannot list $FBSD_SNAPSHOT_URL"
  newest="$(printf '%s\n' "$listing" \
    | grep -oE 'href="[0-9]+\.[0-9]+-(STABLE|CURRENT)/"' \
    | sed -E 's/^href="//; s#/"$##' \
    | sort -Vu | tail -n1)" || newest=""
  [ -n "$newest" ] || die "no snapshot image found under $FBSD_SNAPSHOT_URL"
  echo "$newest"
}
