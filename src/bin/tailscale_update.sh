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
#
# On DSM 6 it temporarily sets Package Center's Trust Level to "Any
# publisher" for the update and then restores the user's setting (see
# the comment above restore_trust).
#
# https://pkgs.tailscale.com/stable/#spks
# https://tailscale.com/docs/integrations/synology
# https://tailscale.com/changelog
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

# ---------------------------------------------------------------------
# DSM 6 only: Package Center's Trust Level.
#
# "tailscale update" installs Tailscale's spk with "synopkg install",
# which refuses it (error 290) unless Package Center's Trust Level is
# "Any publisher". The setting is pkg_source_trust_level in
# /etc/synoinfo.conf: 0 = Synology Inc., 1 = Synology Inc. and trusted
# publishers, 2 = Any publisher (confirmed on DSM 6.2.4 by changing it
# in Package Center > Settings and reading the key back).
#
# So on DSM 6, if the user's level is below 2, it is raised to 2 for
# the duration of the update and then put back. Tailscale itself checks
# the spk's signature ("Signature OK") before installing.
#
# The original level is saved to TRUST_STATE before the change. The
# state file exists only while the setting is changed, so an interrupted
# run (power cut, kill -9) is repaired by restore_trust at the start of
# the next run.
# DSM 7 is not touched: "tailscale update" works there without it.
# ---------------------------------------------------------------------
SYNOINFO="/etc/synoinfo.conf"
TRUST_KEY="pkg_source_trust_level"
TRUST_STATE="${VAR_DIR}/trust_level.orig"

get_trust() { /usr/syno/bin/synogetkeyvalue "$SYNOINFO" "$TRUST_KEY" 2>/dev/null; }
set_trust() { /usr/syno/bin/synosetkeyvalue "$SYNOINFO" "$TRUST_KEY" "$1" 2>/dev/null; }

restore_trust() {
    [[ $dsm -eq 6 ]] || return 0
    [[ -f "$TRUST_STATE" ]] || return 0
    local orig cur
    orig=$(cat "$TRUST_STATE" 2>/dev/null)
    if ! [[ "$orig" =~ ^[01]$ ]]; then
        log "WARNING: ignoring invalid saved trust level '$orig'"
        rm -f "$TRUST_STATE"
        return 1
    fi
    cur=$(get_trust)
    if [[ "$cur" == "2" ]]; then
        set_trust "$orig"
        cur=$(get_trust)
        if [[ "$cur" != "$orig" ]]; then
            # keep the state file so the next run tries again
            log "ERROR: could not restore Package Center trust level to $orig (it is '$cur')"
            return 1
        fi
        log "Restored Package Center trust level to $orig"
    else
        # The user changed it while we had it raised: don't overwrite their choice
        log "Package Center trust level is '$cur', not the 2 we set - leaving it alone"
    fi
    rm -f "$TRUST_STATE"
}

# ---------------------------------------------------------------------
# Only one update at a time. Without this, a second run (e.g. the user
# upgrades Tailscale Updater again while the first update is still
# downloading) would see the saved state, "repair" it, and put the Trust
# Level back in the middle of the first run's install.
# mkdir is atomic; a lock is stale if its pid is dead or it is >30 min old.
# ---------------------------------------------------------------------
LOCK_DIR="${VAR_DIR}/update.lock"

acquire_lock() {
    local pid age
    if mkdir "$LOCK_DIR" 2>/dev/null; then
        echo $$ > "$LOCK_DIR/pid"
        return 0
    fi
    pid=$(cat "$LOCK_DIR/pid" 2>/dev/null)
    age=$(( $(date +%s) - $(stat -c %Y "$LOCK_DIR" 2>/dev/null || echo 0) ))
    if [[ "$pid" =~ ^[0-9]+$ ]] && kill -0 "$pid" 2>/dev/null && [[ $age -lt 1800 ]]; then
        return 1   # genuinely running
    fi
    log "Removing stale lock (pid '${pid}', ${age}s old)"
    rm -f "$LOCK_DIR/pid"
    rmdir "$LOCK_DIR" 2>/dev/null
    if mkdir "$LOCK_DIR" 2>/dev/null; then
        echo $$ > "$LOCK_DIR/pid"
        return 0
    fi
    return 1
}

release_lock() {
    rm -f "$LOCK_DIR/pid"
    rmdir "$LOCK_DIR" 2>/dev/null
}

# If an earlier run was interrupted, put the Trust Level back - but only
# when no update is running right now.
repair_if_idle() {
    if acquire_lock; then
        restore_trust
        release_lock
    fi
}

# Sets TRUST_CHANGED=1 if the level had to be raised
raise_trust() {
    TRUST_CHANGED=0
    [[ $dsm -eq 6 ]] || return 0
    local cur
    cur=$(get_trust)
    if ! [[ "$cur" =~ ^[012]$ ]]; then
        log "Package Center trust level not readable ('$cur') - leaving it alone"
        return 0
    fi
    [[ "$cur" == "2" ]] && return 0

    if ! echo "$cur" > "$TRUST_STATE" 2>/dev/null; then
        log "ERROR: could not save trust level state - leaving it alone"
        return 0
    fi
    set_trust 2
    if [[ "$(get_trust)" != "2" ]]; then
        log "ERROR: could not raise Package Center trust level - update will probably fail"
        restore_trust
        return 0
    fi
    TRUST_CHANGED=1
    log "Raised Package Center trust level from $cur to 2 (Any publisher) for the update"
}

do_update() {
    if [[ ! -x "$TAILSCALE" ]]; then
        log "ERROR: $TAILSCALE not found - is Tailscale installed?"
        return 1
    fi

    local before after out rc
    before=$("$TAILSCALE" version 2>/dev/null | head -n1)
    log "Starting: tailscale update --yes (installed: ${before:-unknown})"

    raise_trust
    out=$("$TAILSCALE" update --yes 2>&1)
    rc=$?
    restore_trust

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
    if ! acquire_lock; then
        log "Another update is already running - not starting a second one"
        exit 0
    fi
    # However this run ends (finish, error, TERM/INT/HUP), put the Trust
    # Level back and release the lock. kill -9 and power cuts are covered
    # by the saved state file, repaired by the next run.
    trap 'restore_trust; release_lock' EXIT
    trap 'exit 1' INT TERM HUP
    restore_trust      # repair an interrupted earlier run first
    do_update
    exit $?
    ;;
update_later)
    # postinst/postupgrade run while DSM still holds this package's
    # install/upgrade, and "tailscale update" installs another package.
    # Run it detached and after a short delay so the two don't overlap.
    # Always returns 0 immediately: a Tailscale problem must never fail
    # the Tailscale Updater install or upgrade itself.
    repair_if_idle
    log "Scheduled: update will start in ${DELAY}s"
    if command -v setsid >/dev/null 2>&1; then
        setsid bash -c 'sleep "$1"; exec "$2" update' _ "$DELAY" "$0" >/dev/null 2>&1 </dev/null &
    else
        bash -c 'sleep "$1"; exec "$2" update' _ "$DELAY" "$0" >/dev/null 2>&1 </dev/null &
    fi
    exit 0
    ;;
selfheal)
    repair_if_idle   # (self_heal itself already ran above)
    exit 0
    ;;
*)
    echo "Unknown action: $1" >&2
    exit 1
    ;;
esac
