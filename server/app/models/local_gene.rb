# frozen_string_literal: true

# 本地基因模型 - 存储在civic_local数据库
class LocalGene < LocalRecord
  self.table_name = 'local_genes'
  
  validates :name, presence: true, uniqueness: true
  
  has_many :local_variants, foreign_key: 'gene_id'
  
  # 合并查询：获取官方+本地所有基因
  def self.merged_search(query: nil, limit: 50)
    results = []
    
    # 官方数据
    official = if query.present?
      Gene.joins(:feature).where('features.name ILIKE ?', "%#{query}%").limit(limit)
    else
      Gene.joins(:feature).limit(limit)
    end
    
    official.each do |g|
      feature = Feature.find_by(feature_instance_id: g.id, feature_instance_type: 'Features::Gene')
      results << {
        id: g.id,
        name: feature&.name || "Gene##{g.id}",
        source: 'official',
        entrez_id: g.entrez_id
      }
    end
    
    # 本地数据
    local = if query.present?
      LocalGene.where('name ILIKE ?', "%#{query}%").limit(limit)
    else
      LocalGene.limit(limit)
    end
    
    local.each do |g|
      results << {
        id: "L#{g.id}",  # L前缀区分本地ID
        name: g.name,
        source: 'local',
        entrez_id: g.entrez_id,
        created_by: g.created_by
      }
    end
    
    results
  end
end
