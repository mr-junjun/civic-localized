# frozen_string_literal: true

# 本地分子特征模型 - 存储在civic_local数据库
class LocalMolecularProfile < LocalRecord
  self.table_name = 'local_molecular_profiles'
  
  validates :name, presence: true
  validates :id, presence: true
  
  has_many :local_molecular_profiles_variants, foreign_key: 'molecular_profile_id'
  has_many :local_variants, through: :local_molecular_profiles_variants
  
  def self.merged_search(query: nil, limit: 50)
    results = []
    
    official = if query.present?
      MolecularProfile.where('name ILIKE ?', "%#{query}%").limit(limit)
    else
      MolecularProfile.limit(limit)
    end
    
    official.each do |mp|
      results << {
        id: mp.id,
        name: mp.name,
        description: mp.description,
        deprecated: mp.deprecated,
        source: 'official'
      }
    end
    
    local = if query.present?
      LocalMolecularProfile.where('name ILIKE ?', "%#{query}%").limit(limit)
    else
      LocalMolecularProfile.limit(limit)
    end
    
    local.each do |mp|
      results << {
        id: mp.id,  # 本地MP使用字符串ID，保持原样
        name: mp.name,
        description: mp.description,
        source: 'local',
        official_id: mp.official_id,
        created_by: mp.created_by
      }
    end
    
    results
  end
end