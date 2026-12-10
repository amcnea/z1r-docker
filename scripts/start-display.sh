#!/usr/bin/env bash
# Display stack for the Z1R image. Owned by Lens.
# Sourced by entrypoint.sh: starts Xvfb + openbox + x11vnc + noVNC in the
# background, exports DISPLAY, and returns so the entrypoint can exec the app.

: "${DISPLAY_NUM:=0}"
: "${SCREEN_GEOMETRY:=1280x800x24}"
: "${VNC_PORT:=5900}"
: "${NOVNC_PORT:=6080}"
: "${NOVNC_WEB:=/usr/share/novnc}"

export DISPLAY=":${DISPLAY_NUM}"
x_sock="/tmp/.X11-unix/X${DISPLAY_NUM}"

# Clear a stale lock if the container was restarted.
rm -f "/tmp/.X${DISPLAY_NUM}-lock" "${x_sock}" 2>/dev/null || true

Xvfb "${DISPLAY}" -screen 0 "${SCREEN_GEOMETRY}" -nolisten tcp -ac >/tmp/xvfb.log 2>&1 &
for _ in $(seq 1 100); do
  [[ -S "${x_sock}" ]] && break
  sleep 0.1
done
if [[ ! -S "${x_sock}" ]]; then
  echo "ERROR: Xvfb did not start on ${DISPLAY}; see /tmp/xvfb.log" >&2
  cat /tmp/xvfb.log >&2 || true
  exit 1
fi

# Window manager so WinForms dialogs get focus and decorations.
openbox >/tmp/openbox.log 2>&1 &

if [[ "${VNC_EXPOSE:-0}" == "1" && -z "${VNC_PASSWORD:-}" ]]; then
  echo "ERROR: VNC_EXPOSE=1 requires VNC_PASSWORD to be set." >&2
  exit 1
fi

vnc_auth=(-nopw)
if [[ -n "${VNC_PASSWORD:-}" ]]; then
  mkdir -p "${HOME}/.vnc"
  x11vnc -storepasswd "${VNC_PASSWORD}" "${HOME}/.vnc/passwd" >/dev/null 2>&1
  vnc_auth=(-rfbauth "${HOME}/.vnc/passwd")
fi
# VNC stays on localhost inside the container unless VNC_EXPOSE=1.
vnc_listen=(-localhost)
[[ "${VNC_EXPOSE:-0}" == "1" ]] && vnc_listen=()
x11vnc -display "${DISPLAY}" -rfbport "${VNC_PORT}" "${vnc_listen[@]}" \
  -forever -shared -quiet "${vnc_auth[@]}" >/tmp/x11vnc.log 2>&1 &

websockify --web "${NOVNC_WEB}" "${NOVNC_PORT}" "localhost:${VNC_PORT}" >/tmp/novnc.log 2>&1 &

echo "Z1R GUI: open http://localhost:${NOVNC_PORT}/vnc.html?autoconnect=1&resize=scale"
