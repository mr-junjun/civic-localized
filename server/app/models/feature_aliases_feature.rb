# FeatureAliasesFeature 关联表模型
# features和feature_aliases的多对多关联
class FeatureAliasesFeature < ApplicationRecord
  self.table_name = 'feature_aliases_features'
  
  belongs_to :feature
  belongs_to :feature_alias
end
