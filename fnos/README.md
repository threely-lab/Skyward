# Skyward for fnOS

一个最小可安装的飞牛 fnOS 应用骨架（`.fpk`）。当前版本只做三件事：

1. 从 Skyward 仓库自带的 `core/Clash.Meta` 子模块编译 mihomo 内核；
2. 以非 root 包用户安装、启动、停止内核；
3. 通过统一网关 `/app/skyward` 提供操作面板：策略组切换、节点测速、连接管理、规则查看、模式切换。

sidecar（17890）与现有的 `~/.config/mihomo` 实例**不受影响**，本应用使用独立的数据目录和 127.0.0.1:7892 端口。

## 包结构

```
fnos/
├── manifest               # appname=skyward, platform=x86/arm 由 CI 改写
├── ICON.PNG / ICON_256.PNG
├── config/
│   ├── privilege          # run-as=package
│   └── resource
├── cmd/
│   ├── install_init       # 首次安装复制默认配置
│   └── main               # start / stop / status
├── wizard/install
└── app/
    ├── config.template.yaml
    ├── server.py          # 统一网关 Unix Socket 上的静态服务
    ├── www/index.html     # 操作面板（mihomo API 轮询）
    ├── ui/                # 桌面入口图标
    └── core/mihomo        # 由 CI 编译后放入，不提交
```

运行时数据位于 `TRIM_PKGVAR`（`/vol1/1000/@appdata/skyward`）：

- `config.yaml`：首次安装时从模板复制，之后由应用管理
- `core.pid` / `web.pid` / `core.log` / `web.log`

默认配置监听 `127.0.0.1:7892`（mixed-port），控制器 `127.0.0.1:19092`（避开主 mihomo 占用的 9090），仅本机可用，不暴露到局域网。

## 构建

**不要在本机编译**。构建全部在 GitHub Actions 完成：

- 手动触发 `.github/workflows/build-fnos-fpk.yaml`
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

## 面板说明

面板通过统一网关访问，复用 NAS 登录态；所有 mihomo API 请求由 `server.py` 转发到本机 `127.0.0.1:19092`，控制器不暴露到局域网。

面板上的"导入当前 mihomo 配置"会读取 `/home/liyang/.config/mihomo/config.yaml`，把端口改写为 7892 / 19092 后写入应用数据目录，并通过 `PUT /configs` 让内核热加载。该接口要求网关转发的 `X-Trim-Isadmin: true`，仅管理员可用。

## 后续工作

- 把 `flclash-config/server/flclash-server.js` 的订阅与分流编排搬进应用（订阅链接更新、节点治理）
- 配置签名证书后提交开发者中心审核上架
