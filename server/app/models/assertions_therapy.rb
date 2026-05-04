# AssertionsTherapy 关联表模型
class AssertionsTherapy < ApplicationRecord
  self.table_name = 'assertions_therapies'
  
  belongs_to :assertion
  belongs_to :therapy
end
