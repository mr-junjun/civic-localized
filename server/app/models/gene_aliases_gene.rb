# GeneAliasesGene 关联表模型
class GeneAliasesGene < ApplicationRecord
  self.table_name = 'gene_aliases_genes'

  belongs_to :gene, class_name: 'Features::Gene'
  belongs_to :gene_alias
end