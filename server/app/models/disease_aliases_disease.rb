# DiseaseAliasesDisease 关联表模型
class DiseaseAliasesDisease < ApplicationRecord
  self.table_name = 'disease_aliases_diseases'
  
  belongs_to :disease
  belongs_to :disease_alias
end
