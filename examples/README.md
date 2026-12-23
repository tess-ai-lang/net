# Tess.Net 示例项目

基于 Tess.Net L2 插件（`plugin::tess_net`）的独立示例项目，拥有独立的 `tess.toml` 清单与单入口源码 `src/main.tess`（子命令切换案例）：

| 子命令 | 说明 |
| --- | --- |
| `tcp-server [port]` | TCP 回显服务端（默认端口 9000，支持多客户端顺序回显，accept 超时继续监听） |
| `tcp-client <host> <port> [message]` | TCP 回显客户端（默认消息 `hello from tess.net`，半关闭后读取回显并打印） |
| `udp-echo` | UDP 收发回环示例（单进程，两个套接字互发并回显） |

## 项目结构

```text
examples/
  tess.toml           独立项目清单（[package]/[build]/[plugins.tess_net]）
  build.ps1           构建脚本：校验清单引用的 .tlb 后编译为独立可执行文件
  src/main.tess       单入口示例宿主（子命令：tcp-server / tcp-client / udp-echo）
  README.md           本说明
  tess.net.0.1.0.tlb  插件专用库（按宿主平台构建；不纳入 Git，需先生成）
  dist/               构建产物目录（不纳入 Git）
```

## 准备 `.tlb`

`tess.toml` 中 `[plugins.tess_net]` 引用同目录的 `tess.net.0.1.0.tlb`（tessc 0.6.7 要求 `tlb` 路径相对清单目录且不得含 `..`）。
在仓库根目录按宿主平台执行打包脚本，将产物直接输出到 `examples/`：

```powershell
# Windows 宿主（win-x64 后端）
powershell -File deploy/build.ps1 -OutputDir examples

# Linux 宿主（posix-x64 后端，可在 Windows 上验证打包机制）
pwsh -File deploy/build.ps1 -Platform posix -OutputDir examples
```

> 也可以直接把仓库根目录 `dist/tess.net.0.1.0.tlb` 复制到 `examples/`（需与宿主平台一致）。

## 构建可执行文件

`build.ps1` 读取本目录 `tess.toml`（`[package].name` 作为产物名、`[plugins.tess_net].tlb` 作为插件库），
校验 `.tlb` 与 `src/main.tess` 存在后以 static 插件模式调用 `tessc build` 产出独立可执行文件：

```powershell
# 默认输出到 examples/dist/tess_net_examples.exe（非 Windows 宿主无 .exe 后缀）
powershell -File examples/build.ps1

# 自定义输出目录（相对 examples/ 或绝对路径）
powershell -File examples/build.ps1 -OutputDir dist
```

失败即报错：`tessc` 缺失、清单/源码/`.tlb` 缺失、构建非零退出或未产出可执行文件均直接退出。
运行中的可执行文件会占用文件，重新构建前需先停止旧进程。
可执行文件用法与 `tessc run` 一致：

```powershell
.\dist\tess_net_examples.exe tcp-server 9000
.\dist\tess_net_examples.exe tcp-client 127.0.0.1 9000 "hello"
.\dist\tess_net_examples.exe udp-echo
```

## 运行示例

在 `examples` 目录下执行（`tessc` 自动读取同目录 `tess.toml`）：

```bash
# TCP 回显服务端（终端 1；端口可省略，默认 9000）
tessc run src/main.tess -- tcp-server 9000

# TCP 回显客户端（终端 2）
tessc run src/main.tess -- tcp-client 127.0.0.1 9000 "hello"

# UDP 回环（单进程，直接输出收发日志）
tessc run src/main.tess -- udp-echo
```

服务端预期输出：

```text
listening on 127.0.0.1:9000
accepted 127.0.0.1:xxxxx
received: hello
client closed
```

客户端预期输出：

```text
connected to 127.0.0.1:9000
echo: hello
```

UDP 回环预期输出：

```text
udp a=xxxxx b=xxxxx
sent 9 bytes
received 'hello udp' from 127.0.0.1:xxxxx
echoed 9 bytes
a received 'hello udp' from 127.0.0.1:xxxxx
```

## 静态检查与格式化

```bash
# 在 examples 目录下
tessc fmt --check src/main.tess
tessc check src/main.tess

# 或在仓库根目录（使用根清单）
tessc fmt --check examples
tessc check examples
```
