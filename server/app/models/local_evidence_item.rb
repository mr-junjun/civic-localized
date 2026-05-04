# frozen_string_literal: true

# 本地证据条目模型 - 存储在civic_local数据库
class LocalEvidenceItem < LocalRecord
  self.table_name = 'local_evidence_items'
  
  validates :description, presence: true
  
  belongs_to :local_gene, foreign_key: 'gene_id', optional: true
  belongs_to :local_variant, foreign_key: 'variant_id', optional: true
  belongs_to :local_molecular_profile, foreign_key: 'molecular_profile_id', optional: true
  belongs_to :local_disease, foreign_key: 'disease_id', optional: true
  
  has_many :local_evidence_items_therapies, foreign_key: 'evidence_item_id'
  has_many :local_therapies, through: :local_evidence_items_therapies
  
  has_many :local_evidence_items_phenotypes, foreign_key: 'evidence_item_id'
  has_many :local_phenotypes, through: :local_evidence_items_phenotypes
  
  # 枚举值定义（与官方一致）
  EVIDENCE_TYPES = {
    diagnostic: 0,
    predictive: 1,
    prognostic: 2,
    predisposing: 3,
    functional: 4,
    oncogenic: 5
  }.freeze
  
  EVIDENCE_LEVELS = {
    a: 0, b: 1, c: 2, d: 3, e: 4
  }.freeze
  
  def self.merged_search(query: nil, limit: 50)
    results = []
    
    official = if query.present?
      EvidenceItem.where('description ILIKE ?', "%#{query}%").limit(limit)
    else
      EvidenceItem.limit(limit)
    end
    
    official.each do |e|
      results << {
        id: e.id,
        description: e.description,
        status: e.status,
        evidence_level: e.evidence_level,
        source: 'official'
      }
    end
    
    local = if query.present?
      LocalEvidenceItem.where('description ILIKE ?', "%#{query}%").limit(limit)
    else
      LocalEvidenceItem.limit(limit)
    end
    
    local.each do |e|
      results << {
        id: "L#{e.id}",
        description: e.description,
        status: e.status,
        evidence_level: e.evidence_level,
        source: 'local',
        official_id: e.official_id,
        created_by: e.created_by
      }
    end
    
    results
  end
end