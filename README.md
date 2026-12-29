<div align="center">

# 📤 http-server-upload

**Drop a file, grab a URL — zero config, zero runtime.**
*A fast, single-binary command-line HTTP file upload server written in [MoonBit](https://www.moonbitlang.com), supporting both **Native** and **Wasm (`moonx`)**.*

<br/>

[![Build Status](https://img.shields.io/github/actions/workflow/status/unmbt/http-server-upload/ci.yml?style=flat-square)](https://github.com/unmbt/http-server-upload/actions)
[![Release](https://img.shields.io/github/v/release/unmbt/http-server-upload?style=flat-square)](https://github.com/unmbt/http-server-upload/releases)
[![License](https://img.shields.io/github/license/unmbt/http-server-upload?style=flat-square)](LICENSE)
![MoonBit](https://img.shields.io/badge/MoonBit-native%20%7C%20wasm-3B82F6?style=flat-square)
![Platform](https://img.shields.io/badge/platform-Windows%20%7C%20Linux%20%7C%20macOS-2EA44F?style=flat-square)
[![Inspired by](https://img.shields.io/badge/inspired%20by-http--server--upload-F59E0B?style=flat-square)](https://github.com/crycode-de/http-server-upload)

**English** · [简体中文](README.zh-CN.md)

</div>

---

## Why http-server-upload

Need to quickly send files from a phone, another laptop, or a remote container over LAN without configuring SSH, Samba, or Node.js?
**http-server-upload** is a drop-in MoonBit reimplementation of [`crycode-de/http-server-upload`](https://github.com/crycode-de/http-server-upload) — 100% compatible with its CLI flags, environment variables, HTML upload form, and `curl` protocol, while shipping as a tiny standalone Native binary **and** running zero-install via `moonx` on Wasm.

Built on **`moonbitlang/core/async`** and **[`unmbt/cac`](https://github.com/unmbt/cac)**.

## ✨ Features

| | Feature | What it means |
|:-:|---|---|
| ⚡ | **Native & Wasm (`moonx`)** | Compiles to a dependency-free Native binary (`epoll` / `kqueue` / `IOCP`) **and** runs directly on Wasm via `moonx` without installing. |
| 🌊 | **Bounded-memory streaming** | Streams `multipart/form-data` uploads straight to temporary `.part` files with a rolling window, supporting arbitrarily large files and `chunked` pipes while enforcing `--max-file-size` on the fly. |
| 🛡️ | **Defense-in-depth path security** | Strips both POSIX `/` and Windows `\` path prefixes from filenames, checks lexical jail bounds *before* `mkdir`, and resolves symlinks via `@fs.realpath` to defeat symlink escapes. |
| 🔀 | **Cross-device safe moves** | Automatically falls back to async streaming copy + unlink when `UPLOAD_TMP_DIR` and `UPLOAD_DIR` live on different mounts (`EXDEV`). |
| 🌐 | **Auto port & LAN discovery** | Dual-stack `[::]` / `0.0.0.0` binding with automatic port increment when busy; prints all active IPv4 & IPv6 LAN URLs on Native. |
| 🔐 | **Optional token & custom UI** | Protect uploads with `--token` and optionally serve your own HTML upload page with `--index-file`. |

## 📦 Installation

### Run Instantly via `moonx` (No Install Required)

```bash
moonx unmbt/http-server-upload/cmd/http-server-upload
moonx unmbt/http-server-upload/cmd/http-server-upload -- --port 8080 --enable-folder-creation ./uploads
```

### Via MoonBit (`moon install`)

```bash
moon install unmbt/http-server-upload/cmd/http-server-upload
http-server-upload -V
```

`moon install` places the native executable in `~/.moon/bin`. Make sure that directory is in your `PATH`.

### Prebuilt Native Binaries

Download the latest precompiled binary from GitHub Releases (Linux, macOS, Windows):

**Linux & macOS**

```bash
curl -fsSL https://raw.githubusercontent.com/unmbt/http-server-upload/master/scripts/install.sh | bash
```

**Windows (PowerShell)**

```powershell
irm https://raw.githubusercontent.com/unmbt/http-server-upload/master/scripts/install.ps1 | iex
```

> [!NOTE]
> The scripts install the binary into `~/.unmbt` and add it to your `PATH`. Pass `--uninstall` (Linux/macOS) or `-Uninstall` (Windows) to remove it.

## 🚀 Quick Start

Start a server in the current directory on port `8080`:

```bash
http-server-upload
```

```text
HTTP Server Upload
Upload target dir is /path/to/current/dir
  http://127.0.0.1:8080/
  http://192.168.1.42:8080/
Hit CTRL-C to stop the server
```

Open any printed URL in your browser to upload files through the built-in HTML5 form, or upload directly from the command line with `curl`:

```bash
# Upload a single file
curl -F "uploads=@photo.png" http://localhost:8080/upload

# Upload multiple files into a subfolder with token auth
curl \
  -F "uploads=@report.pdf" \
  -F "uploads=@archive.tar.gz" \
  -F "path=team/2026" \
  -F "token=my-secret" \
  http://localhost:8080/upload

# Stream from stdin (filename and type must be provided)
cat backup.sql \
  | curl -F "uploads=@-;filename=backup.sql;type=application/octet-stream" \
  http://localhost:8080/upload
```

### Common Recipes

```bash
# Serve on port 9000, upload into ./uploads, auto-create subfolders
http-server-upload -p 9000 --enable-folder-creation ./uploads

# Require a token and raise the upload limit to 2 GiB
http-server-upload --token my-secret --max-file-size 2048 ./uploads

# Use a separate temp directory (e.g. fast NVMe or /tmp)
http-server-upload --upload-dir /mnt/storage --upload-tmp-dir /tmp/uploads

# Serve a custom HTML upload page
http-server-upload --index-file ./custom-upload.html
```

## 🧰 CLI & Environment Reference

Configuration precedence is strictly: **CLI flags > positional `[uploadRootPath]` > Environment variables > Defaults**.

| CLI Flag | Environment Variable | Description | Default |
| :--- | :--- | :--- | :--- |
| `[uploadRootPath]` | - | Positional upload destination directory | Current working directory |
| `-p, --port <port>` | `PORT` | Port to listen on (`1..65535`) | `8080` |
| `--dir, --upload-dir <dir>` | `UPLOAD_DIR` | Upload destination directory (overrides `[uploadRootPath]`) | `[uploadRootPath]` or cwd |
| `--tmp-dir, --upload-tmp-dir <dir>` | `UPLOAD_TMP_DIR` | Temp directory for streaming `.part` files | Same as upload dir |
| `--max-size, --max-file-size <mb>` | `MAX_FILE_SIZE` | Maximum total upload size per request in MiB | `200` |
| `--token <token>` | `TOKEN` | Optional upload authentication token | Disabled |
| `--path-regexp <regexp>` | `PATH_REGEXP` | Regular expression allowed for the `path` form field | `^[a-zA-Z0-9/_-]*$` |
| `--disable-auto-port` | `DISABLE_AUTO_PORT` | Fail instead of incrementing port when already in use | `false` |
| `--enable-folder-creation` | `ENABLE_FOLDER_CREATION` | Recursively create missing target subfolders on upload | `false` |
| `--index-file <file>` | `INDEX_FILE` | Serve a custom HTML file as the upload page | Built-in HTML5 form |
| `-h, --help` | - | Display help message | - |
| `-V, --version` | - | Print bare version number | - |

> [!TIP]
> Boolean flags also accept `--no-disable-auto-port` and `--no-enable-folder-creation` to override environment variables from the command line.

## 🏗️ Architecture

```text
http-server-upload/
├─ cmd/http-server-upload/   CLI entry point (native + wasm)
├─ config.mbt                unmbt/cac CLI parser, env merging & validation
├─ server.mbt                async HTTP server, routing, auth & safe file moves
├─ multipart.mbt             bounded-memory streaming multipart/form-data parser
├─ path_security.mbt         cross-platform lexical path resolution & jail checks
├─ html_template.mbt         built-in HTML5 upload page generator
├─ time.mbt                  pure MoonBit RFC 7231 UTC timestamp formatter
├─ netif_native.mbt          Native OS network interface URL enumeration (C FFI)
├─ netif_stub.c              Windows (GetAdaptersAddresses) & POSIX (getifaddrs) stub
├─ netif_wasm.mbt            Wasm fallback network URL provider
├─ scripts/                  install.sh, install.ps1 & version generator
└─ test/                     end-to-end curl integration test script
```

## 🤝 Development

```bash
moon update
moon check --target native --warn-list +73 --deny-warn
moon check --target wasm --warn-list +73 --deny-warn
moon test --target native
moon test --target wasm
moon build --target native --release
moon build --target wasm --release
```

## 📄 License

[MIT](LICENSE) License © 2026 UnMoonBit

<div align="right"><a href="#-http-server-upload">↑ Back to top</a></div>
