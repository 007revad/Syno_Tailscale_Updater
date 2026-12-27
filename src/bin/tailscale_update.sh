#!/bin/bash
#----------------------------------------------------------
# Tailscale Updater - root-run script.
#
# DSM 7: called by synotailscaleupdater-helper (setuid root).
# DSM 6: called directly by postinst/postupgrade (already root).
#
# Usage:
#   tailscale_update.sh update        run "tailscale update --yes" now
#   tailscale_update.sh update_later  run "update" detached, after a short
#                                     delay, and return immediately
#   tailscale_update.sh selfheal      re-secure this package's scripts
#
# "tailscale update --yes" downloads the latest spk from
# pkgs.tailscale.com, checks its signature and installs it through DSM,
# so Package Center shows the new version afterwards.
#----------------------------------------------------------

PKG_NAME="Tailscale_Updater"
PKG_ROOT="/var/packages/${PKG_NAME}"
BIN_DIR="${PKG_ROOT}/target/bin"
TAILSCALE="/usr/local/bin/tailscale"
DELAY=20            # seconds update_later waits so DSM can finish the install/upgrade first
MAX_LOG_LINES=300

# Get DSM major version
dsm=$(/usr/syno/bin/synogetkeyvalue /etc.defaults/VERSION majorversion)
if ! [[ "$dsm" =~ ^[0-9]+$ ]]; then
    echo "Unable to determine DSM version" >&2
    exit 1
fi
if [[ $dsm -ge 7 ]]; then
    VAR_DIR="${PKG_ROOT}/var"
else
    VAR_DIR="${PKG_ROOT}/etc"
fi
LOG_FILE="${VAR_DIR}/update.log"

log() {
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] $1" >> "$LOG_FILE" 2>/dev/null
}

trim_log() {
    [[ -f "$LOG_FILE" ]] || return 0
    if [[ $(wc -l < "$LOG_FILE") -gt $MAX_LOG_LINES ]]; then
        tail -n "$MAX_LOG_LINES" "$LOG_FILE" > "${LOG_FILE}.tmp" 2>/dev/null \
            && cat "${LOG_FILE}.tmp" > "$LOG_FILE" 2>/dev/null
        rm -f "${LOG_FILE}.tmp"
    fi
}

# ---------------------------------------------------------------------
# Self-heal file ownership (same reasoning as CPUTemp's cpu_temp_api.sh).
#
# postinst runs as the package user, so it can never chown anything and
# every file under bin/ starts out owned by that user. An owner can
# chmod u+w their own file even when the directory is 555, so a file
# that root later executes via the setuid helper must not stay
# package-user-owned. This script always runs as root, so it takes
# ownership of every script in bin/ (and itself) on each invocation.
#
# LIMITATION (accepted, as in CPUTemp): this cannot protect this script
# if it was replaced before this code first ran. The window is the time
# between postinst finishing and the first helper call, and postinst's
# own helper call at the end of this package's install closes it.
# ---------------------------------------------------------------------
self_heal() {
    local f owner
    for f in "$BIN_DIR"/*.sh "$0"; do
        [[ -f "$f" ]] || continue
        owner="$(stat -c '%U' "$f" 2>/dev/null)"
        if [[ "$owner" != "root" ]]; then
            chown root:root "$f" 2>/dev/null
            chmod 555 "$f" 2>/dev/null
            log "self-heal secured $f (was owned by $owner)"
        fi
    done
    # Keep the log writable for the package user, as CPUTemp does for api.log
    if [[ -f "$LOG_FILE" ]]; then
        chown "${PKG_NAME}:${PKG_NAME}" "$LOG_FILE" 2>/dev/null
        chmod 644 "$LOG_FILE" 2>/dev/null
    fi
}

self_heal

do_update() {
    if [[ ! -x "$TAILSCALE" ]]; then
        log "ERROR: $TAILSCALE not found - is Tailscale installed?"
        return 1
    fi

    local before after out rc
    before=$("$TAILSCALE" version 2>/dev/null | head -n1)
    log "Starting: tailscale update --yes (installed: ${before:-unknown})"

    out=$("$TAILSCALE" update --yes 2>&1)
    rc=$?

    # Keep the log readable: drop the per-chunk download progress lines
    while IFS= read -r line; do
        [[ "$line" == Downloaded\ * ]] && continue
        [[ -n "$line" ]] && log "tailscale: $line"
    done <<< "$out"

    after=$("$TAILSCALE" version 2>/dev/null | head -n1)
    if [[ $rc -eq 0 ]]; then
        log "Finished OK (installed: ${after:-unknown})"
    else
        log "ERROR: tailscale update exited with code $rc (installed: ${after:-unknown})"
    fi
    trim_log
    return $rc
}

case "$1" in
update)
    do_update
    exit $?
    ;;
update_later)
    # postinst/postupgrade run while DSM still holds this package's
    # install/upgrade, and "tailscale update" installs another package.
    # Run it detached and after a short delay so the two don't overlap.
    # Always returns 0 immediately: a Tailscale problem must never fail
    # the Tailscale Updater install or upgrade itself.
    log "Scheduled: update will start in ${DELAY}s"
    if command -v setsid >/dev/null 2>&1; then
        setsid bash -c 'sleep "$1"; exec "$2" update' _ "$DELAY" "$0" >/dev/null 2>&1 </dev/null &
    else
        bash -c 'sleep "$1"; exec "$2" update' _ "$DELAY" "$0" >/dev/null 2>&1 </dev/null &
    fi
    exit 0
    ;;
selfheal)
    exit 0   # self_heal already ran above
    ;;
*)
    echo "Unknown action: $1" >&2
    exit 1
    ;;
esac
