# ar0xmirror for Windows

This folder contains a native PowerShell version of **ar0xmirror**. It mirrors a
website with GNU Wget and does **not** require Bash, Git Bash, or WSL.

- `ar0xmirror.ps1` — the Windows implementation.
- `ar0xmirror.cmd` — a CMD launcher that uses PowerShell 7 (`pwsh`) when
  available, then falls back to Windows PowerShell (`powershell`).
- `README.md` — requirements, commands, and troubleshooting.

The Windows version uses a friendly text menu instead of the Bash full-screen
UI. The command-line options, saved settings, history, logs, reports, and
optional local preview are retained. Wget output is streamed live; the Bash
full-screen live-stat dashboard is not reproduced.

## Requirements

| Requirement | Details |
| --- | --- |
| Windows | Windows 10 or Windows 11 is recommended. |
| PowerShell | PowerShell 7.4 or newer is recommended. Windows PowerShell 5.1 is supported as a fallback. |
| GNU Wget | `wget.exe` must be installed and available on `PATH`. BusyBox Wget and other Wget implementations are not supported. |
| Python 3 | Optional. Python 3.7 or newer is used only for the interactive `s` local-preview action. |
| Execution policy | The CMD launcher uses `-ExecutionPolicy Bypass` for this local script. If running the PS1 directly, use the same option when your policy blocks scripts. |

GNU Wget with `--restrict-file-names=windows` support is recommended. It is
needed for reliable Windows output folders when a target URL includes a port.
The script checks Wget capabilities and adds optional flags only when the
installed version supports them.

### Install or locate the prerequisites

Install PowerShell 7 if it is not already installed. With winget, the usual
command is:

```bat
winget install --id Microsoft.PowerShell --source winget
```

Install GNU Wget from a trusted Windows distribution and add the folder that
contains `wget.exe` to your `PATH`. This repository does not bundle or download
a third-party Wget binary.

Verify both prerequisites from CMD:

```bat
where pwsh
wget --version
```

The Wget version should include `GNU Wget`. If only Windows PowerShell is
installed, `where powershell` should also succeed.

## Quick start

Run these commands from the repository root. If you are already inside the
`window` folder, use `.\ar0xmirror.cmd` instead of `window\ar0xmirror.cmd`.

### CMD launcher

```bat
window\ar0xmirror.cmd --help
window\ar0xmirror.cmd
window\ar0xmirror.cmd example.com
window\ar0xmirror.cmd example.com --yes
```

### PowerShell 7 directly

```powershell
pwsh -NoLogo -NoProfile -File .\window\ar0xmirror.ps1 --help
pwsh -NoLogo -NoProfile -File .\window\ar0xmirror.ps1 example.com --yes
```

### Windows PowerShell directly

```powershell
powershell -NoLogo -NoProfile -ExecutionPolicy Bypass -File .\window\ar0xmirror.ps1 --help
powershell -NoLogo -NoProfile -ExecutionPolicy Bypass -File .\window\ar0xmirror.ps1 example.com --yes
```

## All command-line usage

The CMD launcher and direct PS1 invocation accept the same options. Options
can appear before or after the site. Short options are case-sensitive: `-d`
means depth, while `-D` means additional domains.

| Option | Meaning |
| --- | --- |
| `-y`, `--yes` | Start immediately with saved settings and command-line overrides; no settings menu. |
| `-o DIR`, `--out DIR`, `--out=DIR` | Destination folder. The default is `%USERPROFILE%\Downloads`. |
| `-d N`, `--depth N`, `--depth=N` | Full-site crawl depth. `0` means unlimited. |
| `-w SEC`, `--wait SEC`, `--wait=SEC` | Randomized wait between requests, in seconds; decimals are allowed. |
| `-r RATE`, `--limit RATE`, `--limit=RATE` | Bandwidth limit, such as `500k` or `2m`. |
| `-u UA`, `--agent UA`, `--agent=UA` | User-agent preset: `chrome`, `firefox`, `safari`, `mobile`, `text`, or a custom value. |
| `-D LIST`, `--domains LIST`, `--domains=LIST` | Additional comma-separated domains for full-site mode, such as `cdn.example.com,fonts.example.com`. |
| `--page`, `--single` | Download one page and its required assets, including cross-domain assets. |
| `--ignore-robots` | Do not obey `robots.txt`. |
| `--plain` | Plain output for scripts, pipes, CI, and redirection. A site is required. |
| `--no-color` | Disable colours. The `NO_COLOR` environment variable also disables them. |
| `--history` | Print saved mirror history without starting a mirror. |
| `-h`, `--help` | Show command help. |
| `-v`, `--version` | Show the version. |
| `-- FLAGS...` | Pass all remaining arguments directly to Wget. |

### Common commands

```bat
rem Interactive menu
window\ar0xmirror.cmd

rem Prefill a site, then review settings
window\ar0xmirror.cmd example.com

rem Run immediately without menus
window\ar0xmirror.cmd example.com --yes
window\ar0xmirror.cmd example.com -y

rem Single page plus required assets
window\ar0xmirror.cmd example.com/pricing --page
window\ar0xmirror.cmd example.com/pricing --single

rem Plain output for a script or CI
window\ar0xmirror.cmd --plain example.com

rem History, version, and help
window\ar0xmirror.cmd --history
window\ar0xmirror.cmd --version
window\ar0xmirror.cmd --help
```

### Examples with Windows settings

```bat
rem Full-site mirror with a custom destination, wait, and rate limit
window\ar0xmirror.cmd example.com -y -o "%USERPROFILE%\Sites" -w 1 -r 2m

rem Limit a full-site crawl to three levels
window\ar0xmirror.cmd blog.example.com --depth 3

rem Allow additional CDN domains
window\ar0xmirror.cmd example.com -y -D cdn.example.com,fonts.example.com

rem Use a browser user-agent preset
window\ar0xmirror.cmd example.com -y -u chrome

rem Do not obey robots.txt
window\ar0xmirror.cmd example.com -y --ignore-robots

rem Pass an extra Wget flag
window\ar0xmirror.cmd example.com -y -- --no-check-certificate

rem Pass an extra flag with a quoted value
window\ar0xmirror.cmd example.com -y -- --user-agent "My Agent/1.0"
```

The same examples work in PowerShell. For example:

```powershell
pwsh -NoLogo -NoProfile -File .\window\ar0xmirror.ps1 example.com -y -o "$env:USERPROFILE\Sites" -w 1 -r 2m
pwsh -NoLogo -NoProfile -File .\window\ar0xmirror.ps1 example.com/pricing --page
pwsh -NoLogo -NoProfile -File .\window\ar0xmirror.ps1 --plain example.com
```

Use `~\Sites` or a full path such as `C:\Sites` for a destination. Quote paths
that contain spaces. In CMD, use `%USERPROFILE%`; in PowerShell, use
`$env:USERPROFILE`.

## Interactive menu

After entering or prefilling a site, the Windows version checks the URL and
shows the current settings. The keys are:

| Key | Action |
| --- | --- |
| `Enter` | Start the mirror with the displayed settings. |
| `f` | Change the destination folder. |
| `m` | Switch between full-site and single-page mode. |
| `l` | Set crawl depth; `0` means unlimited. |
| `w` | Set the randomized wait in seconds; `0` disables it. |
| `r` | Set the bandwidth limit; an empty value turns it off. |
| `u` | Set a user-agent preset or custom user agent. |
| `c` | Set additional CDN domains. |
| `t` | Toggle `robots.txt` handling. |
| `x` | Edit extra Wget flags; quoted values are supported. |
| `z` | Reset settings to the defaults. |
| `b` | Choose another site. |
| `q` | Quit. |

Changed settings are saved when you choose to start. After a mirror, these
single-key actions are available:

| Key | Action |
| --- | --- |
| `o` | Open the downloaded folder or `index.html`. |
| `s` | Serve the mirror on `127.0.0.1` with Python 3; press any key to stop it. |
| `l` | Show the latest 15 log lines. |
| `m` | Mirror another site. |
| Any other key | Exit. |

## Output, settings, and logs

- Default mirrors are saved under `%USERPROFILE%\Downloads\<host>\`.
- A target with a port uses a Windows-safe host folder when Wget supports
  `--restrict-file-names=windows`, for example `example.com+8080` instead of
  `example.com:8080`.
- Settings: `%LOCALAPPDATA%\ar0xmirror\config`.
- History: `%LOCALAPPDATA%\ar0xmirror\history`.
- Logs: `%LOCALAPPDATA%\ar0xmirror\logs`; the ten newest logs are retained.
- `AR0X_PORT` sets the starting preview port (default `8000`). If it is busy,
  the next available port is tried.
- `NO_COLOR` disables colours.

A typical full-site Wget command is:

```bat
wget -mkEpnp -nv -P "%USERPROFILE%\Downloads" --tries=4 --timeout=30 --waitretry=3 --retry-connrefused --retry-on-http-error=429,503 --compression=auto --restrict-file-names=windows https://example.com
```

Single-page mode uses `-pkEHN` instead of `-mkEpnp`. The exact command used for
each run is written at the top of its log.

## Troubleshooting

### `wget` is not recognized or `GNU Wget required`

Install GNU Wget, add the folder containing `wget.exe` to `PATH`, and reopen
the terminal. Verify with `wget --version`. BusyBox Wget is not a substitute.

### PowerShell cannot run the script

Use the CMD launcher, or add `-ExecutionPolicy Bypass` when invoking the PS1
directly. The launcher already supplies this option.

### A URL with a port cannot be saved

Update GNU Wget so it supports `--restrict-file-names=windows`. The script
reports this clearly instead of creating an invalid Windows folder name.

### The destination cannot be written

Check that the folder exists on a writable drive and that you have permission
to write to it. Quote destinations containing spaces.

### The mirror is incomplete

Wget does not execute JavaScript, log in to private sessions, or bypass access
controls. A successful download does not guarantee a fully functional offline
copy. Pressing `Ctrl+C` keeps partial files; run the same mirror again to
resume and finish link conversion.

## Responsible use

Mirror only websites you are authorized to archive. Respect website terms,
copyright, robots policies, access controls, and applicable laws. Use sensible
wait intervals or rate limits to avoid overloading servers.
