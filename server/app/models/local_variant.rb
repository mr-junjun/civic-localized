# frozen_string_literal: true

# 本地变异模型 - 存储在civic_local数据库
class LocalVariant < LocalRecord
  self.table_name = 'local_variants'
  
  validates :name, presence: true
  
  belongs_to :local_gene, foreign_key: 'gene_id', optional: true
  
  has_many :local_molecular_profiles_variants, foreign_key: 'variant_id'
  has_many :local_molecular_profiles, through: :local_molecular_profiles_variants
  
  def self.merged_search(query: nil, limit: 50)
    results = []
    
    official = if query.present?
      Variant.where('name ILIKE ?', "%#{query}%").limit(limit)
    else
      Variant.limit(limit)
    end
    
    official.each do |v|
      results << {
        id: v.id,
        name: v.name,
        deprecated: v.deprecated,
        source: 'official'
      }
    end
    
    local = if query.present?
      LocalVariant.where('name ILIKE ?', "%#{query}%").limit(limit)
    else
      LocalVariant.limit(limit)
    end
    
    local.each do |v|
      results << {
        id: "L#{v.id}",
        name: v.name,
        source: 'local',
        official_id: v.official_id,
        created_by: v.created_by
      }
    end
    
    results
  end
end