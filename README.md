# CIViC 本地化项目

> 基于 [CIViC官方项目](https://github.com/griffithlab/civic-v2) 的本地化部署，支持中文汉化、本地数据管理和离线使用。

## 项目概述

CIViC (Clinical Interpretations of Variants in Cancer) 是一个开放获取、社区驱动的癌症变异临床解读知识库。本项目对其进行本地化部署，实现：

- **双数据库架构**: official_db (只读，自动同步) + local_db (可编辑，本地数据)
- **数据主权保护**: 本地数据独立维护，不受同步覆盖
- **中文汉化**: 前端页面和管理后台汉化
- **离线可用**: 无需外部API依赖
- **完整生态**: 前端 + GraphQL API + 管理后台

---

## 项目结构

```
/root/civic-v2/
├── server/                      # Rails后端
│   ├── app/
│   │   ├── controllers/         # 控制器
│   │   │   └── admin/           # 管理后台API
│   │   ├── models/              # 数据模型
│   │   │   ├── features/        # Gene/Variant STI模型
│   │   │   ├── materialized_views/  # 物化视图模型
│   │   │   ├── api_key.rb       # API认证
│   │   │   └── [关联表模型]      # HABTM关联
│   │   └── graphql/             # GraphQL API
│   │       ├── types/           # 类型定义 (已修复枚举)
│   │       └── resolvers/       # 查询解析器
│   ├── config/
│   │   ├── database.yml         # 双数据库配置
│   │   └── locales/             # 汉化文件 (zh-CN.yml)
│   ├── db/
│   │   └── schema.rb            # 数据库结构
│   ├── lib/
│   │   ├── tasks/
│   │   │   └── sync_civic_full.rake  # 数据同步脚本
│   │   └── scripts/             # Python辅助脚本
│   ├── public/
│   │   └── admin/               # 静态管理后台
│   │       └── index.html       # 权限控制已修复
│   ├── start_civic_server.sh    # 启动脚本
│   └── README_LOCAL.md          # 本地化文档
│   └── README.md                # 原始README (保留)
│
├── client/                      # Angular前端 (汉化版)
│   ├── src/
│   │   └── i18n/                # 国际化文件
│   │   └── app/                 # 应用代码
│   └── README_LOCAL.md          # 前端汉化文档
│
└── README.md                    # 项目总文档
```

---

## 快速开始

### 依赖环境

- Ruby >= 3.3
- PostgreSQL >= 14
- Node >= 22

### 启动服务

```bash
cd /root/civic-v2/server

# 方式1: 使用启动脚本
./start_civic_server.sh            # 启动服务
./start_civic_server.sh --verify   # 验证数据
./start_civic_server.sh --sync-full  # 全量同步

# 方式2: 使用Rake任务
bundle exec rails server -p 3001 -d
bundle exec rake civic:verify_data
```

### 访问地址

| 服务 | URL |
|------|-----|
| 前端应用 | http://localhost:3001/ |
| GraphQL API | http://localhost:3001/api/graphql |
| GraphiQL调试 | http://localhost:3001/api/graphiql |
| 管理后台 | http://localhost:3001/admin/ |

---

## 数据同步

### 同步命令

```bash
# 全量同步（首次运行或数据损坏时）
bundle exec rake civic:sync_full

# 增量同步（定期更新）
bundle exec rake civic:sync_incremental

# 验证数据完整性
bundle exec rake civic:verify_data

# 刷新物化视图
bundle exec rake civic:refresh_core_materialized_views
```

### 数据统计Baseline

| 实体 | 期望数量 |
|------|---------|
| genes | >= 700 |
| variants | >= 4000 |
| therapies | >= 30000 |
| diseases | >= 800 |
| evidence_items | >= 10000 |
| molecular_profiles | >= 5000 |
| phenotypes | >= 19000 |
| assertions | >= 200 |
| variant_groups | >= 30 |

---

## 关键修复记录

### 2026-04-27 修复

| # | 问题 | 根因 | 修复 |
|---|------|------|------|
| 1 | 前端页面空白 | 关联表未同步 | 补充evidence_items_therapies等 |
| 2 | Evidence页面转圈 | significance字段NULL | 枚举值转换补全 |
| 3 | 基因别名缺失 | 字段名错误(ID映射错误) | featureAliases + Feature ID |
| 4 | 物化视图为空 | 缺少刷新机制 | 添加refresh任务 |
| 5 | 管理后台权限暴露 | 静态文件绕过Rails | JS权限拦截 + 页面隐藏 |

### 关键技术发现

1. **STI架构**: `features`表使用单表继承，Gene/Variant共用表，别名关联必须用feature_id
2. **GraphQL非空字段**: Schema声明非空的字段为NULL会导致整个查询失败
3. **物化视图依赖链**: Browse页面 → 物化视图 → 关联表JOIN，关联表为空则页面空白
4. **枚举值转换**: GraphQL返回大写枚举名(POOR_OUTCOME)，需转换为Rails枚举key("Poor Outcome")

---

## 用户角色体系

| 角色 | 权限 |
|------|------|
| curator | 提交证据、评论 |
| editor | 审核提交、编辑内容 |
| admin | 用户管理、系统配置 |

### 认证方式

1. **Developer登录**: OAuth认证
2. **API Token**: Bearer Token认证
3. **管理后台**: localStorage + API二次验证

---

## 本地数据管理

### ID冲突方案

- 本地数据使用 `LOCAL_` 前缀ID
- 合并查询层自动处理ID空间

### 冲突检测

- 本地优先查询策略
- 本地数据不会被同步覆盖

---

## 开发命令

```bash
# Rails控制台
bundle exec rails console

# 检查模型
bundle exec rails runner 'puts Gene.count'

# 数据库操作
bundle exec rails db:migrate
bundle exec rails db:seed

# Lint检查
./bin/rubocop -a

# 安全扫描
./bin/brakeman
```

---

## 参考资料

- [CIViC官方文档](https://griffithlab.github.io/civic-v2/)
- [GraphQL API调试](https://civicdb.org/api/graphiql)
- [原始README](./server/README.md)

---

## 许可证

- 内容: CC0 1.0 Universal (公共领域)
- 源代码: MIT License

---

*最后更新: 2026-04-27*