# Tess.Net — Tess 语言标准 Socket 网络库

使用 [Tess](https://github.com/) 语言封装标准 Socket 网络通信能力，并以 **L2 插件包（包含源码）** 形式发布，覆盖：

- **TCP**：客户端连接（支持连接超时）、服务端监听/接受（支持接受超时）、阻塞/超时/精确长度收发、发送全部、半关闭（Read / Write / Both）
- **UDP**：绑定、已连接套接字、`send_to` / `recv_from` / `send` / `recv`、超时接收
- **域名解析**：基于 `getaddrinfo`，同时支持 IPv4 / IPv6 与数字地址
- **Socket 选项**：`SO_REUSEADDR`、`TCP_NODELAY`、`SO_KEEPALIVE`、`SO_BROADCAST`、非阻塞切换
- **统一错误处理**：所有接口返回 `Result<T, Error>`，错误消息带类别前缀，并提供 `is_timeout` 等判定函数

## 超时与静默无输出根因修复（0.1.4）

依据 `tailor/doc/报告/20261229/tailor-search超时与静默无输出根因分析报告.md`：C `int` 返回值在 x64 上只写 EAX、高 32 位清零，`-1` 会变成 `4294967295`（`SSL_read` 由此被当作超长读取触发越界崩溃；`tess_net` 的 `send`/`recv`/`select` 等存在同类风险）；Windows 非阻塞 `connect` 的 `select` 未监听 `exceptfds`，连接被拒也会拖满超时并误报 `timeout: connect timed out`。本插件 0.1.4 修复：

- **32 位返回值符号扩展（双后端）**：`win.tess` / `posix.tess` 新增 `sign_extend_i32`，对所有返回 C `int` 的 extern 调用（`connect`/`bind`/`listen`/`send`/`recv`/`sendto`/`recvfrom`/`setsockopt`/`getsockopt`/`getsockname`/`getpeername`/`ioctl(socket)`/`select`/`poll`/`getaddrinfo`、POSIX 的 `socket`/`accept`/`close`/`shutdown`/`clock_gettime` 等）统一归一化，失败返回值恢复为负的 `-1`/`SOCKET_ERROR`。
- **防御性长度校验**：`recv*` 要求 `0 <= 返回值 <= 缓冲区大小`，`send*`/`sendto` 要求 `0 <= 返回值 <= 待发长度`，超界返回 `socket error:` 错误，杜绝异常返回值导致的越界读写。
- **Windows 连接错误分类**：非阻塞 `connect` 等待改为 `select_connect_wait`，同时监听 `writefds` 与 `exceptfds`，就绪后按 `SO_ERROR` 报告真实错误（连接被拒返回 `connection refused:` 而不是等满超时）。
- **多地址总超时预算**：`tcp_connect_timeout` 按 `timeout_ms` 计算截止时间，多地址/多轮尝试共享剩余预算，预算耗尽以 `timeout: connect timed out` 收束，避免每个地址各等满超时。
- **版本同步**：版本号升级到 `0.1.4`（`VERSION`、`tess.toml`、`src/net/tess.net.tess`、`examples/tess.toml` 与文档）；测试 `tcp connection refused` 改为严格断言 `connection refused` 类错误。

## 内存与释放优化（0.1.3）

报告 `tailor-server/output/memory/memory-leak-report-root-path-0.1.3.md` 指出：在当前请求链路中，归属于 `tess_net` 的固定残留主要是**流句柄控制块原生堆泄漏** —— `listener_accept` 等每次连接经 `plugin_alloc_handle` 分配 40 B 控制块，`stream_close` 只写回 `fd = -1` 从不 `free_mem`，导致每连接固定泄漏 40 B（空闲不回落）。本插件 0.1.3 优化：

- **关闭即释放控制块**：`stream_close` / `listener_close` / `udp_close` 在关闭底层套接字（UDP 同时释放上次来源地址缓冲）后调用 `backend::free_mem(handle)` 释放句柄控制块，消除 40 B/连接的原生堆残留；`payload_release` 行为不变（仍仅释放数据缓冲，控制块保留以维持幂等）。
- **关闭语义（行为变更）**：close 之后句柄失效，不得再调用 `*_is_closed`、重复 close 或以该句柄继续调用其它导出；`*_is_closed` 仅用于存活句柄查询。宿主在 close 后应丢弃句柄（`tess_http` / `tailor-server` 均如此）。
- **版本同步**：版本号升级到 `0.1.3`（`tess.toml`、`src/net/tess.net.tess`、`examples/tess.toml` 与文档）。

## 内存与释放优化（0.1.2）

报告 `tailor-server/output/memory/memory-leak-report-root-path-0.1.2-recheck.md` 复测指出：在 0.1.1 消除数组扩容链后，读链路仍残留 `stream_read_text_timeout` 约 225–270 B 固定 + 1.20–1.36 B/请求字节，来源为 `buffer_to_string` 逐字符 `format` / `chunk` 拼接并跨插件边界返回 String；另 tessc 0.6.16 下含提前 `return` 的函数内 String 局部变量/重赋值得不到回收。本插件 0.1.2 继续优化：

- **解码分组化**：`common::buffer_to_string` / `common::bytes_to_string` 改为每 8 个码点一次 `format` 批量生成、按 128 码点聚合 `chunk` 后拼入结果串，减少逐字符 `format` 与 `+` 产生的中间 String 数量与整串复制量；UTF-8 非法序列替换 U+FFFD 的语义不变。
- **原生缓冲有损解码**：`common::buffer_decode_utf8(src, src_len, dst, dst_cap)` 把原生缓冲按 UTF-8 有损解码直接写入调用方原生缓冲（容量不足返回 `-1`），成功路径不分配任何 String。
- **零 String 文本读导出**（新增，既有导出签名不变）：
  - `buffer_alloc(size) -> Int` / `buffer_free(ptr) -> Unit`：分配 / 释放调用方原生缓冲（经插件 ABI 调用分别返回 `Result<Int, Error>` / `Result<Unit, Error>`，`buffer_alloc` 分配失败返回 `ok(0)`）；
  - `stream_read_text_into(handle, max_len, timeout_ms, dst, dst_cap) -> Result<Int, Error>`：读取 TCP 文本并按 UTF-8 有损解码写入调用方原生缓冲，返回写入字节数；`dst_cap` 建议 `>= 3 * max_len`（非法字节最坏三倍扩张）；
  - `payload_text_into(handle, dst, dst_cap) -> Result<Int, Error>`：载荷句柄文本零 String 解码写入调用方原生缓冲。
  调用方自行将原生缓冲字节解码为 String（宿主侧 String 临时值可被 MIR 回收），即可把跨插件边界的 String 副本降为零。典型用法：

```tess
let cap = 8192 * 3;
let buf = tess_net::buffer_alloc(cap)?;
let n = tess_net::stream_read_text_into(stream, 8192, 30000, buf, cap)?;
// 调用方自建 String（如按 UTF-8 解码 buf 中 n 个字节）
tess_net::buffer_free(buf)?;
```

- **释放友好结构**：`plugin_read_text` 改为单出口，避免提前 `return` 影响局部 String 回收；源码 API 新增 `TcpStream.read_text_into(dst, dst_cap, max_len, timeout_ms)`（`win.tess` / `posix.tess` 双后端一致）。
- **工具链建议**：建议宿主使用 tessc 0.6.18+ 构建（包含 String 返回所有权归一与提前 `return` 不污染重赋值释放的修复；报告基线为 0.6.16）。

## 内存与释放优化（0.1.1）

报告 `tailor-server/output/memory/memory-leak-report-root-path.md` 指出：插件边界逐字节 `push` 构造 `[UInt8]` 会按容量 2 的幂翻档遗留旧缓冲，逐字符字符串拼接与多余的插件调用会放大泄漏。本插件 0.1.1 完成插件侧低分配与释放改造：

- **读路径原生缓冲直通**：后端新增 `read_into` / `read_exact_into` / `recv_into` / `recv_from_into`，TCP/UDP 接收直接 `recv` 进载荷原生缓冲，不再产生 `[UInt8]` 逐字节 `push` 扩容链与二次复制；错误/超时路径成对释放临时数据缓冲与控制块。
- **写路径借用直传**：公开写/发送/解析/判定方法参数改为 `&[UInt8]` / `&String` 借用，插件导出层删除 `plugin_copy_bytes` 逐字节复制，由后端一次写入原生缓冲后发送；`write_text*` 直接从字符串字节写入原生缓冲，不再经过 `[UInt8]`。
- **字符串与判定低分配**：`payload_text`、`udp_last_from_ip` 由原生缓冲直接 UTF-8 解码（`common::buffer_to_string`）；`bytes_to_string` 按 32 码点分块聚合，不再逐字符整串拼接；`is_error_kind` 改字节前缀比较，不再拼接 `kind + ": "`；IPv6 地址格式化与 `resolve` 结果拼接改用 `join_parts` 均衡合并。
- **释放语义**：`payload_release` 保持幂等（数据缓冲释放并置空、控制块保留以便重复释放/读取长度）；close 于 0.1.3 起改为关闭即释放控制块（见上）。
- **兼容性**：插件导出 API（`plugin::tess_net`）的函数签名与返回语义保持不变；源码 API（`src/net/net.tess` 与后端）的写/发送/解析/判定方法改用借用参数，调用处传 `&data` / `&text`（字面量需先绑定局部变量）。

## 目录结构

```text
VERSION              历史版本号文件（脚本不再读取；版本号以 src/net/tess.net.tess 与 tess.toml 为准）
tess.toml            仓库根 L2 插件清单（直接维护；[package]/[lib]/[lib.exports]/[build]/[plugins.tess_net]）
src/net/
  tess.net.tess      插件根模块源码（[lib] root 与 .tlb 源码入口，直接维护，含版本/平台字面量；import "win.tess"）
  net.tess           源码统一入口（面向对象 API，供源码导入与测试使用）
  common.tess        共享辅助（平台无关）：字节/字符串转换、原生内存读写、sockaddr 解析、IP 格式化、错误类别判定、平台探测
  win.tess           Windows x86-64 后端（ws2_32.dll + kernel32.dll 堆分配）
  posix.tess         Linux x86-64 后端（libc.so.6，select 由 poll 实现）
deploy/
  build.ps1          打包脚本：仅组织参数并调用 tessc build 编译 .tlb 专用库
dist/
  tess.net.0.1.4.tlb 插件专用库（按版本号命名；根 tess.toml [plugins.tess_net] 引用，由 build.ps1 编译；不纳入 Git）
tests/
  net_win_test.tess       Windows 后端源码 API 测试（tessc test）
  net_posix_test.tess     POSIX 后端源码 API 测试（需在 Linux x86-64 上运行）
  net_plugin_smoke.tess   L2 插件导出层冒烟校验程序（tessc run）
examples/
  tess.toml           独立示例项目清单（[package]/[build]/[plugins.tess_net]，tlb 引用同目录 tess.net.0.1.4.tlb）
  build.ps1           示例构建脚本：校验清单引用的 .tlb 后调用 tessc build 产出独立可执行文件（默认 dist/tess_net_examples.exe）
  src/main.tess       单入口示例宿主（子命令：tcp-server / tcp-client / udp-echo）
  README.md           示例项目运行说明
  tess.net.0.1.4.tlb  示例项目引用的插件专用库（按宿主平台构建，deploy/build.ps1 -OutputDir examples 产出；不纳入 Git）
```

## 平台、L2 插件包与导入方式

Tess 的 `extern "库名"` 是编译期静态绑定（Windows 为 `ws2_32.dll`，Linux 为 `libc.so.6`），且语言没有条件编译，
同一个编译单元无法同时链接 `win.tess` 与 `posix.tess`（链接器会报符号多库绑定冲突）。因此：

1. **L2 插件包（正式消费方式）**：`src/net/` 下直接维护多文件插件源码（`tess.net.tess` 根模块 +
   `common.tess` 共享辅助 + `win.tess` / `posix.tess` 平台后端，根模块 `import "common.tess" as common;` / `import "win.tess" as backend;`），
   由 `deploy/build.ps1` 调用 `tessc build` 编译为 `dist/tess.net.<版本号>.tlb` 专用库。
   POSIX 打包时由脚本在临时暂存目录用 `posix.tess` 替换 `win.tess` 并同步平台字面量为 `posix-x64`，源码不维护重复的 `backend.tess` 副本。
   插件源码内各入口在运行期通过环境变量 `OS`（Windows 为 `Windows_NT`，缺失视为 POSIX）判断操作系统类型，
   平台不匹配时创建类入口返回 `unsupported platform:` 错误。
2. **宿主导入方式**：宿主项目在根目录 `tess.toml` 声明插件：

```toml
[plugins.tess_net]
tlb = "dist/tess.net.0.1.4.tlb"   # v0.6.7 插件专用库引用（相对清单目录，不得含 ..）
```

宿主源码写 `import plugin::tess_net;`，按扁平导出 API 调用（所有调用返回 `Result<T, Error>`，用 `?` 取值）。
`tlb` 路径不得包含 `..`，因此示例项目在 `examples/` 下维护独立清单 `examples/tess.toml`，引用同目录的 `tess.net.0.1.4.tlb`
（由 `deploy/build.ps1 -OutputDir examples` 产出或从 `dist/` 复制），在 `examples` 目录下运行示例。
L2 插件默认 `[build] plugin-mode = "static"`，会把 `.tlb` 中的插件源码解包并直接编入宿主可执行文件（无需再写 `source`/`abi`）；
`[plugins.<别名>]` 已移除 `path` 字段（v0.6.7 出现即报 `E9004`）。
3. **源码统一入口 `src/net/net.tess`**（测试/开发时直接引用）：对外暴露与平台后端完全一致的面向对象公开 API
   （Struct/枚举/方法），当前源文件以 `win.tess` 为后端。

```tess
// 推荐：L2 插件宿主（examples 中使用；需先执行 deploy/build.ps1 -OutputDir examples 编译 .tlb）
import plugin::tess_net;

// 或直接使用源码入口（仅 Windows 宿主可直接编译 win 后端）
import "src/net/net.tess" as net;

// 底层后端源码（仅测试/开发时直接引用）
import "src/net/win.tess" as net;    // Windows x86-64
import "src/net/posix.tess" as net;  // Linux x86-64
```

- Windows 后端已在本机（Windows 11 x64, tessc 0.6.7.0）完成全量实测（源码 API、L2 插件包、示例端到端）。
- POSIX 后端按 Linux x86-64 / glibc 结构布局与 ABI 编写，并通过 `tessc check` 与 MIR 降级校验，
  **未在 Linux 宿主上实际运行验证**，请在 Linux 环境执行 `tessc test tests/net_posix_test.tess` 复核。

## 打包与产物

`deploy/build.ps1` 在 Windows 环境（PowerShell 5.1 / PowerShell 7+，其它平台可用 pwsh）执行打包：

```powershell
# 编译 dist/tess.net.<版本号>.tlb（当前版本 0.1.4）
powershell -File deploy/build.ps1

# 可选参数（目录相对仓库根或绝对路径；平台默认按宿主 OS 自动选择 win / posix）
powershell -File deploy/build.ps1 -SourceDir src/net -OutputDir dist -Platform win
```

产物：

| 路径 | 说明 |
| --- | --- |
| `dist/tess.net.0.1.4.tlb` | 插件专用库（按 `[package].version` 命名；v0.6.7；含 `tlb.json`、ABI、头文件、`plugin.mb` 与源码），脚本唯一目标产物，位于 git 忽略的 `dist/` |

打包脚本处理要点：

- 脚本只做**参数组织与 `tessc` 调用**：校验 `tessc` 在 PATH、`tess.toml` 与源码存在，从 `tess.toml` 的 `[package].version`
  读取版本号，自动创建输出目录并清理同名旧 `.tlb`，在仓库根目录执行
  `tessc build --plugin-mode=dynamic -o dist/tess.net.0.1.4.tlb src/net/tess.net.tess`，输出平台、版本、`.tlb` 路径与字节大小；
- 不再拷贝 `src/net` 源码、不渲染模板、不生成 `tess.toml`：`src/net/tess.net.tess`、`src/net/common.tess`、
  `src/net/win.tess`、`src/net/posix.tess` 与根 `tess.toml`（`[plugins.tess_net]` 仅写 `tlb = "..."`）均直接维护；
  发布新版本需手工同步 `src/net/tess.net.tess` 的 `package_version`、根 `tess.toml` 的 `[package].version`
  与 `[plugins.tess_net].tlb` 文件名；
- POSIX 打包（`-Platform posix`，或非 Windows 宿主自动选择）：脚本在临时暂存目录复制 `src/net/*.tess`，以 `posix.tess`
  替换 `win.tess` 并将暂存副本的 `package_platform` 字面量改为 `posix-x64`，同时生成对应暂存 `tess.toml` 后执行构建，
  产物移动到输出目录，暂存目录随后清理；
- 重复执行结果一致（幂等）；**失败即报错**：`tessc` 缺失、清单/源码缺失、构建非零退出或未产出 `.tlb` 均直接报错退出；
- 已移除版本注入、ABI/头文件提取、`tessc abi verify`、`tessc check` 等与编译 `.tlb` 无关的逻辑，要求 tessc 0.6.7+ 且位于 PATH；
- **dynamic 模式限制**：tessc 0.6.7 的自研 `tess-link` 在 Windows 链接 cdylib 时仍未传递 `extern "ws2_32.dll"` 导入声明，
  Windows 宿主上 dynamic 宿主不可用；默认 `plugin-mode = "static"`（通过 `.tlb` 解包源码编入宿主）。

运行示例前请先执行打包脚本并把 `.tlb` 输出到示例项目目录（`deploy/build.ps1 -OutputDir examples`，或从 `dist/` 复制）。

## 快速开始（L2 插件宿主）

### TCP 客户端

```tess
import plugin::tess_net;

fn main() -> Result<Unit, Error> {
    let host = "127.0.0.1";
    let stream = tess_net::tcp_connect_timeout(&host, 9000, 5000)?;
    let text = "hello";
    tess_net::stream_write_all_text(stream, &text)?;
    tess_net::stream_shutdown(stream, 1)?;
    let payload = tess_net::stream_read_exact_timeout(stream, 5, 5000)?;
    let reply = tess_net::payload_bytes(payload)?;
    tess_net::payload_release(payload)?;
    print(format("reply: {}", tess_net::bytes_to_string(&reply)?));
    tess_net::stream_close(stream)?;
    return ok(());
}
```

### TCP 服务端

```tess
import plugin::tess_net;

fn main() -> Result<Unit, Error> {
    let host = "127.0.0.1";
    let listener = tess_net::tcp_listen(&host, 9000)?;
    print(format("listening on {}", tess_net::listener_local_addr(listener)?));
    let client = tess_net::listener_accept_timeout(listener, 30000)?;
    let payload = tess_net::stream_read_timeout(client, 4096, 30000)?;
    let data = tess_net::payload_bytes(payload)?;
    tess_net::payload_release(payload)?;
    tess_net::stream_write_all(client, &data)?;
    tess_net::stream_close(client)?;
    tess_net::listener_close(listener)?;
    return ok(());
}
```

### UDP

```tess
import plugin::tess_net;

fn main() -> Result<Unit, Error> {
    let host = "127.0.0.1";
    let a = tess_net::udp_bind(&host, 0)?;
    let b = tess_net::udp_bind(&host, 0)?;
    let bport = tess_net::udp_local_port(b)?;
    let text = "ping";
    let bytes = tess_net::string_to_bytes(&text)?;
    tess_net::udp_send_to(a, &bytes, &host, bport)?;
    let payload = tess_net::udp_recv_from_timeout(b, 1024, 3000)?;
    let data = tess_net::payload_bytes(payload)?;
    tess_net::payload_release(payload)?;
    print(format("from {}: {}", tess_net::udp_last_from_addr(b)?, tess_net::bytes_to_string(&data)?));
    tess_net::udp_close(a)?;
    tess_net::udp_close(b)?;
    return ok(());
}
```

完整示例为 `examples/` 下的独立示例项目（独立 `tess.toml` 清单，单入口 `src/main.tess` 提供三个子命令）。先在仓库根目录构建示例引用的 `.tlb`：

```powershell
powershell -File deploy/build.ps1 -OutputDir examples
```

再进入 `examples` 目录运行（Linux 宿主使用 `pwsh -File deploy/build.ps1 -Platform posix -OutputDir examples`）：

```bash
cd examples
tessc run src/main.tess -- tcp-server 9000
tessc run src/main.tess -- tcp-client 127.0.0.1 9000 "hello"
tessc run src/main.tess -- udp-echo
```

## L2 插件扁平导出 API

> 所有导出函数在宿主侧均以 `tess_net::<name>(...)` 调用并返回 `Result<T, Error>`（用 `?` 取值）。
> `timeout_ms < 0` 表示无限阻塞；`timeout_ms >= 0` 表示毫秒级超时。
> 因 Tess L2 插件只支持 FFI 安全类型（标量 / `&String` / `&[UInt8]` / 字符串与标量数组 / `Result<标量|String|Unit, Error>`），
> 套接字以 `Int` 句柄表示，二进制读结果以**载荷句柄**（`Int`）表示。
> 另：早期 tessc（0.6.2）的 ABI 解析器在 `Result<[T], Error>` 上存在缺陷（数组载荷被折叠为 `[Unit]` 而报 E9002），故二进制读函数改为返回载荷句柄。

### 元数据与平台

| 函数 | 说明 |
| --- | --- |
| `package_name() -> String` / `package_version() -> String` / `package_platform() -> String` | 插件包名（`tess.net`）/版本/平台标签（`win-x64` / `posix-x64`） |
| `current_platform() -> String` | 当前运行平台标签：`windows` / `posix` / `unknown`（依据环境变量 `OS` 判定） |
| `is_platform_supported() -> Bool` | 当前运行平台是否与插件后端匹配 |
| `default_backlog() -> Int` / `max_buffer_size() -> Int` | 常量 `128` / `16777216`（16 MiB） |

### 工具与错误判定

| 函数 | 说明 |
| --- | --- |
| `string_to_bytes(text: &String) -> [UInt8]` | 字符串按 UTF-8 字节转字节数组 |
| `bytes_to_string(data: &[UInt8]) -> String` | 字节数组按 UTF-8 解码（非法字节序列替换为 U+FFFD） |
| `addr_to_string(ip: &String, port: Int) -> String` | 格式化为 `ip:port`（IPv6 自动加方括号） |
| `is_error_kind(message: &String, kind: &String) -> Bool` | 错误消息是否属于指定类别 |
| `is_timeout` / `is_connection_refused` / `is_connection_reset` / `is_address_in_use` / `is_host_not_found` / `is_permission_denied` / `is_closed` / `is_would_block` / `is_invalid_argument` | 均签名为 `(message: &String) -> Bool`，判定对应错误类别前缀 |

### 域名解析

| 函数 | 说明 |
| --- | --- |
| `resolve(host: &String, port: Int) -> Result<String, Error>` | `getaddrinfo` 解析（IPv4 + IPv6），返回按 `\n` 分隔的 `ip:port` 列表（IPv6 加方括号） |
| `resolve_count(host: &String, port: Int) -> Result<Int, Error>` | 解析返回的地址条数 |

### 载荷句柄

| 函数 | 说明 |
| --- | --- |
| `payload_from_bytes(data: &[UInt8]) -> Result<Int, Error>` | 由字节数组创建载荷句柄 |
| `payload_len(handle: Int) -> Int` | 载荷字节长度（释放后为 0） |
| `payload_bytes(handle: Int) -> [UInt8]` | 读取载荷字节副本（释放后为空数组） |
| `payload_text(handle: Int) -> String` | 读取载荷并按 UTF-8 解码（释放后为空字符串） |
| `payload_text_into(handle: Int, dst: Int, dst_cap: Int) -> Result<Int, Error>` | 将载荷内容按 UTF-8 有损解码写入调用方原生缓冲（零 String 路径），返回写入字节数；空/已释放载荷返回 `ok(0)` |
| `payload_release(handle: Int) -> Unit` | 释放载荷数据缓冲（幂等） |

### TCP 入口

| 函数 | 说明 |
| --- | --- |
| `tcp_connect(host: &String, port: Int) -> Result<Int, Error>` | 阻塞建立 TCP 连接，返回连接句柄 |
| `tcp_connect_timeout(host: &String, port: Int, timeout_ms: Int) -> Result<Int, Error>` | 带连接超时的 TCP 连接（非阻塞 connect + 可写等待 + `SO_ERROR` 检查） |
| `tcp_listen(host: &String, port: Int) -> Result<Int, Error>` | 监听 TCP 端口（默认 backlog 128，自动开启 `SO_REUSEADDR`）；`host` 为空或 `"0.0.0.0"` 监听全部 IPv4；端口 `0` 随机分配 |
| `tcp_listen_with_backlog(host: &String, port: Int, backlog: Int) -> Result<Int, Error>` | 指定 backlog 的监听 |

### Listener（监听器句柄）

| 函数 | 说明 |
| --- | --- |
| `listener_local_addr(handle: Int) -> Result<String, Error>` | 实际监听地址（`ip:port`，端口 0 时为系统分配端口） |
| `listener_local_port(handle: Int) -> Result<Int, Error>` | 实际监听端口 |
| `listener_is_closed(handle: Int) -> Bool` | 是否已关闭（仅对存活句柄有效；close 后句柄已释放） |
| `listener_set_nonblocking(handle: Int, enabled: Bool) -> Result<Unit, Error>` | 设置非阻塞模式 |
| `listener_accept(handle: Int) -> Result<Int, Error>` | 阻塞接受连接，返回连接句柄 |
| `listener_accept_timeout(handle: Int, timeout_ms: Int) -> Result<Int, Error>` | 带超时接受连接，返回连接句柄 |
| `listener_close(handle: Int) -> Unit` | 关闭监听器并释放句柄控制块（关闭后句柄失效，不可再次使用） |

### Stream（连接句柄）

| 函数 | 说明 |
| --- | --- |
| `stream_local_addr` / `stream_peer_addr(handle: Int) -> Result<String, Error>` | 本地 / 对端地址（`ip:port`） |
| `stream_local_port` / `stream_peer_port(handle: Int) -> Result<Int, Error>` | 本地 / 对端端口 |
| `stream_is_closed(handle: Int) -> Bool` | 是否已关闭（仅对存活句柄有效；close 后句柄已释放） |
| `stream_read(handle: Int, max_len: Int) -> Result<Int, Error>` | 阻塞读取最多 `max_len` 字节，返回载荷句柄（空载荷表示对端有序关闭） |
| `stream_read_timeout(handle: Int, max_len: Int, timeout_ms: Int) -> Result<Int, Error>` | 带超时读取，返回载荷句柄 |
| `stream_read_exact(handle: Int, len: Int) -> Result<Int, Error>` | 阻塞读取恰好 `len` 字节，返回载荷句柄（对端提前关闭返回 `closed:` 错误） |
| `stream_read_exact_timeout(handle: Int, len: Int, timeout_ms: Int) -> Result<Int, Error>` | 带整体超时读取恰好 `len` 字节，返回载荷句柄 |
| `stream_read_text(handle: Int, max_len: Int) -> Result<String, Error>` / `stream_read_text_timeout(handle: Int, max_len: Int, timeout_ms: Int) -> Result<String, Error>` | 读取并按 UTF-8 解码为字符串 |
| `stream_write(handle: Int, data: &[UInt8]) -> Result<Int, Error>` | 阻塞发送一次，返回实际发送字节数 |
| `stream_write_timeout(handle: Int, data: &[UInt8], timeout_ms: Int) -> Result<Int, Error>` | 带超时发送一次 |
| `stream_write_all(handle: Int, data: &[UInt8]) -> Result<Unit, Error>` | 阻塞发送全部字节 |
| `stream_write_all_timeout(handle: Int, data: &[UInt8], timeout_ms: Int) -> Result<Unit, Error>` | 带整体超时发送全部字节 |
| `stream_write_text(handle: Int, text: &String) -> Result<Int, Error>` | 发送字符串（UTF-8） |
| `stream_write_all_text(handle: Int, text: &String) -> Result<Unit, Error>` | 发送全部字符串（UTF-8） |
| `stream_shutdown(handle: Int, mode: Int) -> Result<Unit, Error>` | 半关闭：`0` = Read、`1` = Write、`2` = Both |
| `stream_set_nodelay` / `stream_set_keepalive` / `stream_set_nonblocking(handle: Int, enabled: Bool) -> Result<Unit, Error>` | 设置 `TCP_NODELAY` / `SO_KEEPALIVE` / 非阻塞模式 |
| `stream_close(handle: Int) -> Unit` | 关闭连接并释放句柄控制块（关闭后句柄失效，不可再次使用） |

### UDP（套接字句柄）

| 函数 | 说明 |
| --- | --- |
| `udp_bind(host: &String, port: Int) -> Result<Int, Error>` | 绑定 UDP 端口（`host` 为空或 `"0.0.0.0"` 绑定全部 IPv4 接口；端口 `0` 随机分配） |
| `udp_connect(host: &String, port: Int) -> Result<Int, Error>` | 创建已连接远端的 UDP 套接字 |
| `udp_local_addr(handle: Int) -> Result<String, Error>` / `udp_local_port(handle: Int) -> Result<Int, Error>` | 本地绑定地址 / 端口 |
| `udp_is_closed(handle: Int) -> Bool` | 是否已关闭（仅对存活句柄有效；close 后句柄已释放） |
| `udp_send_to(handle: Int, data: &[UInt8], host: &String, port: Int) -> Result<Int, Error>` | 发送数据报到目标地址（每次调用解析目标） |
| `udp_send_to_timeout(handle: Int, data: &[UInt8], host: &String, port: Int, timeout_ms: Int) -> Result<Int, Error>` | 带超时发送数据报 |
| `udp_recv_from(handle: Int, max_len: Int) -> Result<Int, Error>` | 阻塞接收数据报，返回载荷句柄并记录来源 |
| `udp_recv_from_timeout(handle: Int, max_len: Int, timeout_ms: Int) -> Result<Int, Error>` | 带超时接收数据报，返回载荷句柄并记录来源 |
| `udp_last_from_ip(handle: Int) -> String` / `udp_last_from_port(handle: Int) -> Int` / `udp_last_from_addr(handle: Int) -> String` | 上次 `udp_recv_from*` 的来源 IP / 端口 / `ip:port`（无记录为空 / 0） |
| `udp_connect_peer(handle: Int, host: &String, port: Int) -> Result<Unit, Error>` | 将套接字连接到固定远端 |
| `udp_send(handle: Int, data: &[UInt8]) -> Result<Int, Error>` / `udp_send_timeout(handle: Int, data: &[UInt8], timeout_ms: Int) -> Result<Int, Error>` | 在已连接套接字上发送 |
| `udp_recv(handle: Int, max_len: Int) -> Result<Int, Error>` / `udp_recv_timeout(handle: Int, max_len: Int, timeout_ms: Int) -> Result<Int, Error>` | 在已连接套接字上接收，返回载荷句柄 |
| `udp_set_broadcast` / `udp_set_reuse_addr` / `udp_set_nonblocking(handle: Int, enabled: Bool) -> Result<Unit, Error>` | 设置 `SO_BROADCAST` / `SO_REUSEADDR` / 非阻塞模式 |
| `udp_close(handle: Int) -> Unit` | 关闭套接字并释放句柄控制块（关闭后句柄失效，不可再次使用） |

## 源码 API 参考（`src/net/net.tess` / 后端直接 import）

> 以下签名在 `win.tess` 与 `posix.tess` 中完全一致，与上节扁平导出 API 一一对应：`SocketAddr`/`Datagram`/枚举与 Struct 方法仅在源码导入时可用。

### 类型

| 类型 | 字段 / 变体 | 说明 |
| --- | --- | --- |
| `SocketAddr` | `pub ip: String`, `pub port: Int` | 网络地址（IP 文本 + 端口） |
| `Datagram` | `pub data: [UInt8]`, `pub from: SocketAddr` | UDP 数据报及其来源 |
| `Shutdown` | `Read`, `Write`, `Both` | TCP 半关闭方向 |
| `TcpListener` | 句柄私有 | TCP 监听器 |
| `TcpStream` | 句柄私有 | TCP 连接 |
| `UdpSocket` | 句柄私有 | UDP 套接字 |

常量：`DEFAULT_BACKLOG = 128`、`MAX_BUFFER_SIZE = 16777216`（16 MiB）。

### 顶层函数与方法

- 顶层：`resolve`、`tcp_connect`、`tcp_connect_timeout`、`tcp_listen`、`tcp_listen_with_backlog`、`udp_bind`、`udp_connect`、`addr_to_string`、`string_to_bytes`、`bytes_to_string`、`current_platform`、`is_platform_supported`，签名与上节扁平 API 一致（无句柄/载荷句柄转换）。
- `TcpListener`：`local_addr()`、`is_closed()`、`set_nonblocking(enabled)`、`accept()`、`accept_timeout(timeout_ms)`、`close()`（需 `var` 绑定）。
- `TcpStream`：`local_addr()`、`peer_addr()`、`is_closed()`、`read(max_len)`、`read_timeout(max_len, timeout_ms)`、`read_exact(len)`、`read_exact_timeout(len, timeout_ms)`、`read_into(dst, max_len, timeout_ms)`、`read_exact_into(dst, len, timeout_ms)`、`read_text_into(dst, dst_cap, max_len, timeout_ms)`、`write(&data)`、`write_timeout(&data, timeout_ms)`、`write_all(&data)`、`write_all_timeout(&data, timeout_ms)`、`write_text(&text)`、`write_all_text(&text)`、`read_text(max_len)`、`read_text_timeout(max_len, timeout_ms)`、`shutdown(mode)`、`set_nodelay(enabled)`、`set_keepalive(enabled)`、`set_nonblocking(enabled)`、`close()`。
- `UdpSocket`：`local_addr()`、`is_closed()`、`send_to(&data, &host, port)`、`send_to_timeout(&data, &host, port, timeout_ms)`、`recv_from(max_len)`、`recv_from_timeout(max_len, timeout_ms)`、`recv_into(dst, max_len, timeout_ms)`、`recv_from_into(dst, max_len, timeout_ms, from_addr)`、`connect(&host, port)`、`send(&data)`、`send_timeout(&data, timeout_ms)`、`recv(max_len)`、`recv_timeout(max_len, timeout_ms)`、`set_broadcast(enabled)`、`set_reuse_addr(enabled)`、`set_nonblocking(enabled)`、`close()`。

完整测试写法见 `tests/net_win_test.tess`（使用源码 API）。0.1.1 起写/发送/解析/判定方法接收借用参数，字面量需先绑定局部变量再传 `&`；`read_into` / `read_exact_into` / `recv_into` / `recv_from_into` 读写调用方提供的原生缓冲（`Int` 地址，可用 `win`/`posix` 后端的 `alloc_zero` / `free_mem` 分配释放），用于零中间数组的直通路径；`read_text_into` 与 `common::buffer_decode_utf8` 用于零 String 文本直读（`read_text_into` 将 UTF-8 有损解码结果写入调用方原生缓冲并返回字节数）。

## 错误处理

所有失败路径返回 `err(Error::new(message))`，`message` 采用 `类别: 细节` 前缀约定，便于上层分支判断：

| 类别前缀 | 含义 | 判定函数 |
| --- | --- | --- |
| `timeout:` | 操作超时 | `is_timeout(msg)` |
| `connection refused:` | 连接被拒绝 | `is_connection_refused(msg)` |
| `connection reset:` | 连接被重置/中断 | `is_connection_reset(msg)` |
| `address already in use:` | 地址被占用 | `is_address_in_use(msg)` |
| `host not found:` | 域名解析失败 | `is_host_not_found(msg)` |
| `permission denied:` | 权限不足 | `is_permission_denied(msg)` |
| `closed:` | 句柄已关闭或对端有序关闭 | `is_closed(msg)` |
| `would block:` | 非阻塞模式下暂不可用 | `is_would_block(msg)` |
| `invalid argument:` | 参数非法（端口越界、空主机、长度非法、非法句柄等） | `is_invalid_argument(msg)` |
| `network unreachable:` | 网络/主机不可达 | `is_error_kind(msg, "network unreachable")` |
| `temporary failure:` | DNS 临时失败 | `is_error_kind(msg, "temporary failure")` |
| `message too long:` | 数据报过大 | `is_error_kind(msg, "message too long")` |
| `out of memory:` | 原生内存分配失败 | `is_error_kind(msg, "out of memory")` |
| `unsupported platform:` | 插件后端与当前运行平台不匹配 | `is_error_kind(msg, "unsupported platform")` |
| `socket error:` | 其他系统错误 | — |

消息尾部保留平台原始错误码（Windows `os=...`，Linux `errno=...` / `eai=...`），便于排查。

插件宿主示例：

```tess
let r = tess_net::stream_read_timeout(client, 1024, 200);
match (r) {
    case ok(payload) => {
        let data = tess_net::payload_bytes(payload)?;
        tess_net::payload_release(payload)?;
    }
    case err(e) => {
        let msg = e.message;
        if (tess_net::is_timeout(&msg)?) {
            print("read timed out");
        } else {
            eprintln(msg);
        }
    }
}
```

## 使用注意

1. **显式关闭**：Tess 无析构函数，监听器/连接/UDP 句柄必须在用完后调用 `listener_close` / `stream_close` / `udp_close`；
   载荷句柄必须调用 `payload_release`。0.1.3 起 close 会关闭底层套接字并立即释放句柄控制块，**关闭后句柄失效**：
   不得再调用 `*_is_closed`、重复 close 或继续使用该句柄（源码 API 结构体句柄 close 后继续使用仍返回 `closed:` 错误）。
   `payload_release` 保持幂等（释放数据缓冲并置空、控制块保留以便重复释放/读取长度）。
2. **值语义与句柄**：注意源码 API 中结构体按值复制但底层操作系统句柄是同一整数；插件 API 中句柄为指向原生控制块的 `Int`，复制后仍指向同一控制块。
3. **超时语义**：`timeout_ms < 0` 无限阻塞；`>= 0` 使用 `select`（Windows）/ `poll`（Linux）等待；
   `read_exact_timeout` / `write_all_timeout` 按**整体截止时间**计算剩余超时；`timeout_ms == 0` 为立即超时判定。
4. **字节与文本**：网络数据以 `[UInt8]` 表达，二进制安全；`bytes_to_string` / `stream_read_text*` 按 UTF-8 解码，非法序列替换为 U+FFFD。
5. **单线程模型**：Tess 当前为单线程，库接口均为同步阻塞式；示例与测试利用 TCP listen backlog 在单线程内完成回环连接。
6. **地址选择**：`tcp_connect` / `tcp_listen` / `udp_*` 优先使用 IPv4 地址，失败时回退 IPv6；
   监听通配地址请使用 `""` 或 `"0.0.0.0"`（IPv4）；IPv6 通配请用 `"::"`。
7. **长度上限**：收发缓冲区单次上限 `MAX_BUFFER_SIZE = 16 MiB`，超出返回 `invalid argument:`。
8. **POSIX 说明**：Linux 后端使用 `poll` 实现等待，发送带 `MSG_NOSIGNAL` 避免写入已关闭连接触发 `SIGPIPE`；
   结构布局按 Linux x86-64 glibc（`addrinfo` 的 `ai_addr` 偏移 24、`AF_INET6=10` 等）。仅支持 Linux x86-64 宿主。
9. **插件包与运行平台**：插件包内含宿主平台对应的后端源码；运行期 `OS` 环境变量与包后端不匹配时，
   创建类入口（`resolve*` / `tcp_connect*` / `tcp_listen*` / `udp_bind` / `udp_connect` 及所有句柄操作）返回
   `unsupported platform:` 错误。跨平台发布请使用 `deploy/build.ps1 -Platform posix`（暂存目录以 `posix.tess` 替换 `win.tess` 并同步平台字面量）重新编译 `.tlb`，或在 Linux 宿主执行 `pwsh deploy/build.ps1`。
10. **Tess v0.6.7 插件限制与现状**：
    - 插件导出不支持 Struct/枚举返回值与 StructRef 参数，故使用 `Int` 句柄/载荷句柄；
    - `Result<[T], Error>` 签名在早期 ABI 解析中存在缺陷（E9002），二进制读数据通过载荷句柄返回；
    - 插件校验程序使用 `tessc run tests/net_plugin_smoke.tess` 运行；
    - tessc 0.6.7 的 `tessc build --lib` 仍不解析根模块 `import`（多文件根报 E3001），暂不产出 cdylib；
      发布脚本只以 `build --plugin-mode=dynamic` 独立产出 `.tlb` 专用库（失败即报错，无种子兜底），static 插件宿主可正常编译运行。

## 开发与验证

```bash
# 编译 .tlb 专用库（dist/tess.net.0.1.4.tlb）
powershell -File deploy/build.ps1

# 格式与静态检查（仓库根目录）
tessc fmt --check src tests examples src/net/tess.net.tess
tessc check src tests examples src/net/tess.net.tess

# 源码 API 测试
tessc test tests/net_win_test.tess

# L2 插件导出层冒烟校验（元数据/工具/解析/TCP 回环/UDP 回环）
tessc run tests/net_plugin_smoke.tess

# 示例端到端（独立示例项目；先确保 examples/tess.net.0.1.4.tlb 已按宿主平台构建，如 deploy/build.ps1 -OutputDir examples）
cd examples
tessc run src/main.tess -- tcp-server 9000
tessc run src/main.tess -- tcp-client 127.0.0.1 9000 "hello"
tessc run src/main.tess -- udp-echo
cd ..

# POSIX 插件打包（Windows 上可验证打包机制；Linux 实测请在 Linux 宿主执行）
powershell -File deploy/build.ps1 -Platform posix

# Linux x86-64 宿主（需在 Linux 上执行）
tessc check src/net/posix.tess
tessc test tests/net_posix_test.tess
pwsh -File deploy/build.ps1 -Platform posix -OutputDir examples
(cd examples && tessc run src/main.tess -- udp-echo)
```

参考文档：`X:\Project.Github\delly-net\Tess\doc\开发手册\Tess开发手册-v0.6.7.md`（v0.6.7，第 10.4 节 `tess.toml`、第 12.2 节 L2 插件与 `.tlb` 打包）。
