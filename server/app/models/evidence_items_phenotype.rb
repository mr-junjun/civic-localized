# EvidenceItemsPhenotype 关联表模型
class EvidenceItemsPhenotype < ApplicationRecord
  self.table_name = 'evidence_items_phenotypes'
  
  belongs_to :evidence_item
  belongs_to :phenotype
end