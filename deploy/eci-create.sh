#!/usr/bin/env bash
# 使用阿里云 CLI 创建运行 v2ray 的 ECI 实例（示例，按需修改）
#
# 依赖：aliyun CLI（已配置 AccessKey 和默认地域），jq 可选
# 用法：
#   export SECURITY_GROUP_ID=sg-xxx
#   export VSWITCH_ID=vsw-xxx
#   export IMAGE=registry.cn-hangzhou.aliyuncs.com/your-namespace/v2ray:v5.53.0
#   export V2RAY_CONFIG="$(cat config/server.example.json)"   # 可选，默认用 server.example.json
#   ./deploy/eci-create.sh
set -euo pipefail

: "${SECURITY_GROUP_ID:?请设置 SECURITY_GROUP_ID}"
: "${VSWITCH_ID:?请设置 VSWITCH_ID}"
: "${IMAGE:?请设置 IMAGE，例如 registry.cn-hangzhou.aliyuncs.com/your-namespace/v2ray:v5.53.0}"

REGION="${REGION:-cn-hangzhou}"
CONTAINER_GROUP_NAME="${CONTAINER_GROUP_NAME:-v2ray}"
CPU="${CPU:-1}"
MEMORY="${MEMORY:-2}"
PORT="${PORT:-10086}"
EIP_BANDWIDTH="${EIP_BANDWIDTH:-5}"
AUTO_CREATE_EIP="${AUTO_CREATE_EIP:-true}"
# 也可以指向自定义配置文件：V2RAY_CONFIG="$(cat /path/to/config.json)"
if [ -z "${V2RAY_CONFIG:-}" ]; then
  V2RAY_CONFIG="$(cat "$(dirname "$0")/../config/server.example.json")"
fi

if printf '%s' "$V2RAY_CONFIG" | grep -q '00000000-0000-0000-0000-000000000000'; then
  echo "警告：V2RAY_CONFIG 仍包含示例 UUID，请先在 config/server.example.json 或环境变量中替换为真实 UUID。" >&2
fi

echo "正在创建 ECI 实例 ${CONTAINER_GROUP_NAME}（${IMAGE}）..."
aliyun eci CreateContainerGroup \
  --region "${REGION}" \
  --ContainerGroupName "${CONTAINER_GROUP_NAME}" \
  --SecurityGroupId "${SECURITY_GROUP_ID}" \
  --VSwitchId "${VSWITCH_ID}" \
  --Cpu "${CPU}" \
  --Memory "${MEMORY}" \
  --RestartPolicy Always \
  --AutoCreateEip "${AUTO_CREATE_EIP}" \
  --EipBandwidth "${EIP_BANDWIDTH}" \
  --Container.1.Name v2ray \
  --Container.1.Image "${IMAGE}" \
  --Container.1.ImagePullPolicy Always \
  --Container.1.Cpu "${CPU}" \
  --Container.1.Memory "${MEMORY}" \
  --Container.1.Port.1.Port "${PORT}" \
  --Container.1.Port.1.Protocol TCP \
  --Container.1.EnvironmentVar.1.Key V2RAY_CONFIG \
  --Container.1.EnvironmentVar.1.Value "${V2RAY_CONFIG}"

echo
echo "创建完成。查看公网 IP："
echo "  aliyun eci DescribeContainerGroups --region ${REGION} --ContainerGroupName ${CONTAINER_GROUP_NAME} --withEvent true"
echo "查看日志："
echo "  aliyun eci DescribeContainerLog --region ${REGION} --ContainerGroupId <ContainerGroupId> --ContainerName v2ray"
echo "注意：请确认安全组 ${SECURITY_GROUP_ID} 已放行 TCP ${PORT} 端口的入方向流量。"
