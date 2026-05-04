#!/bin/bash
# CIViC本地化服务启动脚本
# 用法: ./start_civic_server.sh [选项]
# 选项: --sync-full 全量同步, --sync-incremental 增量同步, --verify 验证数据

set -e

cd /root/civic-v2/server

echo "========================================"
echo "   CIViC 本地化服务"
echo "========================================"

# 检查Rails服务是否运行
check_server() {
    if curl -s http://localhost:3001/api/graphql -o /dev/null 2>&1; then
        echo "✓ Rails服务已在运行 (端口3001)"
        return 0
    else
        return 1
    fi
}

# 启动Rails服务
start_server() {
    echo "启动Rails服务..."
    bundle exec rails server -p 3001 -d 2>/dev/null || true
    sleep 3
    
    if check_server; then
        echo "✓ Rails服务启动成功"
    else
        echo "✗ Rails服务启动失败"
        exit 1
    fi
}

# 全量同步
sync_full() {
    echo ""
    echo "=== 执行全量数据同步 ==="
    bundle exec rake civic:sync_full
    echo ""
    bundle exec rake civic:verify_data
}

# 增量同步
sync_incremental() {
    echo ""
    echo "=== 执行增量数据同步 ==="
    bundle exec rake civic:sync_incremental
}

# 验证数据
verify_data() {
    echo ""
    echo "=== 验证数据完整性 ==="
    bundle exec rake civic:verify_data
}

# 主逻辑
if ! check_server; then
    start_server
fi

case "$1" in
    --sync-full)
        sync_full
        ;;
    --sync-incremental)
        sync_incremental
        ;;
    --verify)
        verify_data
        ;;
    --start)
        # 仅启动服务
        ;;
    *)
        echo ""
        echo "用法: $0 [选项]"
        echo "选项:"
        echo "  --sync-full       全量数据同步"
        echo "  --sync-incremental 增量数据同步"
        echo "  --verify          验证数据完整性"
        echo "  --start           仅启动服务"
        echo ""
        echo "当前服务状态:"
        echo "  Rails服务: http://localhost:3001"
        echo "  管理后台:   http://localhost:3001/admin/"
        ;;
esac

echo ""
echo "========================================"
