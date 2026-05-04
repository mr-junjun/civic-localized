# frozen_string_literal: true

# 本地断言模型 - 存储在civic_local数据库
class LocalAssertion < LocalRecord
  self.table_name = 'local_assertions'
  
  validates :summary, presence: true
  
  has_many :local_assertions_therapies, foreign_key: 'assertion_id'
  has_many :local_therapies, through: :local_assertions_therapies
  
  def self.merged_search(query: nil, limit: 50)
    results = []
    
    official = if query.present?
      Assertion.where('summary ILIKE ?', "%#{query}%").limit(limit)
    else
      Assertion.limit(limit)
    end
    
    official.each do |a|
      results << {
        id: a.id,
        summary: a.summary,
        description: a.description,
        status: a.status,
        source: 'official'
      }
    end
    
    local = if query.present?
      LocalAssertion.where('summary ILIKE ?', "%#{query}%").limit(limit)
    else
      LocalAssertion.limit(limit)
    end
    
    local.each do |a|
      results << {
        id: "L#{a.id}",
        summary: a.summary,
        description: a.description,
        status: a.status,
        source: 'local',
        official_id: a.official_id,
        created_by: a.created_by
      }
    end
    
    results
  end
end