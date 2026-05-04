# CIViC Server 本地化部署文档

## 双数据库架构

```
official_db (只读)          local_db (可编辑)
├── diseases                ├── 本地用户数据
├── therapies               ├── 本地编辑记录
├── genes (via features)    └── 冲突检测标记
├── variants
├── molecular_profiles
├── evidence_items
├── phenotypes
├── assertions
├── variant_groups
└── sources
```

## 数据同步脚本

**文件**: `lib/tasks/sync_civic_full.rake`

### 同步范围

| 类别 | 包含项 |
|------|--------|
| 核心实体 | diseases, therapies, genes, variants, molecular_profiles, evidence_items, sources, phenotypes, assertions, variant_groups |
| 关联表 | evidence_items_therapies, evidence_items_phenotypes, therapies_therapy_aliases, disease_aliases_diseases, variant_aliases_variants, feature_aliases_features |
| 物化视图 | therapy/variant/disease/molecular_profile/source/variant_group browse_table_rows |
| 枚举转换 | significance, evidence_type, evidence_direction |

### 枚举映射

```ruby
# GraphQL枚举名 → Rails枚举key
SIGNIFICANCE_MAP = {
  'POOR_OUTCOME' => 'Poor Outcome',
  'BETTER_OUTCOME' => 'Better Outcome',
  'POSITIVE' => 'Positive',
  'NEGATIVE' => 'Negative',
  'NA' => 'N/A',
  # ...
}

EVIDENCE_TYPE_MAP = {
  'DIAGNOSTIC' => 'Diagnostic',
  'PREDICTIVE' => 'Predictive',
  'PROGNOSTIC' => 'Prognostic',
  'PREDISPOSING' => 'Predisposing',
  'FUNCTION' => 'Function',
  'ONCOGENIC' => 'Oncogenic'
}

EVIDENCE_DIRECTION_MAP = {
  'SUPPORTS' => 'Supports',
  'DOES_NOT_SUPPORT' => 'Does Not Support',
  'NA' => 'N/A'
}
```

## 关键模型说明

### STI架构: Feature表

```ruby
# features表使用单表继承(Single Table Inheritance)
# Gene和Variant共用features表，通过type字段区分

Feature
├── Features::Gene (type = 'Features::Gene')
└── Variant (type = 'Variant')  # 注意：Variant有自己的表

# 关键：feature_aliases关联必须使用feature_id，不是gene_id
# Feature.id ≠ Gene.id (Gene.id是genes表主键)
```

### 关联表模型

| 模型 | 表名 | 用途 |
|------|------|------|
| EvidenceItemsTherapy | evidence_items_therapies | 证据-药物 |
| EvidenceItemsPhenotype | evidence_items_phenotypes | 证据-表型 |
| TherapiesTherapyAlias | therapies_therapy_aliases | 药物-别名 |
| FeatureAliasesFeature | feature_aliases_features | 特征-别名 |
| VariantAliasesVariant | variant_aliases_variants | 变异-别名 |
| DiseaseAliasesDisease | disease_aliases_diseases | 疾病-别名 |
| MolecularProfilesVariant | molecular_profiles_variants | 分子图谱-变异 |
| AssertionsTherapy | assertions_therapies | 断言-药物 |
| GeneAliasesGene | gene_aliases_genes | 基因-别名 |

## 已修复的问题

### 1. GraphQL枚举大小写不匹配

**文件**: `app/graphql/types/evidence_status_type.rb`

修改 `value:` 参数从 `"accepted"` → `"ACCEPTED"`，匹配数据库存储格式。

### 2. Evidence significance字段NULL

`evidence_items.significance` 为NULL导致GraphQL非空字段查询失败。

修复: 同步时自动转换枚举值。

### 3. 基因别名API字段名

GraphQL API使用 `featureAliases` 而非 `geneAliases`，别名关联使用Feature ID。

### 4. 管理后台权限

`public/admin/index.html` 初始 `display:none`，权限验证后才显示。

---

*最后更新: 2026-04-27*
