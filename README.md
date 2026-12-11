# z1r-docker

Run the Windows **Zelda Randomizer (Z1R)** by fcoughlin
(<https://sites.google.com/site/zeldarandomizer/>) under Wine in Docker.

> **No ROMs, no installer in this repo.** The official installer is downloaded
> at build time from the author's Dropbox link and checked against a pinned
> SHA256. The author asks that the download not be redistributed, so don't push
> built images to a public registry. You supply your own legally obtained ROM
> at runtime.

## What's in the image

| Piece | Version / choice |
|---|---|
| Base | `debian:trixie-slim@sha256:8aa5a7bf…44a0` |
| Wine | WineHQ stable `11.0.0.0~trixie-1` (classic build, i386 + amd64) |
| Prefix | `WINEARCH=win32`, `WINEPREFIX=/home/z1r/.wine`, user `z1r` (uid 1000) |
| Runtimes | winetricks `20260125`: `dotnet472`, `vcrun2022`, `corefonts` |
| App | Z1R **3.6.6** (default), files unpacked with `innoextract` |
| Exe | `Z1R_EXE=C:\Program Files\Zelda Randomizer\ZeldaRandomizer.exe` |

**Why innoextract and not the installer?** The Inno installer also launches its
bundled `vc_redist.x86` (14.38) without silent flags, and that opens its own
window and can stall a headless build. `vcrun2022` from winetricks provides the
same MSVCP140/VCRUNTIME140/UCRT DLLs, so we only unpack the installer's `{app}`
files (`ZeldaRandomizer.exe`, `WinSparkle.dll`, `OldManSprite.ico`).

**Why win32 and not `Program Files (x86)`?** The app is 32-bit .NET 4.7.2 +
C++/CLI, and a win32 prefix is the most reliable target for winetricks .NET.
A win32 prefix has no `(x86)` folder, so the app lives in `C:\Program Files\…`.

## Build

```bash
docker build -t z1r .
```

Fallback to the version the website links (3.5.23):

```bash
docker build -t z1r:3.5.23 \
  --build-arg Z1R_URL='https://www.dropbox.com/s/iit6cuwdgfxr4oh/ZeldaRandomizer35.exe?raw=1' \
  --build-arg Z1R_SHA256=1d7ce16bcb6f87fbe92ed6b8007e7281abc4feb7e1125030d46e35e284c3c4b7 .
```

Other build args: `WINE_VERSION`, `WINETRICKS_VERSION`, `Z1R_UID`.

## Run

Put your ROM in `./roms` and make the folder writable by uid 1000 (Z1R writes
the randomized ROM **next to the input ROM**):

```bash
mkdir -p roms && sudo chown 1000:1000 roms
docker volume create z1r-settings

docker run --rm -it \
  -p 127.0.0.1:6080:6080 \
  -v "$PWD/roms:/roms" \
  -v z1r-settings:/home/z1r/.wine/drive_c/ProgramData/zeldaRandomizer33 \
  --add-host www.dropbox.com:0.0.0.0 \
  z1r
```

Then open <http://localhost:6080/vnc.html?autoconnect=1&resize=scale> in your browser.

- **ROM inside Wine:** Wine maps `Z:` to `/`, so browse to `Z:\roms\` in the
  app's file picker. The container starts in `/roms`.
- **Settings:** Z1R saves `randomizerSettingsBeta36.txt` to
  `C:\ProgramData\zeldaRandomizer33\`. That folder is created and owned by `z1r`
  in the image. Mount a named volume there (as above) to keep settings across
  runs. A bind mount works too if uid 1000 owns it.
- **Display (browser, default):** the container starts a virtual X display
  (Xvfb + openbox), x11vnc, and noVNC on port 6080. Keep the
  `127.0.0.1:` bind: noVNC has no password unless you pass
  `-e VNC_PASSWORD=...`. Change the screen size with
  `-e SCREEN_GEOMETRY=1600x900x24`. The image runs `tini` as PID 1, so no `--init` is needed.
- **Crashes:** if Z1R hits an unhandled error, Wine shows a "Program Error" /
  Wine Debugger window on the noVNC screen. Close it, then restart the
  container. A bad or non-NES file is the usual cause.
- **Raw VNC (optional):** add `-e VNC_EXPOSE=1 -e VNC_PASSWORD=... -p 127.0.0.1:5900:5900` (it refuses to start without a password) and
  point a desktop VNC viewer at `localhost:5900`.
- **Host X display instead:** `-e DISPLAY -v /tmp/.X11-unix:/tmp/.X11-unix`
  skips noVNC (it only starts when `DISPLAY` is unset), as does `-e Z1R_NOVNC=0`.
- **Shell:** `docker run --rm -it z1r bash` runs a command instead of the app
  (the noVNC display still starts first).

## Run with Docker Compose

```sh
cp .env.example .env          # edit paths/ports if you like
mkdir -p roms settings        # create them yourself so Docker doesn't make them root-owned
docker compose up --build
```

Then open <http://localhost:6080/vnc.html?autoconnect=1&resize=scale> (or your
`NOVNC_PORT`). Put your own ROM in `roms/`; it shows up as `Z:\roms\` in the app.

The host folders must be writable by UID 1000, the `z1r` user in the image. If
your host UID is different, set `Z1R_UID=$(id -u)` in `.env` and rebuild, or
`sudo chown 1000:1000 roms settings`. The container stops with a clear error if
the settings folder isn't writable. The Dropbox host is blocked, the same as in
the plain `docker run` example.

Everyday commands (run from the repo folder):

```sh
docker compose up -d --build   # build if needed and start in the background
docker compose logs -f         # follow the container's output
docker compose stop            # stop; `docker compose start` resumes it
docker compose down            # stop and remove the container (your roms/settings stay)
docker compose up -d --build --force-recreate   # rebuild after changing .env or pulling updates
```

### Using a newer randomizer version

By default the image builds the pinned 3.6.6 installer. To build a different
version, set both of these in `.env` and rebuild:

```sh
Z1R_URL=https://...direct download link to the new installer...
Z1R_SHA256=...checksum of that file...
```

Get the checksum by downloading the installer once and running
`sha256sum <file>`. For Dropbox links, make sure the URL ends in `raw=1` so it
downloads the file instead of the preview page. Set both together: the build
stops if the file doesn't match the checksum. Leave them unset to go back to
3.6.6. A new version may save its settings under a different file name, so
earlier settings might not carry over.

## Troubleshooting

**Works only with `--privileged` (older hosts such as Ubuntu 20.04).** The
image is Debian trixie, whose glibc tries the `clone3` syscall first. Docker
20.10.9 and older use a seccomp profile that answers `clone3` with EPERM
instead of ENOSYS, so creating threads fails: `pthread_create failed:
Operation not permitted`, "can't create thread", or, for this image, the
container exiting 1 right after start with only `wine: could not exec
wineserver` in `docker logs`. This was fixed in Docker 20.10.10 ([moby#42681](https://github.com/moby/moby/pull/42681)).
Ubuntu backported the fix to focal's `docker.io` as `20.10.7-0ubuntu5~20.04.1`.

1. **Upgrade first.** Update Docker and the host's `libseccomp2`. Newer
   syscalls such as `fchmodat2` need libseccomp 2.5.5 or later. Check your
   versions with `docker version` and `dpkg -l libseccomp2`.
2. **Fallback:** `--security-opt seccomp=unconfined` (or uncomment
   `security_opt` in `docker-compose.yml`). This only turns off syscall
   filtering. It's also a quick test: if it works with this flag, seccomp is
   the cause.
3. **Avoid `--privileged`.** It gives the container full access to host
   devices and kernel capabilities, which this app never needs.

`--security-opt` applies to `docker run` and Compose, not to `docker build`, so
on an old engine the build itself can fail the same way. Upgrading is the real fix.

## Auto-update (WinSparkle) is disabled

The app calls `win_sparkle_set_app_details("FCoughlin", "Zelda Randomizer", …)`,
so WinSparkle stores its settings at
`HKCU\Software\FCoughlin\Zelda Randomizer\WinSparkle`. The image sets
`CheckForUpdates="0"` there and pushes `LastCheckTime` far into the future
(`scripts/disable-winsparkle.reg`). The app can still call
`win_sparkle_check_update_without_ui` itself, so as a backup you can block the
appcast host at run time with `--add-host www.dropbox.com:0.0.0.0` or run with
`--network none`, since the randomizer works offline.
