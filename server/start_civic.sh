#!/bin/bash
#
# CIViC本地服务启动脚本
# 功能：启动所有服务 + 自动数据同步检查
#
# 使用方法：
#   ./start_civic.sh [--no-sync]  # 跳过数据同步
#   ./start_civic.sh             # 正常启动（含数据同步）
#

set -e

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
CIVIC_ROOT="/root/civic-v2/server"
LOG_DIR="/var/log/civic"
LOG_FILE="$LOG_DIR/startup.log"

# 创建日志目录
mkdir -p "$LOG_DIR"

log() {
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] $1" | tee -a "$LOG_FILE"
}

log "========================================"
log "CIViC 本地服务启动"
log "========================================"

# 1. 启动Docker容器
log "[1/5] 检查Docker容器..."
docker start civic-postgres civic-redis 2>/dev/null || {
    log "错误：Docker容器未找到，请先创建"
    exit 1
}
sleep 3  # 等待数据库就绪

# 2. 检查并执行数据同步
if [ "$1" != "--no-sync" ]; then
    log "[2/5] 检查数据同步状态..."
    
    # 检查同步状态文件
    SYNC_STATE="$CIVIC_ROOT/lib/scripts/.sync_state.json"
    
    if [ -f "$SYNC_STATE" ]; then
        LAST_SYNC=$(python3 -c "import json; print(json.load(open('$SYNC_STATE')).get('last_sync_time', 'None'))" 2>/dev/null || echo "None")
        
        if [ "$LAST_SYNC" != "None" ]; then
            SYNC_AGE=$(python3 -c "
from datetime import datetime
last = datetime.fromisoformat('$LAST_SYNC')
print((datetime.now() - last).days)
" 2>/dev/null || echo "999")
            
            log "上次同步: $LAST_SYNC ($SYNC_AGE天前)"
        fi
    else
        log "首次运行，将执行全量同步"
    fi
    
    # 执行增量同步
    log "开始数据同步..."
    python3 "$CIVIC_ROOT/lib/scripts/civic_incremental_sync.py" 2>&1 | tee -a "$LOG_FILE"
else
    log "[2/5] 跳过数据同步（--no-sync参数）"
fi

# 3. 启动Rails
log "[3/5] 启动Rails服务..."
pkill -f "puma.*3001" 2>/dev/null || true
sleep 2

cd "$CIVIC_ROOT"
export DATABASE_URL="postgres://civic:civic2026@localhost:5432/civic_development"
export RAILS_ENV="development"
export SECRET_KEY_BASE=$(bundle exec rails secret)
export REDIS_URL="redis://localhost:6379"
export CIVIC_API_HMAC_KEY="civic_local_deployment_key_2026"

nohup bundle exec rails s -b 0.0.0.0 -p 3001 > /tmp/rails.log 2>&1 &
RAILS_PID=$!
log "Rails PID: $RAILS_PID"

# 等待Rails启动
log "等待Rails启动..."
for i in {1..30}; do
    if curl -s http://localhost:3001/api/status > /dev/null 2>&1; then
        log "Rails启动成功"
        break
    fi
    sleep 1
done

# 4. 启动Nginx
log "[4/5] 启动Nginx..."
if pgrep -f nginx > /dev/null; then
    /usr/sbin/nginx -s reload
    log "Nginx已重新加载"
else
    /usr/sbin/nginx
    log "Nginx已启动"
fi

# 5. 验证服务
log "[5/5] 验证服务状态..."
sleep 2

echo ""
log "========================================"
log "服务状态检查"
log "========================================"

# 检查PostgreSQL
if docker exec civic-postgres pg_isready -U civic > /dev/null 2>&1; then
    log "✅ PostgreSQL: 正常"
else
    log "❌ PostgreSQL: 异常"
fi

# 检查Redis
if docker exec civic-redis redis-cli ping > /dev/null 2>&1; then
    log "✅ Redis: 正常"
else
    log "❌ Redis: 异常"
fi

# 检查Rails
if curl -s http://localhost:3001/api/status | grep -q "ok"; then
    log "✅ Rails API: 正常"
else
    log "❌ Rails API: 异常"
fi

# 检查Nginx
if curl -s http://localhost:3000/ > /dev/null 2>&1; then
    log "✅ Nginx前端: 正常"
else
    log "❌ Nginx前端: 异常"
fi

echo ""
log "========================================"
log "CIViC服务启动完成"
log "========================================"
log "前端访问: http://cn-qz-plc-1.ofalias.net:55920/"
log "API访问: http://localhost:3001/api/status"
log "日志文件: $LOG_FILE"
log "========================================"
