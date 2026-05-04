# frozen_string_literal: true

# 本地来源模型 - 存储在civic_local数据库
class LocalSource < LocalRecord
  self.table_name = 'local_sources'
  
  validates :citation, presence: true
  
  def self.merged_search(query: nil, limit: 50)
    results = []
    
    official = if query.present?
      Source.where('citation ILIKE ?', "%#{query}%").limit(limit)
    else
      Source.limit(limit)
    end
    
    official.each do |s|
      results << {
        id: s.id,
        citation: s.citation,
        source_type: s.source_type,
        source: 'official'
      }
    end
    
    local = if query.present?
      LocalSource.where('citation ILIKE ?', "%#{query}%").limit(limit)
    else
      LocalSource.limit(limit)
    end
    
    local.each do |s|
      results << {
        id: "L#{s.id}",
        citation: s.citation,
        source_type: s.source_type,
        source: 'local',
        official_id: s.official_id,
        created_by: s.created_by
      }
    end
    
    results
  end
end