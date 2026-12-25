# Skyward for fnOS

Skyward 客户端的 fnOS 形态（`.fpk`）。使用 Skyward 仓库自带的 mihomo 内核，以非 root 包用户运行，通过统一网关 `/app/skyward` 提供完整操作面板：

- 订阅导入与管理（独立使用，不依赖本机已有 mihomo）
- 策略组切换、节点搜索与延迟排序、单节点/批量测速、代理模式切换
- 连接与规则查看、单条连接断开
- 配置 YAML 查看/编辑、导出与恢复
- 内核日志、出口 IP 检测、WebRTC 泄露自检

sidecar（17890）与现有的 `~/.config/mihomo` 实例**不受影响**，本应用使用独立的数据目录和 `127.0.0.1:7892` 端口。

## 手动启停

每次启动应用时只启动面板和控制服务。管理员在「仪表盘 → 网络控制」点击「开启代理」后，mihomo 才会监听本机代理端口。TUN 默认选中，关闭后保留本机代理。开关选择独立于订阅保存。「关闭代理」会停止内核并撤销路由，面板仍可管理订阅。代理关闭时保存的配置下次手动开启时生效。

## 订阅分流脚本

管理员导入订阅后，在「配置 → 分流脚本」中填入 JavaScript，勾选「启用脚本」并保存。同步函数 `main(config)` 接收新下载的 Clash 配置，必须返回完整配置对象。可修改 `rules`、`proxy-groups` 和 `rule-providers`。脚本运行在独立的 QuickJS 进程中，不提供网络、文件或 Node.js API。

脚本按完整订阅链接保存。再次导入同一链接或更新订阅时，Skyward 从原始订阅重新生成配置，启用脚本时使用规则模式。取消勾选后保存会重新下载原订阅并保留脚本文本。手动编辑 YAML 的修改会被下次订阅更新覆盖。

## 包结构

```
fnos/
├── manifest               # appname=skyward, platform=x86/arm 由 CI 改写
├── ICON.PNG / ICON_256.PNG
├── config/
│   ├── privilege          # root lifecycle, long-running services drop privileges
│   └── resource
├── cmd/                    # 完整生命周期脚本，install_init 为空操作
├── wizard/                 # install / upgrade / uninstall / config
└── app/
    ├── config.template.yaml
    ├── server.py           # 统一网关 Socket 服务：面板 + 订阅 + API 转发
    ├── policy_worker.py    # 执行订阅分流脚本
    ├── www/index.html      # 操作面板
    ├── ui/                 # 桌面入口图标
    ├── lib/                # CI 打入的 PyYAML，不依赖系统包
    └── core/mihomo         # 由 CI 编译后放入，不提交
```

运行时数据位于 `TRIM_PKGVAR`，通常为所选存储空间的 `@appdata/skyward`：

- `config.yaml`：首次安装时从模板复制，之后由应用管理
- `controller.secret`：本机控制器随机认证密钥
- `app.sock`：实际 Socket 位于运行时数据目录，应用目录通过符号链接提供网关入口
- `core.pid` / `web.pid` / `core.log` / `web.log`

默认配置监听 `127.0.0.1:7892`（mixed-port），控制器 `127.0.0.1:19092`（避开主 mihomo 占用的 9090），仅本机可用，不暴露到局域网。

## 面板操作

- 支持手机单列布局与桌面双列布局，连接和规则表格在各自区域内横向滚动。
- 节点可按名称或类型搜索、按延迟排序；「测速本组」最多同时测试 4 个节点，可随时停止。搜索后只测试搜索结果。
- 切换节点后立即更新选中状态；代理模式通过 mihomo 的 `PATCH /configs` 接口切换。
- 订阅导入、配置保存与节点切换期间会禁用冲突操作；成功和失败提示独立于自动刷新显示。
- 面板每 8 秒刷新，页面隐藏时暂停；部分接口失败时保留其余可读取的数据，并标明未更新状态。
- 配置、日志和出口检测位于页面底部的「自检与维护」中，展开后即可操作。

## 构建

**不要在本机编译**。构建全部在 GitHub Actions 完成：

- 手动触发 `.github/workflows/build-fnos-fpk.yaml`
- 打包前自动验证网关模式切换、手机/桌面面板交互，并上传三种宽度的预览截图
- 触发时可填 `version`（如 `1.0.2`），留空则用 `fnos/manifest` 中的版本；升级必须递增版本号
- 矩阵产出 `amd64`（x86）与 `arm64`（arm）两个安装包，文件名含版本号
- 配置了签名密钥后自动产出正式签名包，否则产出未签名调试包（`--nosign`，不能上架）
- 安装位置由 fnOS 管理，manifest 不强制迁移到系统分区；root 生命周期权限由 `config/privilege` 声明，网关 Socket 通过符号链接连接到运行时数据目录
- 升级脚本通过 fnOS 的临时升级目录保留运行数据，安装位置变化时继续使用原订阅、配置与缓存

内核来自子模块 `core/Clash.Meta` 的根目录 `main.go`，构建标签 `with_gvisor` 与 `build_config.yaml` 保持一致。

### Rust 内核

打包默认使用 `threely-lab/skyward-core` 的 Rust 重写版（`core=rust`，可用 `core=go` 回退到 mihomo）：CI 用 `ubuntu-latest` 与 `ubuntu-24.04-arm` 分别编译两个架构，产物文件名带 `-rust`。面板会自动识别内核（`/api/status` 的 `coreKind`），页脚显示 `skyward-core`。

与 Go 版相比，Rust 内核目前的边界：

- TUN 由内核自己创建 `/dev/net/tun`，用表 2022 的策略路由接管**本机 IPv4** 流量，并在停止时撤销；IPv6 暂未接管。
- 支持 SS、SSR、VMess、VLESS、Trojan、Hysteria2、TUIC、Snell、HTTP、SOCKS5 等出站，具体以 `skyward-core` 的 ROADMAP 为准；规则引擎覆盖常用类型，fake-ip 与 DoH/DoT 尚未实现。
- 测速接口（`/proxies/<name>/delay`）、连接总计与单条连接断开已对齐 mihomo，面板可直接使用。

切换内核不需要卸载应用：新版 `core/` 下只放一个二进制，升级包会替换它；数据目录、订阅与配置保持原样。

### 签名配置

签名私钥和证书只放在 GitHub Actions Secrets，不进仓库：

1. 在独立目录生成私钥与 CSR：
   ```bash
   openssl req -new -newkey rsa:2048 -nodes \
     -keyout developer.key -out developer.csr \
     -subj "/CN=fnOS Development/O=fnOS/OU=P1"
   chmod 600 developer.key
   ```
2. 在飞牛开发者中心上传 `developer.csr`，下载签发后的 `developer.crt`
3. 在仓库 Settings → Secrets and variables → Actions 添加两个 secret：
   - `FNPACK_KEY`：私钥 `developer.key` 全文
   - `FNPACK_CRT`：证书 `developer.crt` 全文

触发时勾选 `require_sign` 可强制校验：缺少上述 secret 会直接失败，避免误产出调试包。私钥泄露或注销后必须重新生成，不能复用。

## 安装与验证

从 Actions 下载对应架构的 `.fpk`，在 fnOS 应用中心选择本地安装，或用 `appcenter-cli`：

```bash
appcenter-cli install skyward-<version>-<arch>.fpk
```

从无签名包升级到签名包时，如果应用中心提示签名不一致，先卸载当前版本再安装新版本（应用数据目录会保留）。后续同签名版本可直接升级。

安装后打开 `/app/skyward`，应显示"内核运行中"。也可在 NAS 上验证：

```bash
curl -x http://127.0.0.1:7892 https://www.google.com -I
```

## 独立使用

这个应用**不依赖本机已有的 mihomo**：面板顶部的「订阅」输入框接受 Clash 订阅链接（也支持 `clash://install-config?url=...`），应用自己拉取、解析并写入 `TRIM_PKGVAR/config.yaml`，然后让内核热加载。配置会强制使用 `mixed-port 7892`、IPv6、带随机密钥的控制器 `127.0.0.1:19092` 和 TUN 模式；`redir`/`tproxy` 关闭。mihomo 仅以包用户运行并持有 `CAP_NET_ADMIN`，面板服务也以包用户运行，网关 socket 只允许 `www-data` 组访问。

使用步骤：

1. 打开 `/app/skyward`，在「订阅」里填入你自己的订阅链接，点「导入并应用」
2. 在「策略组」里选择节点、测速；「代理模式」切到规则或全局
3. TUN 会自动接管 NAS 宿主机的公网 IPv4/IPv6 流量，并按「代理模式」分流；`include-interface: [lo]` 限定为宿主机产生的流量。管理网段、回环、链路本地、组播和本地 IPv6 范围保持直连，Docker 转发流量不在接管范围。应用仍可显式使用 `127.0.0.1:7892`，例如：
   ```bash
   export https_proxy=http://127.0.0.1:7892
   export http_proxy=http://127.0.0.1:7892
   ```
   OpenClaw / OpenCode 这类直接安装的工具，可以写进 `~/.config/environment.d/` 后重启对应服务
4. 「订阅」里的「更新订阅」按钮会按已保存的链接重新拉取并应用，不用重新粘贴
5. 「自检与维护」里可以直接编辑/导出/恢复 YAML，查看内核日志，并对比直连与代理出口 IP、检查 WebRTC 本地地址。保存编辑或恢复配置时同样会强制收敛到 7892 / 19092，避免端口冲突

面板上的「从本机 mihomo 导入」只是可选的快捷入口，读取 `/home/liyang/.config/mihomo/config.yaml` 并改写端口；不用它也能完整工作。两个导入接口都要求网关转发的 `X-Trim-Isadmin: true`，仅管理员可用。

面板通过统一网关访问，复用 NAS 登录态；所有 mihomo API 请求由 `server.py` 转发到本机 `127.0.0.1:19092`，控制器不暴露到局域网。

## 权限与回滚

fnOS 以 root 执行应用生命周期脚本；启动时再将 mihomo 降权为包用户，仅保留 `CAP_NET_ADMIN`，bounding set 也只包含该 capability。面板进程移除全部 Linux capabilities 并启用 `no-new-privs`。配置文件编辑、订阅导入和恢复都会重新应用 TUN 与路由保护项，并移除额外 listeners、iptables 和系统校时配置。

停止 Skyward 会停止 mihomo 并撤销其 TUN 路由。若启动后宿主机网络异常，可从 fnOS 应用中心停止 Skyward；不要手动清空系统路由或防火墙规则。此版本不接管 Docker 容器转发流量，也不修改 NAS 全局 DNS 设置；域名解析仍使用 fnOS 当前 DNS 配置。

## 后续工作

- 把 `flclash-config/server/flclash-server.js` 的订阅与分流编排搬进应用（订阅链接更新、节点治理）
- 配置签名证书后提交开发者中心审核上架
