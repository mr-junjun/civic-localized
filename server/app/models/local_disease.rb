# frozen_string_literal: true

# 本地疾病模型 - 存储在civic_local数据库
class LocalDisease < LocalRecord
  self.table_name = 'local_diseases'
  
  validates :name, presence: true
  
  has_many :local_diseases_disease_aliases, foreign_key: 'disease_id'
  has_many :local_disease_aliases, through: :local_diseases_disease_aliases
  
  def self.merged_search(query: nil, limit: 50)
    results = []
    
    official = if query.present?
      Disease.where('name ILIKE ?', "%#{query}%").limit(limit)
    else
      Disease.limit(limit)
    end
    
    official.each do |d|
      results << {
        id: d.id,
        name: d.name,
        doid: d.doid,
        display_name: d.display_name,
        source: 'official'
      }
    end
    
    local = if query.present?
      LocalDisease.where('name ILIKE ?', "%#{query}%").limit(limit)
    else
      LocalDisease.limit(limit)
    end
    
    local.each do |d|
      results << {
        id: "L#{d.id}",
        name: d.name,
        doid: d.doid,
        display_name: d.display_name,
        source: 'local',
        official_id: d.official_id,
        created_by: d.created_by
      }
    end
    
    results
  end
end
