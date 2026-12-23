# Tess.Net — Tess 语言标准 Socket 网络库

使用 [Tess](https://github.com/) 语言封装标准 Socket 网络通信能力为可直接 `import` 的库，覆盖：

- **TCP**：客户端连接（支持连接超时）、服务端监听/接受（支持接受超时）、阻塞/超时/精确长度收发、发送全部、半关闭（Read / Write / Both）
- **UDP**：绑定、已连接套接字、`send_to` / `recv_from` / `send` / `recv`、超时接收
- **域名解析**：基于 `getaddrinfo`，同时支持 IPv4 / IPv6 与数字地址
- **Socket 选项**：`SO_REUSEADDR`、`TCP_NODELAY`、`SO_KEEPALIVE`、`SO_BROADCAST`、非阻塞切换
- **统一错误处理**：所有接口返回 `Result<T, Error>`，错误消息带类别前缀，并提供 `is_timeout` 等判定函数

## 目录结构

```text
lib/net/
  common.tess   共享辅助（平台无关）：字节/字符串转换、原生内存读写、sockaddr 解析、IP 格式化、错误类别判定
  win.tess      Windows x86-64 后端（ws2_32.dll + kernel32.dll 堆分配）
  posix.tess    Linux x86-64 后端（libc.so.6，select 由 poll 实现）
tests/
  net_win_test.tess     Windows 后端测试（本机实测通过）
  net_posix_test.tess   POSIX 后端测试（需在 Linux x86-64 上运行）
examples/
  win/     Windows 后端示例（TCP 回显服务端/客户端、UDP 回环）
  posix/   POSIX 后端示例（同上）
```

## 平台与导入方式

Tess 的 `extern "库名"` 是编译期静态绑定（Windows 为 `ws2_32.dll`，Linux 为 `libc.so.6`），且语言没有条件编译，
因此库提供 **API 完全一致的平台双入口**，按运行平台选择导入路径：

```tess
// Windows x86-64
import "lib/net/win.tess" as net;

// Linux x86-64
import "lib/net/posix.tess" as net;
```

- Windows 后端已在本机（Windows 11 x64, tessc 0.6.2.0）完成全量实测。
- POSIX 后端按 Linux x86-64 / glibc 结构布局与 ABI 编写，并通过 `tessc check` 与 MIR 降级校验，
  **未在 Linux 宿主上实际运行验证**，请在 Linux 环境执行 `tessc test tests/net_posix_test.tess` 复核。

## 快速开始

### TCP 客户端

```tess
import "lib/net/win.tess" as net;

fn main() -> Result<Unit, Error> {
    var stream = net::tcp_connect_timeout("127.0.0.1", 9000, 5000)?;
    stream.write_all_text("hello")?;
    stream.shutdown(net::Shutdown::Write)?;
    let reply = stream.read_exact_timeout(5, 5000)?;
    print(format("reply: {}", net::bytes_to_string(reply)));
    stream.close();
    return ok(());
}
```

### TCP 服务端

```tess
import "lib/net/win.tess" as net;

fn main() -> Result<Unit, Error> {
    var listener = net::tcp_listen("127.0.0.1", 9000)?;
    print(format("listening on {}", net::addr_to_string(listener.local_addr())));
    var client = listener.accept_timeout(30000)?;
    let data = client.read_timeout(4096, 30000)?;
    client.write_all(data)?;
    client.close();
    listener.close();
    return ok(());
}
```

### UDP

```tess
import "lib/net/win.tess" as net;

fn main() -> Result<Unit, Error> {
    var a = net::udp_bind("127.0.0.1", 0)?;
    var b = net::udp_bind("127.0.0.1", 0)?;
    a.send_to(net::string_to_bytes("ping"), "127.0.0.1", b.local_addr().port)?;
    let dgram = b.recv_from_timeout(1024, 3000)?;
    print(format("from {}: {}", net::addr_to_string(dgram.from), net::bytes_to_string(dgram.data)));
    a.close();
    b.close();
    return ok(());
}
```

完整示例见 `examples/win/`、`examples/posix/`：

```bash
tessc run examples/win/tcp_echo_server.tess -- 9000
tessc run examples/win/tcp_echo_client.tess -- 127.0.0.1 9000 "hello"
tessc run examples/win/udp_echo.tess
```

## API 参考

> 以下签名在 `win.tess` 与 `posix.tess` 中完全一致。`timeout_ms < 0` 表示无限阻塞；`timeout_ms >= 0` 表示毫秒级超时。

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

### 顶层函数

| 函数 | 说明 |
| --- | --- |
| `resolve(host: String, port: Int) -> Result<[SocketAddr], Error>` | `getaddrinfo` 解析主机名/数字地址（IPv4 + IPv6） |
| `tcp_connect(host: String, port: Int) -> Result<TcpStream, Error>` | 阻塞建立 TCP 连接 |
| `tcp_connect_timeout(host: String, port: Int, timeout_ms: Int) -> Result<TcpStream, Error>` | 带连接超时的 TCP 连接（非阻塞 connect + 可写等待 + `SO_ERROR` 检查） |
| `tcp_listen(host: String, port: Int) -> Result<TcpListener, Error>` | 监听 TCP 端口（默认 backlog 128，自动开启 `SO_REUSEADDR`）。`host` 为空或 `"0.0.0.0"` 时监听全部 IPv4 地址；端口 `0` 为随机分配 |
| `tcp_listen_with_backlog(host: String, port: Int, backlog: Int) -> Result<TcpListener, Error>` | 指定 backlog 的监听 |
| `udp_bind(host: String, port: Int) -> Result<UdpSocket, Error>` | 绑定 UDP 端口（`host` 为空或 `"0.0.0.0"` 绑定全部 IPv4 接口；端口 `0` 随机分配） |
| `udp_connect(host: String, port: Int) -> Result<UdpSocket, Error>` | 创建已连接远端的 UDP 套接字 |
| `addr_to_string(addr: SocketAddr) -> String` | 格式化为 `ip:port`（IPv6 自动加方括号） |
| `string_to_bytes(text: String) -> [UInt8]` | 字符串按 UTF-8 字节转字节数组 |
| `bytes_to_string(bytes: [UInt8]) -> String` | 字节数组按 UTF-8 解码（非法字节序列替换为 U+FFFD） |

### `TcpListener` 方法

| 方法 | 说明 |
| --- | --- |
| `local_addr(self: &Self) -> SocketAddr` | 实际监听地址（端口 0 时为系统分配端口） |
| `is_closed(self: &Self) -> Bool` | 是否已关闭 |
| `accept(self: &Self) -> Result<TcpStream, Error>` | 阻塞接受连接 |
| `accept_timeout(self: &Self, timeout_ms: Int) -> Result<TcpStream, Error>` | 带超时接受连接 |
| `set_nonblocking(self: &Self, enabled: Bool) -> Result<Unit, Error>` | 设置非阻塞模式 |
| `close(self: &var Self) -> Unit` | 关闭监听器（幂等，需 `var` 绑定） |

### `TcpStream` 方法

| 方法 | 说明 |
| --- | --- |
| `local_addr(self: &Self) -> SocketAddr` / `peer_addr(self: &Self) -> SocketAddr` | 本地 / 对端地址 |
| `is_closed(self: &Self) -> Bool` | 是否已关闭 |
| `read(self: &Self, max_len: Int) -> Result<[UInt8], Error>` | 阻塞读取最多 `max_len` 字节；返回空数组表示对端有序关闭 |
| `read_timeout(self: &Self, max_len: Int, timeout_ms: Int) -> Result<[UInt8], Error>` | 带超时读取 |
| `read_exact(self: &Self, len: Int) -> Result<[UInt8], Error>` | 阻塞读取恰好 `len` 字节（对端提前关闭返回 `closed:` 错误） |
| `read_exact_timeout(self: &Self, len: Int, timeout_ms: Int) -> Result<[UInt8], Error>` | 带整体超时读取恰好 `len` 字节 |
| `write(self: &Self, data: [UInt8]) -> Result<Int, Error>` | 阻塞发送一次，返回实际发送字节数 |
| `write_timeout(self: &Self, data: [UInt8], timeout_ms: Int) -> Result<Int, Error>` | 带超时发送一次 |
| `write_all(self: &Self, data: [UInt8]) -> Result<Unit, Error>` | 阻塞发送全部字节 |
| `write_all_timeout(self: &Self, data: [UInt8], timeout_ms: Int) -> Result<Unit, Error>` | 带整体超时发送全部字节 |
| `write_text(self: &Self, text: String) -> Result<Int, Error>` | 发送字符串（UTF-8） |
| `write_all_text(self: &Self, text: String) -> Result<Unit, Error>` | 发送全部字符串（UTF-8） |
| `read_text(self: &Self, max_len: Int) -> Result<String, Error>` / `read_text_timeout(...)` | 读取并按 UTF-8 解码为字符串 |
| `shutdown(self: &Self, mode: Shutdown) -> Result<Unit, Error>` | 半关闭（Read / Write / Both） |
| `set_nodelay(self: &Self, enabled: Bool) -> Result<Unit, Error>` | 设置 `TCP_NODELAY` |
| `set_keepalive(self: &Self, enabled: Bool) -> Result<Unit, Error>` | 设置 `SO_KEEPALIVE` |
| `set_nonblocking(self: &Self, enabled: Bool) -> Result<Unit, Error>` | 设置非阻塞模式 |
| `close(self: &var Self) -> Unit` | 关闭连接（幂等，需 `var` 绑定） |

### `UdpSocket` 方法

| 方法 | 说明 |
| --- | --- |
| `local_addr(self: &Self) -> SocketAddr` | 本地绑定地址 |
| `is_closed(self: &Self) -> Bool` | 是否已关闭 |
| `send_to(self: &Self, data: [UInt8], host: String, port: Int) -> Result<Int, Error>` | 发送数据报到目标地址（每次调用解析目标） |
| `send_to_timeout(self: &Self, data: [UInt8], host: String, port: Int, timeout_ms: Int) -> Result<Int, Error>` | 带超时发送数据报 |
| `recv_from(self: &Self, max_len: Int) -> Result<Datagram, Error>` | 阻塞接收并返回来源地址 |
| `recv_from_timeout(self: &Self, max_len: Int, timeout_ms: Int) -> Result<Datagram, Error>` | 带超时接收并返回来源地址 |
| `connect(self: &Self, host: String, port: Int) -> Result<Unit, Error>` | 将套接字连接到固定远端 |
| `send(self: &Self, data: [UInt8]) -> Result<Int, Error>` / `send_timeout(...)` | 在已连接套接字上发送 |
| `recv(self: &Self, max_len: Int) -> Result<[UInt8], Error>` / `recv_timeout(...)` | 在已连接套接字上接收 |
| `set_broadcast(self: &Self, enabled: Bool) -> Result<Unit, Error>` | 设置 `SO_BROADCAST` |
| `set_reuse_addr(self: &Self, enabled: Bool) -> Result<Unit, Error>` | 设置 `SO_REUSEADDR` |
| `set_nonblocking(self: &Self, enabled: Bool) -> Result<Unit, Error>` | 设置非阻塞模式 |
| `close(self: &var Self) -> Unit` | 关闭套接字（幂等，需 `var` 绑定） |

## 错误处理

所有失败路径返回 `err(Error::new(message))`，`message` 采用 `类别: 细节` 前缀约定，便于上层分支判断：

| 类别前缀 | 含义 | 判定函数 |
| --- | --- | --- |
| `timeout:` | 操作超时 | `net::is_timeout(msg)` |
| `connection refused:` | 连接被拒绝 | `net::is_connection_refused(msg)` |
| `connection reset:` | 连接被重置/中断 | `net::is_connection_reset(msg)` |
| `address already in use:` | 地址被占用 | `net::is_address_in_use(msg)` |
| `host not found:` | 域名解析失败 | `net::is_host_not_found(msg)` |
| `permission denied:` | 权限不足 | `net::is_permission_denied(msg)` |
| `closed:` | 句柄已关闭或对端有序关闭 | `net::is_closed(msg)` |
| `would block:` | 非阻塞模式下暂不可用 | `net::is_would_block(msg)` |
| `invalid argument:` | 参数非法（端口越界、空主机、长度非法等） | `net::is_invalid_argument(msg)` |
| `network unreachable:` | 网络/主机不可达 | `net::is_error_kind(msg, "network unreachable")` |
| `temporary failure:` | DNS 临时失败 | `net::is_error_kind(msg, "temporary failure")` |
| `message too long:` | 数据报过大 | `net::is_error_kind(msg, "message too long")` |
| `out of memory:` | 原生内存分配失败 | `net::is_error_kind(msg, "out of memory")` |
| `socket error:` | 其他系统错误 | — |

消息尾部保留平台原始错误码（Windows `os=...`，Linux `errno=...` / `eai=...`），便于排查。

示例：

```tess
let r = client.read_timeout(1024, 200);
match (r) {
    case ok(data) => {
        // 处理数据
    }
    case err(e) => {
        if (net::is_timeout(e.message)) {
            print("read timed out");
        } else {
            eprintln(e.message);
        }
    }
}
```

## 使用注意

1. **显式关闭**：Tess 无析构函数，`TcpListener` / `TcpStream` / `UdpSocket` 必须在用完后调用 `close(&var handle)`。
   `close` 为幂等操作（重复调用安全），且关闭后使用句柄会返回 `closed:` 错误。请声明为 `var` 绑定再调用。
2. **值语义与句柄**：Tess 结构体赋值/传参按值复制，但底层操作系统句柄是同一整数。请避免复制句柄结构体后分别关闭。
3. **超时语义**：`timeout_ms < 0` 无限阻塞；`>= 0` 使用 `select`（Windows）/ `poll`（Linux）等待；
   `read_exact_timeout` / `write_all_timeout` 按**整体截止时间**计算剩余超时；`timeout_ms == 0` 为立即超时判定。
4. **字节与文本**：网络数据以 `[UInt8]` 表达，二进制安全；`bytes_to_string` / `read_text` 按 UTF-8 解码，非法序列替换为 U+FFFD。
   `String` 与字节互转使用 `string_to_bytes` / `bytes_to_string`。
5. **单线程模型**：Tess 当前为单线程，库接口均为同步阻塞式；示例与测试利用 TCP listen backlog 在单线程内完成回环连接。
6. **地址选择**：`tcp_connect` / `tcp_listen` / `udp_*` 优先使用 IPv4 地址，失败时回退 IPv6；
   监听通配地址请使用 `""` 或 `"0.0.0.0"`（IPv4）；IPv6 通配请用 `"::"`。
7. **长度上限**：收发缓冲区单次上限 `MAX_BUFFER_SIZE = 16 MiB`，超出返回 `invalid argument:`。
8. **POSIX 说明**：Linux 后端使用 `poll` 实现等待，发送带 `MSG_NOSIGNAL` 避免写入已关闭连接触发 `SIGPIPE`；
   结构布局按 Linux x86-64 glibc（`addrinfo` 的 `ai_addr` 偏移 24、`AF_INET6=10` 等）。仅支持 Linux x86-64 宿主。

## 开发与验证

```bash
# Windows 本机全量验证
tessc check lib/net/win.tess
tessc check tests/net_win_test.tess
tessc fmt --check lib tests examples
tessc test tests/net_win_test.tess

# 示例端到端
tessc run examples/win/tcp_echo_server.tess -- 9000
tessc run examples/win/tcp_echo_client.tess -- 127.0.0.1 9000 "hello"
tessc run examples/win/udp_echo.tess

# Linux x86-64 宿主（需在 Linux 上执行）
tessc check lib/net/posix.tess
tessc test tests/net_posix_test.tess
tessc run examples/posix/udp_echo.tess
```

参考文档：`X:\Project.Github\delly-net\Tess\doc\开发手册\Tess开发手册-v0.6.2.md`（v0.6.2）。
