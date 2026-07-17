#!/bin/bash
# LLM Gateway Lab - 一键部署脚本
# 部署多个网关到不同端口

set -e
echo "=== LLM Gateway Lab 开始部署 ==="

mkdir -p /home/codespace/workspace
cd /home/codespace/workspace

# ============================================
# 1. TokenRouter (Go, 零依赖) - 端口 7050
# ============================================
echo ""
echo ">>> [1/4] 部署 TokenRouter (端口 7050)..."
mkdir -p tokrouter && cd tokrouter
curl -sL https://github.com/lkarlslund/tokenrouter/releases/latest/download/torod-linux-amd64 -o torod
curl -sL https://github.com/lkarlslund/tokenrouter/releases/latest/download/toro-linux-amd64 -o toro 2>/dev/null || true
chmod +x torod
./torod config --non-interactive 2>/dev/null || true
nohup ./torod serve > /tmp/tokrouter.log 2>&1 &
echo "TokenRouter PID: $!"
cd ..

# ============================================
# 2. LLMIO (Go+SQLite, Docker) - 端口 7070
# ============================================
echo ""
echo ">>> [2/4] 部署 LLMIO (端口 7070)..."
mkdir -p llmio && cd llmio
# 下载预编译二进制
curl -sL https://github.com/atopos31/llmio/releases/latest/download/llmio_linux_amd64.tar.gz -o llmio.tar.gz 2>/dev/null
if [ -f llmio.tar.gz ] && [ -s llmio.tar.gz ]; then
  tar xzf llmio.tar.gz 2>/dev/null || true
  chmod +x llmio 2>/dev/null || true
fi
# 如果下载失败，用Docker
if [ ! -x ./llmio ]; then
  echo "LLMIO 二进制下载失败，用Docker启动..."
  docker run -d --name llmio -p 7070:7070 -v $(pwd)/db:/app/db -e GIN_MODE=release -e TOKEN=test123 atopos31/llmio:latest 2>&1 || echo "Docker也失败了，跳过LLMIO"
else
  mkdir -p db
  TOKEN=test123 GIN_MODE=release nohup ./llmio > /tmp/llmio.log 2>&1 &
  echo "LLMIO PID: $!"
fi
cd ..

# ============================================
# 3. free-llm-gateway (Python) - 端口 8080
# ============================================
echo ""
echo ">>> [3/4] 部署 free-llm-gateway (端口 8080)..."
if [ ! -d free-llm-gateway ]; then
  git clone --depth 1 https://github.com/matx104/free-llm-gateway.git 2>&1 | tail -2
fi
cd free-llm-gateway
pip install -q -r requirements.txt 2>&1 | tail -3
nohup python main.py > /tmp/free-gw.log 2>&1 &
echo "free-llm-gateway PID: $!"
cd ..

# ============================================
# 4. BFNOC/llm-proxy (Go+SQLite) - 端口 9002
# ============================================
echo ""
echo ">>> [4/4] 部署 BFNOC/llm-proxy (端口 9002)..."
if [ ! -d llm-proxy ]; then
  git clone --depth 1 https://github.com/BFNOC/llm-proxy.git 2>&1 | tail -2
fi
cd llm-proxy
# 检查是否有Makefile
if [ -f Makefile ]; then
  ENCRYPTION_KEY=01234567890123456789012345678901 ADMIN_TOKEN=admin123 make build 2>&1 | tail -3
  if [ -f bin/llm-proxy ]; then
    ENCRYPTION_KEY=01234567890123456789012345678901 ADMIN_TOKEN=admin123 nohup ./bin/llm-proxy > /tmp/llmproxy.log 2>&1 &
    echo "BFNOC/llm-proxy PID: $!"
  else
    echo "编译失败，跳过BFNOC/llm-proxy"
  fi
else
  echo "没有Makefile，跳过BFNOC/llm-proxy"
fi
cd ..

# ============================================
# 等待启动并检查状态
# ============================================
echo ""
echo ">>> 等待服务启动..."
sleep 5

echo ""
echo "=========================================="
echo "  LLM Gateway Lab 部署完成"
echo "=========================================="
echo ""
echo "端口列表:"
echo "  7050 - TokenRouter (Go, 零依赖)"
echo "  7070 - LLMIO (Go+SQLite)"
echo "  8080 - free-llm-gateway (Python)"
echo "  9002 - BFNOC/llm-proxy (Go+SQLite)"
echo ""
echo "检查各服务状态:"

for port in 7050 7070 8080 9002; do
  if curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:$port/ 2>/dev/null | grep -qE "200|302"; then
    echo "  端口 $port: ✅ 运行中"
  else
    echo "  端口 $port: ❌ 未响应"
  fi
done

echo ""
echo "进程列表:"
ps aux | grep -E "torod|llmio|main.py|llm-proxy" | grep -v grep || echo "无匹配进程"
echo ""
echo "日志文件: /tmp/tokrouter.log /tmp/llmio.log /tmp/free-gw.log /tmp/llmproxy.log"
