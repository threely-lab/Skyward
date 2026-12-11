# Skyward for fnOS

Skyward 客户端的 fnOS 形态（`.fpk`）。使用 Skyward 仓库自带的 mihomo 内核，以非 root 包用户运行，通过统一网关 `/app/skyward` 提供完整操作面板：

- 订阅导入与管理（独立使用，不依赖本机已有 mihomo）
- 策略组切换、节点搜索与延迟排序、单节点/批量测速、代理模式切换
- 连接与规则查看、单条连接断开
- 配置 YAML 查看/编辑、导出与恢复
- 内核日志、出口 IP 检测、WebRTC 泄露自检

sidecar（17890）与现有的 `~/.config/mihomo` 实例**不受影响**，本应用使用独立的数据目录和 `127.0.0.1:7892` 端口。

## 包结构

```
fnos/
├── manifest               # appname=skyward, platform=x86/arm 由 CI 改写
├── ICON.PNG / ICON_256.PNG
├── config/
│   ├── privilege          # run-as=package
│   └── resource
├── cmd/                    # 完整生命周期脚本，install_init 为空操作
├── wizard/                 # install / upgrade / uninstall / config
└── app/
    ├── config.template.yaml
    ├── server.py           # 统一网关 Socket 服务：面板 + 订阅 + API 转发
    ├── www/index.html      # 操作面板
    ├── ui/                 # 桌面入口图标
    ├── lib/                # CI 打入的 PyYAML，不依赖系统包
    └── core/mihomo         # 由 CI 编译后放入，不提交
```

运行时数据位于 `TRIM_PKGVAR`（`/vol1/@appdata/skyward`）：

- `config.yaml`：首次安装时从模板复制，之后由应用管理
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

内核来自子模块 `core/Clash.Meta` 的根目录 `main.go`，构建标签 `with_gvisor` 与 `build_config.yaml` 保持一致。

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

这个应用**不依赖本机已有的 mihomo**：面板顶部的「订阅」输入框接受 Clash 订阅链接（也支持 `clash://install-config?url=...`），应用自己拉取、解析并写入 `TRIM_PKGVAR/config.yaml`，然后让内核热加载。配置会强制使用 `mixed-port 7892`、控制器 `127.0.0.1:19092`，关闭 TUN/redir/tproxy，DNS 改用 normal 模式，避免与 NAS 上其他实例冲突。

使用步骤：

1. 打开 `/app/skyward`，在「订阅」里填入你自己的订阅链接，点「导入并应用」
2. 在「策略组」里选择节点、测速；「代理模式」切到规则或全局
3. 让需要使用代理的工具把流量交给 `127.0.0.1:7892`，例如：
   ```bash
   export https_proxy=http://127.0.0.1:7892
   export http_proxy=http://127.0.0.1:7892
   ```
   OpenClaw / OpenCode 这类直接安装的工具，可以写进 `~/.config/environment.d/` 后重启对应服务
4. 「订阅」里的「更新订阅」按钮会按已保存的链接重新拉取并应用，不用重新粘贴
5. 「自检与维护」里可以直接编辑/导出/恢复 YAML，查看内核日志，并对比直连与代理出口 IP、检查 WebRTC 本地地址。保存编辑或恢复配置时同样会强制收敛到 7892 / 19092，避免端口冲突

面板上的「从本机 mihomo 导入」只是可选的快捷入口，读取 `/home/liyang/.config/mihomo/config.yaml` 并改写端口；不用它也能完整工作。两个导入接口都要求网关转发的 `X-Trim-Isadmin: true`，仅管理员可用。

面板通过统一网关访问，复用 NAS 登录态；所有 mihomo API 请求由 `server.py` 转发到本机 `127.0.0.1:19092`，控制器不暴露到局域网。

## 平台限制

客户端的 TUN 模式、系统代理接管、DNS 劫持/fake-ip、Android 分应用代理依赖 root 或 `CAP_NET_ADMIN`，fnOS fpk 应用以非 root 包用户运行，无法提供这些能力。因此这里的分流是"流量进入 7892 端口后按规则分流"，不能无感接管没有设置代理的程序。

## 后续工作

- 把 `flclash-config/server/flclash-server.js` 的订阅与分流编排搬进应用（订阅链接更新、节点治理）
- 配置签名证书后提交开发者中心审核上架
