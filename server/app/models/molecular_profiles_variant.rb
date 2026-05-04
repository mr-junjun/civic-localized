# MolecularProfilesVariant 关联表模型
class MolecularProfilesVariant < ApplicationRecord
  self.table_name = 'molecular_profiles_variants'
  
  belongs_to :molecular_profile
  belongs_to :variant
end
