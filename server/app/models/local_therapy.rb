# frozen_string_literal: true

# 本地治疗药物模型 - 存储在civic_local数据库
class LocalTherapy < LocalRecord
  self.table_name = 'local_therapies'
  
  validates :name, presence: true
  
  has_many :local_evidence_items_therapies, foreign_key: 'therapy_id'
  has_many :local_evidence_items, through: :local_evidence_items_therapies
  
  has_many :local_assertions_therapies, foreign_key: 'therapy_id'
  has_many :local_assertions, through: :local_assertions_therapies
  
  has_many :local_therapies_therapy_aliases, foreign_key: 'therapy_id'
  has_many :local_therapy_aliases, through: :local_therapies_therapy_aliases
  
  # 合并查询：获取官方+本地所有药物
  def self.merged_search(query: nil, limit: 50)
    results = []
    
    # 官方数据
    official = if query.present?
      Therapy.where('name ILIKE ?', "%#{query}%").limit(limit)
    else
      Therapy.limit(limit)
    end
    
    official.each do |t|
      results << {
        id: t.id,
        name: t.name,
        ncit_id: t.ncit_id,
        source: 'official',
        deprecated: t.deprecated
      }
    end
    
    # 本地数据
    local = if query.present?
      LocalTherapy.where('name ILIKE ?', "%#{query}%").limit(limit)
    else
      LocalTherapy.limit(limit)
    end
    
    local.each do |t|
      results << {
        id: "L#{t.id}",
        name: t.name,
        ncit_id: t.ncit_id,
        source: 'local',
        official_id: t.official_id,
        created_by: t.created_by,
        review_status: t.review_status
      }
    end
    
    results
  end
end
