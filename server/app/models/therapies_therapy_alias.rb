# TherapiesTherapyAlias 关联表模型
class TherapiesTherapyAlias < ApplicationRecord
  self.table_name = 'therapies_therapy_aliases'
  
  belongs_to :therapy
  belongs_to :therapy_alias
end