# frozen_string_literal: true

# CIViC本地数据库模型基类
# 连接到civic_local数据库，用于团队本地贡献的数据
class LocalRecord < ApplicationRecord
  self.abstract_class = true
  
  connects_to database: { writing: :local, reading: :local }
  
  # 所有本地记录默认标记为本地创建
  before_create :set_local_flag
  
  private
  
  def set_local_flag
    self.is_local = true if respond_to?(:is_local=)
  end
end

# == 使用说明 ==
# 
# 本地数据模型继承自LocalRecord，而非ApplicationRecord：
#
#   class LocalGene < LocalRecord
#     self.table_name = 'local_genes'
#   end
#
# 本地数据特点：
# 1. 存储在civic_local数据库（独立于官方civic_development）
# 2. 具有is_local=true标记，与官方数据区分
# 3. 支持created_by字段记录创建者
# 4. 官方数据同步不会覆盖本地数据
#
# 合并查询示例：
#   # 获取所有基因（官方+本地）
#   official_genes = Gene.all
#   local_genes = LocalGene.all
#   all_genes = official_genes.to_a + local_genes.to_a
