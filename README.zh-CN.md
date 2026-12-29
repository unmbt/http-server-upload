<div align="center">

# 📤 http-server-upload

**拖入文件，即刻上传 —— 零配置、零运行时依赖。**
*基于 [MoonBit](https://www.moonbitlang.com) 打造的轻量命令行 HTTP 文件上传服务器，同时支持 **Native 原生二进制** 与 **Wasm (`moonx`)**。*

<br/>

[![Build Status](https://img.shields.io/github/actions/workflow/status/unmbt/http-server-upload/ci.yml?style=flat-square)](https://github.com/unmbt/http-server-upload/actions)
[![Release](https://img.shields.io/github/v/release/unmbt/http-server-upload?style=flat-square)](https://github.com/unmbt/http-server-upload/releases)
[![License](https://img.shields.io/github/license/unmbt/http-server-upload?style=flat-square)](LICENSE)
![MoonBit](https://img.shields.io/badge/MoonBit-native%20%7C%20wasm-3B82F6?style=flat-square)
![Platform](https://img.shields.io/badge/platform-Windows%20%7C%20Linux%20%7C%20macOS-2EA44F?style=flat-square)
[![Inspired by](https://img.shields.io/badge/inspired%20by-http--server--upload-F59E0B?style=flat-square)](https://github.com/crycode-de/http-server-upload)

[English](README.md) · **简体中文**

</div>

---

## 简介

想在局域网里快速把手机、另一台电脑或容器里的文件传到本机，又不想折腾 SSH、Samba 或安装 Node.js？
**http-server-upload** 是 [`crycode-de/http-server-upload`](https://github.com/crycode-de/http-server-upload) 的 MoonBit 重构版本 —— 100% 兼容其命令行参数、环境变量、HTML 表单字段与 `curl` 上传协议，既可编译为无运行时依赖的跨平台原生单文件，也可直接通过 `moonx` 在 Wasm 环境下零安装运行。

基于 **`moonbitlang/core/async`** 与 **[`unmbt/cac`](https://github.com/unmbt/cac)** 构建。

## ✨ 核心特性

| | 特性 | 说明 |
|:-:|---|---|
| ⚡ | **Native & Wasm 双端支持** | 原生编译为无依赖机器码（Linux `epoll` / macOS `kqueue` / Windows `IOCP`），同时兼容 Wasm，支持 `moonx` 免安装直跑。 |
| 🌊 | **有界内存流式解析** | 使用滑动窗口将 `multipart/form-data` 直接流式落盘至临时 `.part` 文件，支持任意大文件与 `chunked` 管道上传，并在读取过程中实时拦截超限请求。 |
| 🛡️ | **纵深路径安全防护** | 同时过滤 POSIX `/` 与 Windows `\` 文件名路径前缀；在 `mkdir` 之前执行词法越界检查，落盘前再通过 `@fs.realpath` 阻断符号链接逃逸。 |
| 🔀 | **跨分区安全移动** | 当 `UPLOAD_TMP_DIR`（如 `/tmp` tmpfs 或不同盘符）与 `UPLOAD_DIR` 位于不同挂载点触发 `EXDEV` 时，自动降级为异步流式拷贝 + 清理临时文件。 |
| 🌐 | **端口自动递增 & 网卡枚举** | 双栈 `[::]` / `0.0.0.0` 监听，端口冲突时自动递增重试；Native 模式下自动列出所有活跃的 IPv4 / IPv6 局域网访问地址。 |
| 🔐 | **Token 鉴权 & 自定义首页** | 支持 `--token` 上传口令校验，并可通过 `--index-file` 替换默认上传页面。 |

## 📦 安装与运行

### 使用 `moonx` 免安装直接运行（Wasm）

```bash
moonx unmbt/http-server-upload/cmd/http-server-upload
moonx unmbt/http-server-upload/cmd/http-server-upload -- --port 8080 --enable-folder-creation ./uploads
```

### 通过 MoonBit 包管理器安装（Native）

```bash
moon install unmbt/http-server-upload/cmd/http-server-upload
http-server-upload -V
```

`moon install` 会将可执行文件安装到 `~/.moon/bin`，请确保该目录已加入 `PATH`。

### 一键下载预编译原生二进制

从 GitHub Releases 自动下载对应系统（Linux / macOS / Windows）的预编译可执行文件：

**Linux & macOS**

```bash
curl -fsSL https://raw.githubusercontent.com/unmbt/http-server-upload/master/scripts/install.sh | bash
```

**Windows (PowerShell)**

```powershell
irm https://raw.githubusercontent.com/unmbt/http-server-upload/master/scripts/install.ps1 | iex
```

> [!NOTE]
> 安装脚本会将二进制安装到 `~/.unmbt` 并自动加入 `PATH`。如需卸载，可传入 `--uninstall`（Linux/macOS）或 `-Uninstall`（Windows）。

## 🚀 快速上手

在任意目录下直接启动（默认监听 `8080` 端口，上传到当前目录）：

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

在浏览器打开任一地址即可使用内置表单上传，也可以用 `curl` 直接上传：

```bash
# 单文件上传
curl -F "uploads=@photo.png" http://localhost:8080/upload

# 带子目录与 Token 鉴权的多文件上传
curl \
  -F "uploads=@report.pdf" \
  -F "uploads=@archive.tar.gz" \
  -F "path=team/2026" \
  -F "token=my-secret" \
  http://localhost:8080/upload

# 从标准输入管道流式上传（需声明 filename 与 type）
cat backup.sql \
  | curl -F "uploads=@-;filename=backup.sql;type=application/octet-stream" \
  http://localhost:8080/upload
```

### 常用场景

```bash
# 指定端口 9000、目标目录 ./uploads，并允许自动创建子目录
http-server-upload -p 9000 --enable-folder-creation ./uploads

# 启用 Token 校验并将单次上传上限提高到 2 GiB
http-server-upload --token my-secret --max-file-size 2048 ./uploads

# 指定独立的临时暂存目录（跨分区也能安全移动）
http-server-upload --upload-dir /mnt/storage --upload-tmp-dir /tmp/uploads

# 使用自定义 HTML 页面作为上传首页
http-server-upload --index-file ./custom-upload.html
```

## 🧰 命令行参数与环境变量

配置优先级严格遵循：**命令行参数 > 位置参数 `[uploadRootPath]` > 环境变量 > 默认值**。

| CLI 参数 | 环境变量 | 说明 | 默认值 |
| :--- | :--- | :--- | :--- |
| `[uploadRootPath]` | - | 位置参数：上传目标根目录 | 当前工作目录 |
| `-p, --port <port>` | `PORT` | 监听端口（`1..65535`） | `8080` |
| `--dir, --upload-dir <dir>` | `UPLOAD_DIR` | 上传根目录（优先级高于 `[uploadRootPath]`） | `[uploadRootPath]` 或当前目录 |
| `--tmp-dir, --upload-tmp-dir <dir>` | `UPLOAD_TMP_DIR` | 流式上传 `.part` 临时暂存目录 | 跟随上传根目录 |
| `--max-size, --max-file-size <mb>` | `MAX_FILE_SIZE` | 单次请求最大允许上传体积（MiB） | `200` |
| `--token <token>` | `TOKEN` | 上传鉴权口令（设置后默认页面自动渲染输入框） | 未启用 |
| `--path-regexp <regexp>` | `PATH_REGEXP` | 子目录 `path` 表单字段的校验正则 | `^[a-zA-Z0-9/_-]*$` |
| `--disable-auto-port` | `DISABLE_AUTO_PORT` | 端口被占用时禁用自动递增重试 | `false` |
| `--enable-folder-creation` | `ENABLE_FOLDER_CREATION` | 目标子目录不存在时自动递归创建 | `false` |
| `--index-file <file>` | `INDEX_FILE` | 自定义首页 HTML 文件路径 | 内置 HTML5 表单 |
| `-h, --help` | - | 显示帮助信息 | - |
| `-V, --version` | - | 输出裸版本号 | - |

> [!TIP]
> 布尔选项同样支持 `--no-disable-auto-port` 与 `--no-enable-folder-creation`，便于在命令行覆盖已设置的环境变量。

## 🏗️ 项目结构

```text
http-server-upload/
├─ cmd/http-server-upload/   CLI 可执行入口（同时支持 native 与 wasm）
├─ config.mbt                基于 unmbt/cac 的命令行解析、环境变量合并与校验
├─ server.mbt                异步 HTTP 服务、路由、Token 鉴权与跨分区文件移动
├─ multipart.mbt             有界内存流式 multipart/form-data 解析器
├─ path_security.mbt         跨平台词法路径解析、文件名净化与目录越界防护
├─ html_template.mbt         内置 HTML5 上传表单渲染
├─ time.mbt                  纯 MoonBit RFC 7231 UTC 时间戳格式化
├─ netif_native.mbt          Native 网卡地址枚举绑定（C FFI）
├─ netif_stub.c              Windows (GetAdaptersAddresses) & POSIX (getifaddrs) C Stub
├─ netif_wasm.mbt            Wasm 目标网络地址回退实现
├─ scripts/                  install.sh、install.ps1 与构建期版本生成脚本
└─ test/                     端到端 curl 集成测试脚本
```

## 🤝 本地开发与验证

```bash
moon update
moon check --target native --warn-list +73 --deny-warn
moon check --target wasm --warn-list +73 --deny-warn
moon test --target native
moon test --target wasm
moon build --target native --release
moon build --target wasm --release
```

## 📄 开源协议

[MIT](LICENSE) License © 2026 UnMoonBit

<div align="right"><a href="#-http-server-upload">↑ 回到顶部</a></div>
