# VariantAliasesVariant 关联表模型
class VariantAliasesVariant < ApplicationRecord
  self.table_name = 'variant_aliases_variants'
  
  belongs_to :variant
  belongs_to :variant_alias
end
