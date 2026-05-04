# EvidenceItemsTherapy 关联表模型
class EvidenceItemsTherapy < ApplicationRecord
  self.table_name = 'evidence_items_therapies'
  
  belongs_to :evidence_item
  belongs_to :therapy
end