# syntax=docker/dockerfile:1
# Zelda Randomizer (Z1R, fcoughlin Windows app) under Wine.
# NOTE: No ROMs and no installer exe are stored in this repo or baked from it.
# The official installer is downloaded at build time from the author's Dropbox
# and verified by SHA256; the user mounts their own legally obtained ROM at runtime.

FROM debian:trixie-slim@sha256:8aa5a7bf5a1955bddbe7d74fcdd0b91ab30e74362a8b73af672b0481b35b44a0

ARG WINE_VERSION=11.0.0.0~trixie-1
ARG WINETRICKS_VERSION=20260125
# Default: 3.6.6 (what the app's own update feed points to).
# Fallback 3.5.23: --build-arg Z1R_URL='https://www.dropbox.com/s/iit6cuwdgfxr4oh/ZeldaRandomizer35.exe?raw=1' \
#                  --build-arg Z1R_SHA256=1d7ce16bcb6f87fbe92ed6b8007e7281abc4feb7e1125030d46e35e284c3c4b7
ARG Z1R_URL="https://www.dropbox.com/scl/fi/meh9effim82hfk0mzbyw5/ZeldaRandomizer36.exe?rlkey=pyjzeq0ec6osjot24eovaqtou&st=oytgc6d7&raw=1"
ARG Z1R_SHA256=5e740841624e8756e1b0007236597c37fe96801b4c714959c9a1fe0277a2ac84
ARG Z1R_UID=1000

ENV DEBIAN_FRONTEND=noninteractive \
    LANG=C.UTF-8

SHELL ["/bin/bash", "-o", "pipefail", "-c"]

# --- System packages + WineHQ stable (pinned) -------------------------------
# hadolint ignore=DL3008,DL3015
RUN dpkg --add-architecture i386 \
 && apt-get update \
 && apt-get install -y --no-install-recommends \
      ca-certificates curl gnupg cabextract unzip p7zip-full innoextract \
      xvfb xauth procps \
 && mkdir -p /etc/apt/keyrings \
 && curl -fsSL https://dl.winehq.org/wine-builds/winehq.key \
      | gpg --dearmor -o /etc/apt/keyrings/winehq-archive.key \
 && curl -fsSL -o /etc/apt/sources.list.d/winehq-trixie.sources \
      https://dl.winehq.org/wine-builds/debian/dists/trixie/winehq-trixie.sources \
# WineHQ's own install docs use --install-recommends for winehq-stable.
 && apt-get update \
 && apt-get install -y --install-recommends \
      "winehq-stable=${WINE_VERSION}" \
      "wine-stable=${WINE_VERSION}" \
      "wine-stable-amd64=${WINE_VERSION}" \
      "wine-stable-i386=${WINE_VERSION}" \
 && rm -rf /var/lib/apt/lists/*

# --- winetricks (pinned release) ---------------------------------------------
RUN curl -fsSL -o /usr/local/bin/winetricks \
      "https://raw.githubusercontent.com/Winetricks/winetricks/${WINETRICKS_VERSION}/src/winetricks" \
 && chmod 0755 /usr/local/bin/winetricks

# --- Non-root user -----------------------------------------------------------
RUN useradd -l -m -u "${Z1R_UID}" -s /bin/bash z1r \
 && mkdir -p /roms && chown z1r:z1r /roms

USER z1r
WORKDIR /home/z1r
ENV HOME=/home/z1r \
    WINEPREFIX=/home/z1r/.wine \
    WINEARCH=win32 \
    WINEDEBUG=-all \
    WINEDLLOVERRIDES="mscoree,mshtml="

# --- Wine prefix + runtimes --------------------------------------------------
# win32 prefix: the app is a 32-bit .NET 4.7.2 / C++/CLI WinForms exe.
# Winetricks needs an X display, hence xvfb-run. wine-mono/gecko are suppressed
# via WINEDLLOVERRIDES because real MS .NET is installed by winetricks.
RUN xvfb-run -a wineboot --init \
 && wineserver -w \
 && xvfb-run -a winetricks -q --unattended dotnet472 \
 && wineserver -w \
 && xvfb-run -a winetricks -q --unattended vcrun2022 corefonts \
 && wineserver -w \
 && rm -rf /home/z1r/.cache/winetricks

# --- App files (innoextract instead of running the Inno installer) ----------
# The installer would also launch its bundled vc_redist.x86 (no silent flags,
# shows its own window). vcrun2022 above already provides MSVCP140/VCRUNTIME140,
# so we extract only {app} files. The exe is deleted in the same layer.
RUN set -eux; \
    tmp="$(mktemp -d)"; \
    curl -fsSL --retry 3 -o "${tmp}/z1r-setup.exe" "${Z1R_URL}"; \
    echo "${Z1R_SHA256}  ${tmp}/z1r-setup.exe" | sha256sum -c -; \
    innoextract -s -d "${tmp}/x" "${tmp}/z1r-setup.exe"; \
    dest="$(winepath -u 'C:\Program Files\Zelda Randomizer')"; \
    mkdir -p "${dest}"; \
    cp -a "${tmp}/x/app/." "${dest}/"; \
    test -f "${dest}/ZeldaRandomizer.exe"; \
    rm -rf "${tmp}"

# --- App settings dir + disable WinSparkle auto-update ----------------------
# Settings: C:\ProgramData\zeldaRandomizer33\ must be writable by z1r.
# WinSparkle: app calls win_sparkle_set_app_details("FCoughlin","Zelda Randomizer",...)
# so its config lives at HKCU\Software\FCoughlin\Zelda Randomizer\WinSparkle.
COPY --chown=z1r:z1r scripts/disable-winsparkle.reg /home/z1r/disable-winsparkle.reg
RUN mkdir -p "$(winepath -u 'C:\ProgramData\zeldaRandomizer33')" \
 && wine regedit /S /home/z1r/disable-winsparkle.reg \
 && wineserver -w \
 && rm /home/z1r/disable-winsparkle.reg

# --- Display stack (Lens): Xvfb + openbox + x11vnc + noVNC on 6080 ----------
# Separate layer after the Wine layers so it doesn't invalidate their cache.
USER root
# hadolint ignore=DL3008
RUN apt-get update \
 && apt-get install -y --no-install-recommends \
      x11vnc novnc websockify openbox tini \
 && ln -sf vnc.html /usr/share/novnc/index.html \
 && rm -rf /var/lib/apt/lists/*
COPY --chown=root:root --chmod=0755 scripts/start-display.sh /usr/local/bin/start-display.sh
USER z1r
# Runtime: re-enable mscoree so the .NET 4.7.2 installed by winetricks loads.
# The "mscoree,mshtml=" override above is only for wineboot (skips wine-mono/gecko).
ENV WINEDLLOVERRIDES="mshtml=" \
    SCREEN_GEOMETRY=1280x800x24 \
    NOVNC_PORT=6080 \
    VNC_PORT=5900
EXPOSE 6080

COPY --chown=root:root --chmod=0755 scripts/entrypoint.sh /usr/local/bin/entrypoint.sh

# Exe path as a single env var (win32 prefix => no "(x86)" directory).
ENV Z1R_EXE="C:\\Program Files\\Zelda Randomizer\\ZeldaRandomizer.exe"

VOLUME ["/roms"]
# Entrypoint starts as root only to remap z1r to PUID/PGID and chown the two
# mounts, then drops to z1r with setpriv before Wine or the display start.
# hadolint ignore=DL3002
USER root
# tini is PID 1: it reaps the Xvfb/x11vnc/websockify children and forwards signals.
ENTRYPOINT ["/usr/bin/tini", "--", "/usr/local/bin/entrypoint.sh"]
