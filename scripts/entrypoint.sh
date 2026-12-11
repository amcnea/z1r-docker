#!/usr/bin/env bash
# Entrypoint for the Z1R Wine image. Owned by Barrel (Wine side).
set -euo pipefail

: "${WINEPREFIX:=/home/z1r/.wine}"
: "${Z1R_EXE:=C:\\Program Files\\Zelda Randomizer\\ZeldaRandomizer.exe}"
export WINEPREFIX
settings_dir="${WINEPREFIX}/drive_c/ProgramData/zeldaRandomizer33"

# ---- Root phase: remap z1r to PUID/PGID, fix mount ownership, drop privs ----
# The container starts as root only for this block; Wine, the display stack
# and the app always run as z1r (re-exec below via setpriv).
if [[ "$(id -u)" -eq 0 ]]; then
  PUID="${PUID:-$(id -u z1r)}"
  PGID="${PGID:-$(id -g z1r)}"
  if [[ "$(id -g z1r)" != "${PGID}" ]]; then
    groupmod -o -g "${PGID}" z1r
  fi
  if [[ "$(id -u z1r)" != "${PUID}" ]]; then
    usermod -o -u "${PUID}" -g "${PGID}" z1r
  fi
  # Wine refuses a prefix it doesn't own. The recursive chown is slow (.NET),
  # so only do it when the owner actually changed.
  if [[ "$(stat -c %u:%g /home/z1r)" != "${PUID}:${PGID}" \
        || "$(stat -c %u:%g "${WINEPREFIX}")" != "${PUID}:${PGID}" ]]; then
    echo "Remapping z1r to ${PUID}:${PGID} (one-time chown of the Wine prefix)..." >&2
    chown -R "${PUID}:${PGID}" /home/z1r
  fi
  # The two mounts: settings recursively (small), /roms top level only so we
  # don't rewrite ownership of the user's ROM files.
  mkdir -p "${settings_dir}" /roms
  chown -R "${PUID}:${PGID}" "${settings_dir}"
  chown "${PUID}:${PGID}" /roms
  exec setpriv --reuid="${PUID}" --regid="${PGID}" --init-groups \
    env HOME=/home/z1r USER=z1r "$0" "$@"
fi

# Settings dir must exist and be writable (may be a fresh volume).
# Plain path on purpose: calling wine/winepath here would start a wineserver
# with no DISPLAY, and Z1R then fails with nodrv_CreateWindow (exit 6).
mkdir -p "${settings_dir}"
if [[ ! -w "${settings_dir}" ]]; then
  echo "ERROR: ${settings_dir} is not writable by uid $(id -u)." >&2
  echo "       Make the host settings folder writable by that uid, e.g." >&2
  echo "       Run the container as root (the default) so the entrypoint can fix it," >&2
  echo "       or: sudo chown $(id -u):$(id -g) <host settings dir>." >&2
  exit 1
fi

if [[ ! -w /roms ]]; then
  echo "WARNING: /roms is not writable; Z1R writes the randomized ROM next to the input ROM." >&2
fi

# ===== BEGIN DISPLAY HOOK (Lens) ============================================
# Starts Xvfb + openbox + x11vnc + noVNC (port 6080) unless DISPLAY is already
# provided externally (e.g. -e DISPLAY + X11 socket mount) or Z1R_NOVNC=0.
if [[ -z "${DISPLAY:-}" && "${Z1R_NOVNC:-1}" != "0" ]]; then
  # shellcheck source=scripts/start-display.sh
  source /usr/local/bin/start-display.sh
fi
# ===== END DISPLAY HOOK (Lens) ==============================================

# Only the default app launch needs a display; an explicit command
# (e.g. `docker run ... bash`) may run headless.
if [[ $# -eq 0 && -z "${DISPLAY:-}" ]]; then
  echo "ERROR: DISPLAY is not set and no display server was started." >&2
  echo "       Pass -e DISPLAY and mount /tmp/.X11-unix, or use the noVNC build." >&2
  exit 1
fi

# Allow overriding the command (e.g. `docker run ... bash`).
if [[ $# -gt 0 ]]; then
  exec "$@"
fi

cd /roms
exec wine "${Z1R_EXE}"
