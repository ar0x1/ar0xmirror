<div align="center">

<img src="./assets/banner.svg" alt="AR0X MIRROR" width="100%">

<br>

[![Shell: Bash](https://img.shields.io/badge/shell-Bash-0A0E14?style=flat-square&logo=gnubash&logoColor=2EE6C5)](https://www.gnu.org/software/bash/)
[![Powered by Wget](https://img.shields.io/badge/powered%20by-GNU%20Wget-0A0E14?style=flat-square&labelColor=0A0E14&color=2EE6C5)](https://www.gnu.org/software/wget/)
[![Platform: Linux, macOS, and Windows](https://img.shields.io/badge/platform-Linux%20%26%20macOS%20%26%20Windows-0A0E14?style=flat-square&logo=linux&logoColor=2EE6C5)](https://www.kernel.org/)

**Mirror a website locally. Explore it offline.**

[Quick start](#-quick-start) · [Features](#-features) · [Usage](#-usage)

</div>

<img src="./assets/divider.svg" alt="" width="880">

## ◈ What is ar0xmirror?

`ar0xmirror` is a Bash terminal tool for mirroring websites with GNU Wget. It checks a target before downloading, resolves redirects, builds the Wget command from your settings, and reports what was saved. A native PowerShell version for Windows is included in [`window/`](window/README.md).

Choose between a full-site mirror and a single page with its required assets. Wget handles the actual downloads; ar0xmirror handles the workflow, progress, logs, and report.

## ✦ Features

- **Site preflight** — check HTTP status, content type, response time, and redirects before downloading.
- **Two mirror modes** — crawl a full site or save one page with its required assets, including cross-domain assets.
- **Crawl controls** — set depth, randomized request waits, bandwidth limits, user-agent presets, and additional domains.
- **Wget controls** — toggle `robots.txt` handling and pass extra Wget flags directly.
- **Resilient downloads** — retries, connection timeouts, retry delays, and supported 429/503 retry and compression options.
- **Live progress** — track files, downloaded size, current and peak speed, errors, and recently saved paths.
- **Completion report** — view file-type counts, broken links, elapsed time, disk usage, and file-count verification.
- **Local preview** — open the mirror or serve it on `127.0.0.1` from a temporary local HTTP server.
- **Saved workspace** — keep settings, mirror history, and per-run logs under `~/.config/ar0xmirror/`.
- **Flexible execution** — interactive terminal UI, plain-text output for pipes and CI, Linux/macOS support, and a native Windows PowerShell version in `window/`.

<img src="./assets/divider.svg" alt="" width="880">

## ⚡ Quick start

### Requirements

- Linux or macOS with Bash 4 or newer
- GNU Wget
- Standard command-line utilities (`awk`, `find`, `du`, and others)
- `curl` is optional; Wget is used for the site check when `curl` is unavailable
- Python 3 is optional and used for the local preview server
- Windows 10/11 users can use the native PowerShell version in [`window/`](window/README.md); it requires PowerShell and GNU Wget, not Bash or WSL

### Download and run

```bash
curl -fsSL https://raw.githubusercontent.com/ar0x1/ar0xmirror/main/ar0xmirror.txt -o ar0xmirror
chmod +x ar0xmirror
./ar0xmirror
```

If `curl` is unavailable, use `wget`:

```bash
wget -O ar0xmirror https://raw.githubusercontent.com/ar0x1/ar0xmirror/main/ar0xmirror.txt
chmod +x ar0xmirror
./ar0xmirror
```

### Clone the repository

```bash
git clone https://github.com/ar0x1/ar0xmirror.git
cd ar0xmirror
cp ar0xmirror.txt ar0xmirror
chmod +x ar0xmirror
./ar0xmirror
```

### Windows (PowerShell)

The Windows version is in [`window/`](window/README.md). It uses GNU Wget and
PowerShell directly, so Bash and WSL are not required.

```bat
window\ar0xmirror.cmd --help
window\ar0xmirror.cmd example.com --yes
```

Or run the script with PowerShell 7:

```powershell
pwsh -NoProfile -File .\window\ar0xmirror.ps1 example.com --yes
```

See the [Windows requirements and complete usage guide](window/README.md) for
prerequisites, every option, interactive keys, Windows paths, and troubleshooting.

### Install requirements

Debian / Ubuntu:

```bash
sudo apt update
sudo apt install wget
```

macOS (Homebrew):

```bash
brew install bash wget
```

<img src="./assets/divider.svg" alt="" width="880">

## ⌘ Usage

For Windows, use [`window/ar0xmirror.cmd`](window/ar0xmirror.cmd) or the
[PowerShell usage guide](window/README.md); the commands and options are listed
there in full.

### Interactive mode

```bash
./ar0xmirror
```

Enter a site, review the preflight check, and press `Enter` to start. The settings screen supports:

| Key | Setting |
| --- | --- |
| `f` | Destination folder |
| `m` | Switch full-site / single-page mode |
| `l` | Crawl depth (`0` means unlimited) |
| `w` | Wait between requests |
| `r` | Bandwidth limit |
| `u` | User agent (`chrome`, `firefox`, `safari`, `mobile`, `text`, or custom) |
| `c` | Additional domains for site mode |
| `t` | Toggle `robots.txt` handling |
| `x` | Extra Wget flags |
| `z` | Reset settings |
| `b` | Choose another site |
| `q` | Quit |

### Start with a site prefilled

```bash
./ar0xmirror example.com
```

### Run without the settings screen

```bash
./ar0xmirror example.com --yes
```

Short form:

```bash
./ar0xmirror example.com -y
```

This uses the saved settings and command-line overrides. Without saved settings, the built-in defaults are used.

### Single-page mode

```bash
./ar0xmirror example.com/pricing --page
```

`--single` is an alias for `--page`. This mode downloads the selected page and its required assets, including assets hosted on other domains.

### Common options

| Option | Description |
| --- | --- |
| `-o`, `--out DIR` | Destination folder (default: `~/Downloads`) |
| `-d`, `--depth N` | Full-site crawl depth (default: unlimited; `0` means unlimited) |
| `-w`, `--wait SEC` | Randomized wait between requests, in seconds |
| `-r`, `--limit RATE` | Bandwidth limit, such as `500k` or `2m` |
| `-u`, `--agent UA` | User-agent preset or custom user agent |
| `-D`, `--domains LIST` | Additional comma-separated domains for full-site mode |
| `--page`, `--single` | Single page plus required assets |
| `--ignore-robots` | Do not obey `robots.txt` |
| `--plain` | Use plain-text output |
| `--no-color` | Disable terminal colours (`NO_COLOR` is also respected) |
| `--history` | Print mirror history |
| `-h`, `--help` | Show help |
| `-v`, `--version` | Show version |
| `-- FLAGS...` | Pass additional flags directly to Wget |

### Examples

```bash
# Full-site mirror with custom destination, wait, and rate limit
./ar0xmirror example.com -y -o ~/sites -w 1 -r 2m

# Limit a full-site crawl to three levels
./ar0xmirror blog.example.com --depth 3

# Save one page and its assets
./ar0xmirror example.com/pricing --page

# Use plain output in a script or CI job
./ar0xmirror --plain example.com

# View previous mirrors
./ar0xmirror --history

# Pass an additional Wget flag
./ar0xmirror example.com -y -- --no-check-certificate
```

### After a mirror

In interactive mode, use the report actions:

- `o` — open the downloaded folder or `index.html` with the system opener.
- `s` — start a local preview server; press any key to stop it.
- `l` — view the latest run log.
- `m` — mirror another site.

The preview server binds to `127.0.0.1`. Its default port is `8000`; set `AR0X_PORT` to use another starting port.

<img src="./assets/terminal.svg" alt="Animated ar0xmirror terminal preview" width="100%">

<img src="./assets/divider.svg" alt="" width="880">

## ⚙ How it works

1. **Check the site** — probe the URL, inspect its response, and follow redirects. The final hostname is used for the output folder.
2. **Build the command** — apply the selected mode and crawl settings to the Wget arguments.
3. **Download** — run GNU Wget with retries, timeouts, and any supported retry/compression features.
4. **Verify and report** — inspect the log, count files, measure disk usage, classify file types, and list detected broken links.

The default full-site command uses this pattern:

```bash
wget -mkEpnp -nv -P ~/Downloads \
  --tries=4 --timeout=30 --waitretry=3 \
  --retry-connrefused https://example.com
```

The script also enables `--retry-on-http-error=429,503` and `--compression=auto` when the installed GNU Wget supports them. Single-page mode uses `-pkEHN` instead of the full-site mirror flags.

| Option | Purpose |
| --- | --- |
| `-m` | Mirror mode with recursive retrieval. |
| `-k` | Convert links so downloaded pages can link to local copies. |
| `-E` | Adjust extensions for files served with a content type that implies an extension. |
| `-p` | Download page requisites such as images and stylesheets. |
| `-np` | Do not ascend above the starting URL. |
| `-P` | Set the local destination directory. |
| `-l` | Limit crawl depth in full-site mode. |
| `-H -D` | Allow additional hosts/domains in full-site mode. |

The default output directory is `~/Downloads/<final-host>/`. Settings, history, and logs are stored in `~/.config/ar0xmirror/`. The ten newest run logs are retained.

`NO_COLOR` disables colours. `AR0X_ART=force` forces the full terminal banner in smaller terminal windows.

## 🛠 Troubleshooting

**`wget: command not found`**

Install GNU Wget with your operating system's package manager.

**`GNU Wget required`**

ar0xmirror requires GNU Wget. A BusyBox `wget` or a different Wget implementation may not provide the required options.

**`bash: ...` / unsupported Bash features**

Use Bash 4 or newer.

**`Permission denied`**

```bash
chmod +x ar0xmirror
```

**The mirror is incomplete**

Some sites rely on JavaScript rendering, login sessions, APIs, anti-bot protections, or resources that are unavailable to Wget. A successful download does not guarantee a fully functional offline copy.

**The mirror was interrupted**

Pressing `Ctrl+C` stops the active download and keeps the partial files. Run the same mirror again to resume; link conversion is completed when Wget finishes.

## 🔐 Responsible use

Mirror only websites you are authorized to archive. Respect website terms, copyright, robots policies, access controls, and applicable laws. Use sensible wait intervals or rate limits to avoid overloading servers.

## ◈ Author

Created by **ar0x** · [GitHub profile](https://github.com/ar0x1) · [Contact](mailto:killtoneizuku@gmail.com)

<div align="center">

<img src="./assets/divider.svg" alt="" width="880">

<sub>Built with Bash and GNU Wget.</sub>

</div>
