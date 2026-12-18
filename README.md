# v2ray_image

用于构建 **v2ray（v2fly/v2ray-core）** Docker 镜像的仓库。镜像面向 **阿里云 ECI（弹性容器实例）** 运行场景设计：体积小、以非 root 用户运行、不依赖特权模式、日志输出到 stdout、支持通过环境变量或挂载文件注入配置。

- 基础镜像：`alpine:3.22`
- v2ray-core：默认 `v5.53.0`（构建时从官方 GitHub Release 下载并校验 SHA256）
- 架构：支持 `linux/amd64`、`linux/arm64`
- 镜像默认用户：`v2ray`（UID/GID `10001`）

## 目录结构

```
.
├── Dockerfile                 # 多阶段构建：下载校验 v2ray → alpine 运行时
├── Makefile                   # 本地构建 / 多架构推送 / 冒烟测试
├── scripts/
│   └── entrypoint.sh          # 配置解析 + 校验 + 启动 v2ray
├── config/
│   ├── config.json            # 默认配置（socks 0.0.0.0:1080 → freedom）
│   └── server.example.json    # 服务端配置示例（vmess 入站，含示例 UUID）
├── deploy/
│   ├── eci-create.sh          # aliyun CLI 创建 ECI 实例示例
│   └── ack-deployment.yaml    # ACK / ASK 部署示例（Secret + Deployment + Service）
├── .github/workflows/
│   └── docker-build-push.yml  # tag 触发自动构建多架构并推 ACR
└── README.md
```

## 配置注入方式

容器启动时按以下优先级选择配置：

1. **环境变量 `V2RAY_CONFIG`**：支持直接传 JSON 或 base64 编码后的 JSON；
   - 当 `V2RAY_CONFIG_PATH`（默认 `/etc/v2ray/config.json`）所在目录可写时写入该路径，否则自动落到 `/tmp/v2ray-config.json`（适用于 `/etc/v2ray` 是只读挂载的情况）。
2. **已存在的配置文件**：`V2RAY_CONFIG_PATH` 指定的文件（默认 `/etc/v2ray/config.json`），适合通过 ECI 的 OSS/NAS 卷或 Kubernetes ConfigMap/Secret 挂载。
3. **镜像内置默认配置**：`/etc/v2ray/default-config.json`（来自 `config/config.json`，仅用于连通性验证，socks 端口 1080）。

启动前会自动执行 `v2ray test -c <config>` 校验，配置非法则直接退出并打印错误。最终以 `exec v2ray run -c <config>` 启动，信号可正确传递给 v2ray，日志输出到 stdout/stderr，便于 ECI 日志采集。

### 直接运行示例

```bash
# 使用内置默认配置
docker run --rm -p 1080:1080 registry.cn-hangzhou.aliyuncs.com/your-namespace/v2ray:latest

# 环境变量注入 JSON
docker run --rm -p 10086:10086 \
  -e V2RAY_CONFIG="$(cat config/server.example.json)" \
  registry.cn-hangzhou.aliyuncs.com/your-namespace/v2ray:latest

# 环境变量注入 base64
docker run --rm -e V2RAY_CONFIG="$(base64 < config/server.example.json)" \
  registry.cn-hangzhou.aliyuncs.com/your-namespace/v2ray:latest

# 挂载配置文件
docker run --rm -p 10086:10086 \
  -v "$PWD/config/server.example.json:/etc/v2ray/config.json:ro" \
  registry.cn-hangzhou.aliyuncs.com/your-namespace/v2ray:latest
```

> 注意：`config/server.example.json` 里的 UUID 是占位的 `00000000-...`，部署前必须替换为自己的 UUID（可用 `v2ray uuid` 生成）。真实配置和密钥不要提交到本仓库。

### 常用调试命令

```bash
# 查看版本
docker run --rm <image> version

# 校验某个配置文件
docker run --rm -v "$PWD/config.json:/tmp/config.json:ro" <image> test -c /tmp/config.json
```

## 本地构建与推送

依赖：Docker（启用 Buildx）。

```bash
# 构建本地单架构镜像（默认 linux/amd64）
make build

# 指定 ACR 仓库与平台
make build REGISTRY=registry.cn-hangzhou.aliyuncs.com NAMESPACE=your-ns IMAGE=v2ray PLATFORM=linux/amd64

# 冒烟测试（版本、默认配置、环境变量注入）
make test

# 登录 ACR
make login REGISTRY=registry.cn-hangzhou.aliyuncs.com

# 构建多架构（linux/amd64,linux/arm64）并推送 :<版本> 和 :latest
make push REGISTRY=registry.cn-hangzhou.aliyuncs.com NAMESPACE=your-ns IMAGE=v2ray

# 升级 v2ray-core 版本
make push V2RAY_VERSION=v5.53.0 REGISTRY=... NAMESPACE=... IMAGE=v2ray

# 国内网络下载 GitHub 慢时，可指定下载代理前缀（保留结尾斜杠）
make push GITHUB_PROXY=https://ghfast.top/ REGISTRY=... NAMESPACE=... IMAGE=v2ray
```

生成的镜像地址为 `<REGISTRY>/<NAMESPACE>/<IMAGE>:<V2RAY_VERSION>` 以及 `:latest`。

> ACR 说明：如果使用 ACR **个人版**遇到多架构 manifest 不支持或不稳定，可改用 ACR 企业版，或把 `PLATFORMS` 改为单一架构分别构建并打 `-amd64` / `-arm64` 后缀 tag。

## GitHub Actions 自动构建

工作流：`.github/workflows/docker-build-push.yml`

- 触发：推送 `v*` 形式的 tag（如 `v5.53.0`），或在 Actions 页面手动触发并填写 `v2ray_version`。
- 行为：构建 `linux/amd64,linux/arm64` 镜像并推送到 ACR，tag 为 `<v2ray_version>` 与 `latest`。

需在仓库 Settings → Secrets and variables → Actions 配置：

| 名称 | 类型 | 说明 |
| --- | --- | --- |
| `ACR_REGISTRY` | Secret | ACR 访问域名（公网，GitHub Runner 使用），如 `registry.cn-hangzhou.aliyuncs.com` 或企业版 `xxx-registry.cn-hangzhou.cr.aliyuncs.com` |
| `ACR_NAMESPACE` | Secret | ACR 命名空间 |
| `ACR_USERNAME` | Secret | ACR 登录用户名 |
| `ACR_PASSWORD` | Secret | ACR 登录密码/访问凭证 |
| `GITHUB_PROXY` | Variable（可选） | GitHub 下载代理前缀，如 `https://ghfast.top/` |

## 部署到阿里云 ECI

### 方式一：aliyun CLI 创建 ECI 实例

参考 `deploy/eci-create.sh`（需先安装并配置好 `aliyun` CLI，以及准备好 VPC、vSwitch、安全组）：

```bash
export SECURITY_GROUP_ID=sg-xxx
export VSWITCH_ID=vsw-xxx
export IMAGE=registry.cn-hangzhou.aliyuncs.com/your-namespace/v2ray:v5.53.0
# 可选：export REGION=cn-hangzhou CONTAINER_GROUP_NAME=v2ray PORT=10086 V2RAY_CONFIG="$(cat config/server.example.json)"
./deploy/eci-create.sh
```

脚本默认会：

- 用 `Container.1.EnvironmentVar.1` 把 `V2RAY_CONFIG` 注入容器；
- 声明容器端口（默认 TCP 10086，需与配置里的入站端口一致）；
- 开启 `--AutoCreateEip true --EipBandwidth 5`，为实例自动分配公网 EIP（不需要公网入口可设 `AUTO_CREATE_EIP=false`）。

ECI 控制台手动创建时同理：填写镜像地址、设置环境变量 `V2RAY_CONFIG` 或挂载 OSS/NAS 卷到 `/etc/v2ray`、配置容器端口与公网 EIP。

### 方式二：ACK / ASK(ECI) 部署

```bash
# 修改 deploy/ack-deployment.yaml 中的镜像地址与 UUID 后：
kubectl apply -f deploy/ack-deployment.yaml

# 查看状态与日志
kubectl get pod -l app=v2ray
kubectl logs -f deploy/v2ray
```

示例中配置通过 Secret 挂载到 `/etc/v2ray/config.json`（只读），并带有 TCP 就绪/存活探针和 `LoadBalancer` Service（阿里云会创建 SLB）。

### ECI 运行注意事项

- **公网入口**：ECI 默认不分配公网 IP，需要公网访问时请开启 `AutoCreateEip`（或绑定已有 EIP / 通过 NAT 网关、SLB 暴露），并在**安全组**放行对应端口。
- **镜像拉取**：尽量把镜像推送到与 ECI 同地域的 ACR，拉取更快、更稳定；私有镜像需配置 ACR 免密拉取或镜像仓库凭证。
- **安全限制**：ECI 不支持 `privileged` 特权模式，本镜像以 UID 10001 非 root 运行，无需特权；入站端口请使用大于 1024 的端口。
- **配置热更新**：v2ray 不支持直接重载配置，修改配置后需要重启实例（环境变量方式改 ECI 配置重启，挂载方式需重启容器/Pod）。
- **日志**：v2ray 日志默认输出到 stdout/stderr，可在 ECI 控制台或 `aliyun eci DescribeContainerLog` 查看；如需落盘可在配置的 `log` 中设置，但 ECI 实例本地盘非持久化。
- **时区**：镜像已安装 `tzdata`，默认 `TZ=Asia/Shanghai`，可按需覆盖。
- **Geo 数据**：`geoip.dat` / `geosite.dat` 来自 v2ray 官方 release，随镜像版本一起更新，位于 `/usr/share/v2ray`（`V2RAY_LOCATION_ASSET`）。
- **安全提示**：优先使用 TLS（`streamSettings.security = "tls"`，并通过挂载注入证书与私钥）或其它加密传输方式；不要把真实节点配置、UUID、私钥提交到仓库；使用 `V2RAY_CONFIG` 环境变量时注意 ECI 控制台/API 对配置的可见性。

## 升级 v2ray-core

1. 修改 `Makefile` 中的 `V2RAY_VERSION`（以及 `Dockerfile` 的默认 `ARG V2RAY_VERSION`，供直接 `docker build` 使用）；
2. 更新 `config/server.example.json` 如遇配置格式变化；
3. `make test` 通过后 `make push` 推送新版本 tag。
