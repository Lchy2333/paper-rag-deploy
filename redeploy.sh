#!/usr/bin/env bash
# redeploy.sh —— 重新部署：拉最新代码 + 重建重启。
#
# 用法（在 deploy 仓目录下执行）：
#   ./redeploy.sh                  # 全量：拉 5 个仓 + 重建全部服务
#   ./redeploy.sh rag              # 只重建 rag（backend），并只拉对应仓
#   ./redeploy.sh agent fronted    # 只重建多个指定服务
#
# 可选服务：agent / rag / fronted / mcp（对应 paper-rag-agent / -backend / -fronted / -mcp）
# 分支由 deploy.conf 的 BRANCH 控制（dev / main）。
set -euo pipefail

DEPLOY_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$DEPLOY_DIR"

. "$DEPLOY_DIR/deploy.conf"
BRANCH="${BRANCH:-dev}"
DEPLOY_BRANCH="${DEPLOY_BRANCH:-main}"

# 服务名 -> 仓库名（docker compose service -> paper-rag-* 仓）
declare -A SVC_REPO=(
  [rag]=paper-rag-backend
  [agent]=paper-rag-agent
  [fronted]=paper-rag-fronted
  [mcp]=paper-rag-mcp
)

# 解析要重建/拉取的服务；不带参数 = 全部
SERVICES=("$@")
MODE="全部"
if [ "${#SERVICES[@]}" -eq 0 ]; then
  SERVICES=(rag agent fronted mcp)
else
  MODE="指定服务"
fi
for svc in "${SERVICES[@]}"; do
  if [ -z "${SVC_REPO[$svc]:-}" ]; then
    echo "!! 未知服务：$svc（可选：agent / rag / fronted / mcp）" >&2
    exit 1
  fi
done

echo "================ 重新部署：业务分支 $BRANCH / 编排分支 $DEPLOY_BRANCH ================"
echo "  模式：${MODE}   目标服务：${SERVICES[*]}"

# ---------- 1. 拉取相关业务仓 ----------
for svc in "${SERVICES[@]}"; do
  repo="${SVC_REPO[$svc]}"
  if [ ! -d "../$repo/.git" ]; then
    echo "!! 缺少 ../$repo，请先 clone 到与 deploy 同级"
    exit 1
  fi
  echo "==> [$repo] checkout $BRANCH + git pull"
  git -C "../$repo" checkout "$BRANCH"
  git -C "../$repo" pull --ff-only origin "$BRANCH"
done

# deploy 仓自己也拉最新（可能包含新版脚本 / compose 配置）
echo "==> [paper-rag-deploy] checkout $DEPLOY_BRANCH + git pull"
git checkout "$DEPLOY_BRANCH"
git pull --ff-only origin "$DEPLOY_BRANCH"

# ---------- 2. 重建重启（全部或只重建指定服务） ----------
echo "==> docker compose up -d --build ${SERVICES[*]}"
docker compose up -d --build "${SERVICES[@]}"

# 构建后清理孤儿构建缓存（保留当前镜像引用的热缓存），防止系统盘被累积层撑爆
echo "==> 清理 docker 构建缓存"
docker builder prune -f

# ---------- 3. 状态确认 ----------
echo ""
echo "==> 容器状态："
docker compose ps
echo ""
echo "==> 部署完成（业务分支 $BRANCH）。"