#!/usr/bin/env bash
# Entrypoint for the Z1R Wine image. Owned by Barrel (Wine side).
set -euo pipefail

: "${WINEPREFIX:=/home/z1r/.wine}"
: "${Z1R_EXE:=C:\\Program Files\\Zelda Randomizer\\ZeldaRandomizer.exe}"
export WINEPREFIX

# Settings dir must exist and be writable (may be a fresh volume).
# Plain path on purpose: calling wine/winepath here would start a wineserver
# with no DISPLAY, and Z1R then fails with nodrv_CreateWindow (exit 6).
settings_dir="${WINEPREFIX}/drive_c/ProgramData/zeldaRandomizer33"
mkdir -p "${settings_dir}"
if [[ ! -w "${settings_dir}" ]]; then
  echo "ERROR: ${settings_dir} is not writable by uid $(id -u)." >&2
  echo "       Make the host settings folder writable by that uid, e.g." >&2
  echo "       sudo chown $(id -u):$(id -g) <host settings dir>, or rebuild with" >&2
  echo "       --build-arg Z1R_UID=\$(id -u) (Z1R_UID in .env for Compose)." >&2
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
