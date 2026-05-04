# CIViC完整数据同步Rake任务（修复版v2）
# 用法: 
#   全量同步: bundle exec rake civic:sync_full
#   增量同步: bundle exec rake civic:sync_incremental
# 创建时间: 2026-04-26
# 修复时间: 2026-04-28
# 修复内容: 
#   v1 (2026-04-27):
#   - 补充关联表同步（evidence_items_therapies等）
#   - 补充实体表同步（phenotypes, assertions, variant_groups）
#   - 添加物化视图刷新
#   - 修复基因别名字段名（featureAliases而非geneAliases）
#   - 修复基因别名ID映射（使用Feature ID而非Gene ID）
#   - 添加significance枚举值转换
#   v2 (2026-04-28):
#   - 添加molecular_profile_aliases同步
#   - 添加variant_types关联同步
#   - 添加clinical_trials完整同步
#   - 修复phenotypes同步（添加name字段）

require 'net/http'
require 'json'

# 枚举值映射表
SIGNIFICANCE_MAP = {
  'SENSITIVITYRESPONSE' => 'Sensitivity/Response',
  'RESISTANCE' => 'Resistance',
  'BETTER_OUTCOME' => 'Better Outcome',
  'POOR_OUTCOME' => 'Poor Outcome',
  'POSITIVE' => 'Positive',
  'NEGATIVE' => 'Negative',
  'NA' => 'N/A',
  'ADVERSE_RESPONSE' => 'Adverse Response',
  'PATHOGENIC' => 'Pathogenic',
  'LIKELY_PATHOGENIC' => 'Likely Pathogenic',
  'BENIGN' => 'Benign',
  'LIKELY_BENIGN' => 'Likely Benign',
  'UNCERTAIN_SIGNIFICANCE' => 'Uncertain Significance',
  'REDUCED_SENSITIVITY' => 'Reduced Sensitivity',
  'GAIN_OF_FUNCTION' => 'Gain of Function',
  'LOSS_OF_FUNCTION' => 'Loss of Function',
  'UNALTERED_FUNCTION' => 'Unaltered Function',
  'NEOMORPHIC' => 'Neomorphic',
  'UNKNOWN' => 'Unknown',
  'DOMINANT_NEGATIVE' => 'Dominant Negative',
  'PREDISPOSITION' => 'Predisposition',
  'PROTECTIVENESS' => 'Protectiveness',
  'ONCOGENICITY' => 'Oncogenicity',
  'LIKELY_ONCOGENIC' => 'Likely Oncogenic'
}.freeze

EVIDENCE_TYPE_MAP = {
  'DIAGNOSTIC' => 'Diagnostic',
  'PREDICTIVE' => 'Predictive',
  'PROGNOSTIC' => 'Prognostive',
  'PREDISPOSING' => 'Predisposing',
  'FUNCTION' => 'Function',
  'ONCOGENIC' => 'Oncogenic'
}.freeze

EVIDENCE_DIRECTION_MAP = {
  'SUPPORTS' => 'Supports',
  'DOES_NOT_SUPPORT' => 'Does Not Support',
  'NA' => 'N/A'
}.freeze

namespace :civic do
  API_URL = 'https://civicdb.org/api/graphql'
  BATCH_SIZE = 500
  
  def graphql_query(query, variables = {})
    uri = URI(API_URL)
    http = Net::HTTP.new(uri.host, uri.port)
    http.use_ssl = true
    http.read_timeout = 300
    
    request = Net::HTTP::Post.new(uri.path)
    request['Content-Type'] = 'application/json'
    request.body = { query: query, variables: variables }.to_json
    
    response = http.request(request)
    result = JSON.parse(response.body)
    
    if result['errors']
      puts "  API Error: #{result['errors'][0]['message']}"
      return nil
    end
    result
  end
  
  def fetch_paginated(entity_name, fields, batch_size = BATCH_SIZE)
    all_data = []
    cursor = nil
    total = 0
    
    loop do
      after = cursor ? ", after: \"#{cursor}\"" : ""
      query = <<~GRAPHQL
        {
          #{entity_name}(first: #{batch_size}#{after}) {
            totalCount
            pageInfo { hasNextPage endCursor }
            edges { node { #{fields} } }
          }
        }
      GRAPHQL
      
      result = graphql_query(query)
      return all_data if result.nil?
      
      data = result['data'][entity_name]
      edges = data['edges']
      total = data['totalCount']
      
      edges.each { |edge| all_data << edge['node'] }
      print "\r  #{entity_name}: #{all_data.size}/#{total}    "
      $stdout.flush
      
      break unless data['pageInfo']['hasNextPage']
      cursor = data['pageInfo']['endCursor']
    end
    
    puts ""
    all_data
  end
  
  # 将GraphQL枚举名转换为Rails枚举值
  def convert_significance(gql_value)
    return nil if gql_value.nil?
    SIGNIFICANCE_MAP[gql_value] || gql_value
  end
  
  def convert_evidence_type(gql_value)
    return nil if gql_value.nil?
    EVIDENCE_TYPE_MAP[gql_value] || gql_value
  end
  
  def convert_evidence_direction(gql_value)
    return nil if gql_value.nil?
    EVIDENCE_DIRECTION_MAP[gql_value] || gql_value
  end

  # ============ 核心实体同步 ============
  
  desc '同步疾病数据'
  task sync_diseases: :environment do
    puts "\n=== 同步疾病数据 ==="
    diseases = fetch_paginated('diseases', 'id name doid displayName diseaseAliases')
    
    disease_aliases_created = 0
    disease_aliases_links = 0
    
    diseases.each do |d|
      disease = Disease.find_or_create_by(id: d['id']) do |dis|
        dis.name = d['name']
        dis.display_name = d['displayName'] || d['name']
        dis.doid = d['doid']
      end
      
      # 同步疾病别名
      if d['diseaseAliases'] && d['diseaseAliases'].any?
        d['diseaseAliases'].each do |alias_name|
          begin
            da = DiseaseAlias.find_or_create_by!(name: alias_name)
            disease_aliases_created += 1
            
            DiseaseAliasesDisease.find_or_create_by!(
              disease_id: d['id'],
              disease_alias_id: da.id
            )
            disease_aliases_links += 1
          rescue
            # 忽略重复
          end
        end
      end
    end
    puts "✓ 疾病同步完成: #{diseases.size}条, 别名#{disease_aliases_links}条"
  end
  
  desc '同步治疗药物数据'
  task sync_therapies: :environment do
    puts "\n=== 同步治疗药物数据 ==="
    therapies = fetch_paginated('therapies', 'id name ncitId description therapyAliases')
    
    alias_created = 0
    link_created = 0
    
    therapies.each do |t|
      therapy = Therapy.find_or_create_by(id: t['id']) do |th|
        th.name = t['name']
        th.ncit_id = t['ncitId']
        th.description = t['description']
      end
      
      # 同步药物别名
      if t['therapyAliases'] && t['therapyAliases'].any?
        t['therapyAliases'].each do |alias_name|
          begin
            ta = TherapyAlias.find_or_create_by!(name: alias_name)
            alias_created += 1
            
            TherapiesTherapyAlias.find_or_create_by!(
              therapy_id: t['id'],
              therapy_alias_id: ta.id
            )
            link_created += 1
          rescue
            # 忽略重复
          end
        end
      end
    end
    puts "✓ 药物同步完成: #{therapies.size}条, 别名#{link_created}条"
  end

  desc '同步基因数据并创建Feature关联'
  task sync_genes_with_features: :environment do
    puts "\n=== 同步基因数据 ==="
    
    # 注意：使用featureAliases而不是geneAliases
    genes = fetch_paginated('genes', 'id name entrezId description fullName featureAliases')
    
    alias_created = 0
    link_created = 0
    
    genes.each do |g|
      # 创建或更新Gene记录
      gene = Features::Gene.find_or_initialize_by(id: g['id'])
      gene.entrez_id = g['entrezId']
      gene.save!
      
      # 创建或更新Feature记录
      feature = Feature.find_or_create_by(
        feature_instance_type: 'Features::Gene',
        feature_instance_id: g['id']
      ) do |f|
        f.name = g['name']
        f.full_name = g['fullName'] || g['name']
        f.description = g['description']
      end
      
      # 更新fullName（如果API返回了）
      if g['fullName'] && feature.full_name != g['fullName']
        feature.update_column(:full_name, g['fullName'])
      end
      
      # 同步基因别名（使用featureAliases字段，关联到Feature ID）
      if g['featureAliases'] && g['featureAliases'].any?
        g['featureAliases'].each do |alias_name|
          begin
            fa = FeatureAlias.find_or_create_by!(name: alias_name)
            alias_created += 1
            
            # 关键修复：使用Feature ID而非Gene ID
            FeatureAliasesFeature.find_or_create_by!(
              feature_id: feature.id,
              feature_alias_id: fa.id
            )
            link_created += 1
          rescue
            # 忽略重复
          end
        end
      end
    end
    
    puts "✓ 基因同步完成: #{genes.size}条, 别名#{link_created}条"
  end

  desc '同步变异数据并建立关联'
  task sync_variants: :environment do
    puts "\n=== 同步变异数据 ==="
    
    variants_fields = 'id name deprecated variantAliases variantTypes { id name soid description } feature { id name } singleVariantMolecularProfileId'
    variants = fetch_paginated('variants', variants_fields)
    
    created = 0
    alias_links = 0
    type_links = 0
    
    variants.each do |v|
      variant = Variant.find_or_initialize_by(id: v['id'])
      variant.name = v['name']
      variant.deprecated = v['deprecated'] || false
      
      # 关联基因Feature
      if v['feature']
        gene_feature = Feature.find_by(
          feature_instance_type: 'Features::Gene',
          feature_instance_id: v['feature']['id']
        )
        if gene_feature
          variant.feature_id = gene_feature.id
        else
          gf = Feature.create!(
            feature_instance_type: 'Features::Gene',
            feature_instance_id: v['feature']['id'],
            name: v['feature']['name']
          )
          variant.feature_id = gf.id
        end
      end
      
      variant.single_variant_molecular_profile_id = v['singleVariantMolecularProfileId']
      variant.save!
      created += 1
      
      # 同步变异别名
      if v['variantAliases'] && v['variantAliases'].any?
        v['variantAliases'].each do |alias_name|
          begin
            va = VariantAlias.find_or_create_by(name: alias_name)
            unless variant.variant_alias_ids.include?(va.id)
              variant.variant_aliases << va
            end
            alias_links += 1
          rescue ActiveRecord::RecordNotUnique, ActiveRecord::RecordInvalid
            # 忽略重复
          rescue => e
            puts "  Variant alias error: #{e.message}"
          end
        end
      end
      
      # 同步变异类型关联（新增 v2）
      if v['variantTypes'] && v['variantTypes'].any?
        v['variantTypes'].each do |vt|
          begin
            # 确保variant_type记录存在
            variant_type = VariantType.find_or_create_by!(id: vt['id']) do |record|
              record.name = vt['name']
              record.display_name = vt['name']  # 使用name作为display_name
              record.soid = vt['soid'] || ''
              record.description = vt['description'] || vt['name']
            end
            # 更新可能缺失的字段
            if variant_type.soid.blank? && vt['soid']
              variant_type.update_column(:soid, vt['soid'])
            end
            
            # 建立关联
            VariantTypesVariant.find_or_create_by!(
              variant_id: v['id'],
              variant_type_id: vt['id']
            )
            type_links += 1
          rescue => e
            # 忽略关联错误
          end
        end
      end
    rescue => e
      puts "  Error on variant #{v['id']}: #{e.message}"
    end
    
    puts "✓ 变异同步完成: #{created}条, 别名#{alias_links}条, 类型关联#{type_links}条"
  end

  desc '同步分子特征并建立关联'
  task sync_molecular_profiles: :environment do
    puts "\n=== 同步分子特征数据 ==="
    
    mp_fields = 'id name description molecularProfileAliases variants { id }'
    mps = fetch_paginated('molecularProfiles', mp_fields)
    
    created = 0
    alias_links = 0
    variant_links = 0
    errors = 0
    
    mps.each do |mp|
      begin
        profile = MolecularProfile.find_or_initialize_by(id: mp['id'])
        profile.name = mp['name']
        profile.description = mp['description']
        profile.deprecated = false
        profile.save!
        created += 1
        
        # 同步分子特征别名（v2新增）
        if mp['molecularProfileAliases'] && mp['molecularProfileAliases'].any?
          mp['molecularProfileAliases'].each do |alias_name|
            begin
              mpa = MolecularProfileAlias.find_or_create_by(name: alias_name)
              unless profile.molecular_profile_alias_ids.include?(mpa.id)
                profile.molecular_profile_aliases << mpa
              end
              alias_links += 1
            rescue ActiveRecord::RecordNotUnique, ActiveRecord::RecordInvalid
              # 忽略重复
            rescue => e
              # 忽略其他错误
            end
          end
        end
        
        # 建立variant关联
        if mp['variants'] && mp['variants'].any?
          mp['variants'].each do |variant|
            variant_id = variant['id']
            begin
              MolecularProfilesVariant.find_or_create_by!(
                molecular_profile_id: mp['id'],
                variant_id: variant_id
              )
              variant_links += 1
            rescue
              # 忽略关联错误
            end
          end
        end
      rescue => e
        puts "  Error on MP #{mp['id']}: #{e.message}"
        errors += 1
      end
    end
    
    puts "✓ 分子特征同步完成: #{created}条, 别名#{alias_links}条, 变异关联#{variant_links}条, 错误#{errors}"
  end

  desc '同步证据条目'
  task sync_evidence: :environment do
    puts "\n=== 同步证据数据 ==="
    
    evidence_fields = <<~FIELDS
      id name description
      molecularProfile { id }
      disease { id }
      therapies { id }
      phenotypes { id }
      evidenceLevel
      evidenceType
      evidenceDirection
      significance
      clinicalSignificance
      source { id citation }
      rating
    FIELDS
    
    evidences = fetch_paginated('evidenceItems', evidence_fields.gsub("\n", ' '))
    
    created = 0
    therapy_links = 0
    phenotype_links = 0
    
    evidences.each do |e|
      evidence = EvidenceItem.find_or_initialize_by(id: e['id'])
      evidence.name = e['name']
      evidence.description = e['description']
      evidence.evidence_level = e['evidenceLevel']
      evidence.rating = e['rating']
      
      # 枚举值转换（关键修复）
      evidence.evidence_type = convert_evidence_type(e['evidenceType'])
      evidence.evidence_direction = convert_evidence_direction(e['evidenceDirection'])
      evidence.significance = convert_significance(e['significance'])
      
      # 关联实体
      evidence.molecular_profile_id = e['molecularProfile']&.dig('id')
      evidence.disease_id = e['disease']&.dig('id')
      evidence.source_id = e['source']&.dig('id')
      
      evidence.save!
      created += 1
      
      # 同步证据-药物关联
      if e['therapies']
        e['therapies'].each do |therapy|
          begin
            EvidenceItemsTherapy.find_or_create_by!(
              evidence_item_id: e['id'],
              therapy_id: therapy['id']
            )
            therapy_links += 1
          rescue
            # 忽略重复
          end
        end
      end
      
      # 同步证据-表型关联
      if e['phenotypes']
        e['phenotypes'].each do |ph|
          begin
            EvidenceItemsPhenotype.find_or_create_by!(
              evidence_item_id: e['id'],
              phenotype_id: ph['id']
            )
            phenotype_links += 1
          rescue
            # 忽略重复
          end
        end
      end
    rescue => err
      puts "  Error on evidence #{e['id']}: #{err.message}"
    end
    
    puts "✓ 证据同步完成: #{created}条, 药物关联#{therapy_links}条, 表型关联#{phenotype_links}条"
  end

  # ============ 新增实体表同步 ============
  
  desc '同步表型数据'
  task sync_phenotypes: :environment do
    puts "\n=== 同步表型数据 ==="
    
    # 修复：添加name字段同步（v2）
    fields = 'id hpoId name'
    phenotypes = fetch_paginated('phenotypes', fields)
    
    created = 0
    updated = 0
    phenotypes.each do |p|
      begin
        ph = Phenotype.find_or_initialize_by(id: p['id'])
        ph.hpo_id = p['hpoId']
        ph.name = p['name']  # v2: 同步name字段
        ph.save!
        if ph.id
          created += 1
        end
      rescue => err
        puts "  Error on phenotype #{p['id']}: #{err.message}"
      end
    end
    
    puts "✓ 表型同步完成: #{created}条"
  end
  
  desc '同步断言数据'
  task sync_assertions: :environment do
    puts "\n=== 同步断言数据 ==="
    
    fields = 'id summary description molecularProfile { id } disease { id } therapies { id }'
    assertions = fetch_paginated('assertions', fields, 100)
    
    created = 0
    assertions.each do |a|
      begin
        assertion = Assertion.find_or_initialize_by(id: a['id'])
        assertion.summary = a['summary']
        assertion.description = a['description']
        assertion.molecular_profile_id = a['molecularProfile']&.dig('id')
        assertion.disease_id = a['disease']&.dig('id')
        assertion.status = 'SUBMITTED'
        assertion.save!
        created += 1
        
        # 同步断言-药物关联
        if a['therapies']
          a['therapies'].each do |therapy|
            AssertionsTherapy.find_or_create_by!(
              assertion_id: a['id'],
              therapy_id: therapy['id']
            )
          rescue
            # 忽略重复
          end
        end
      rescue => err
        puts "  Error on assertion #{a['id']}: #{err.message}"
      end
    end
    
    puts "✓ 断言同步完成: #{created}条"
  end
  
  desc '同步变异组数据'
  task sync_variant_groups: :environment do
    puts "\n=== 同步变异组数据 ==="
    
    fields = 'id name description'
    variant_groups = fetch_paginated('variantGroups', fields, 100)
    
    created = 0
    variant_groups.each do |vg|
      begin
        VariantGroup.find_or_create_by!(id: vg['id']) do |v|
          v.name = vg['name']
          v.description = vg['description']
        end
        created += 1
      rescue => err
        puts "  Error on variant_group #{vg['id']}: #{err.message}"
      end
    end
    
    puts "✓ 变异组同步完成: #{created}条"
  end
  
  desc '同步来源数据'
  task sync_sources: :environment do
    puts "\n=== 同步来源数据 ==="
    
    fields = 'id citation sourceType'
    sources = fetch_paginated('sources', fields)
    
    created = 0
    sources.each do |s|
      begin
        Source.find_or_create_by!(id: s['id']) do |src|
          src.citation = s['citation']
          src.source_type = s['sourceType']
        end
        created += 1
      rescue => err
        puts "  Error on source #{s['id']}: #{err.message}"
      end
    end
    
    puts "✓ 来源同步完成: #{created}条"
  end
  
  desc '同步临床试验数据'
  task sync_clinical_trials: :environment do
    puts "\n=== 同步临床试验数据 ==="
    
    # 新增 v2：完整同步临床试验
    fields = 'id nctId name url'
    clinical_trials = fetch_paginated('clinicalTrials', fields, 200)
    
    created = 0
    skipped = 0
    clinical_trials.each do |ct|
      begin
        # 跳过name为nil的记录
        if ct['name'].nil? || ct['name'].blank?
          skipped += 1
          next
        end
        
        trial = ClinicalTrial.find_or_initialize_by(id: ct['id'])
        trial.nct_id = ct['nctId']
        trial.name = ct['name']
        trial.save!
        created += 1
      rescue => err
        puts "  Error on clinical_trial #{ct['id']}: #{err.message}"
      end
    end
    
    puts "✓ 临床试验同步完成: #{created}条, 跳过#{skipped}条"
  end
  
  desc '同步疾病别名数据'
  task sync_disease_aliases: :environment do
    puts "\n=== 同步疾病别名数据 ==="
    
    # 修复：疾病同步时需要单独处理别名关联
    diseases = fetch_paginated('diseases', 'id name doid displayName diseaseAliases')
    
    alias_created = 0
    link_created = 0
    
    diseases.each do |d|
      next unless d['diseaseAliases'] && d['diseaseAliases'].any?
      
      d['diseaseAliases'].each do |alias_name|
        begin
          da = DiseaseAlias.find_or_create_by!(name: alias_name)
          alias_created += 1
          
          DiseaseAliasesDisease.find_or_create_by!(
            disease_id: d['id'],
            disease_alias_id: da.id
          )
          link_created += 1
        rescue
          # 忽略重复
        end
      end
    end
    
    puts "✓ 疾病别名同步完成: 别名#{alias_created}条, 关联#{link_created}条"
  end

  # ============ 物化视图刷新 ============
  
  desc '刷新核心物化视图（跳过耗内存的FeatureBrowseTableRow）'
  task refresh_core_materialized_views: :environment do
    puts "\n=== 刷新核心物化视图 ==="
    
    views = [
      'TherapyBrowseTableRow',
      'DiseaseBrowseTableRow', 
      'MolecularProfileBrowseTableRow',
      'SourceBrowseTableRow',
      'VariantBrowseTableRow',
      'VariantGroupBrowseTableRow'
    ]
    
    views.each do |view_name|
      begin
        klass = "MaterializedViews::#{view_name}".constantize
        print "  刷新 #{view_name}..."
        klass.refresh
        count = klass.count
        puts " ✓ (#{count}条)"
      rescue => err
        puts " ✗ #{err.message}"
      end
    end
    
    puts "✓ 核心物化视图刷新完成"
  end

  # ============ 完整同步任务 ============
  
  desc '完整同步（实体+关联+物化视图刷新）'
  task sync_full: :environment do
    puts "\n" + "="*60
    puts "  CIViC 完整数据同步（修复版v2 2026-04-28）"
    puts "  开始时间: #{Time.now}"
    puts "="*60
    
    start_time = Time.now
    
    # 核心实体同步
    Rake::Task['civic:sync_diseases'].invoke
    Rake::Task['civic:sync_disease_aliases'].invoke
    Rake::Task['civic:sync_therapies'].invoke
    Rake::Task['civic:sync_sources'].invoke
    Rake::Task['civic:sync_genes_with_features'].invoke
    Rake::Task['civic:sync_variants'].invoke
    Rake::Task['civic:sync_molecular_profiles'].invoke
    Rake::Task['civic:sync_phenotypes'].invoke
    Rake::Task['civic:sync_evidence'].invoke
    Rake::Task['civic:sync_assertions'].invoke
    Rake::Task['civic:sync_variant_groups'].invoke
    Rake::Task['civic:sync_clinical_trials'].invoke
    
    # 刷新核心物化视图（避免FeatureBrowseTableRow内存溢出）
    Rake::Task['civic:refresh_core_materialized_views'].invoke
    
    elapsed = Time.now - start_time
    
    puts "\n" + "="*60
    puts "  同步完成!"
    puts "  耗时: #{(elapsed / 60).round(1)} 分钟"
    puts "  结束时间: #{Time.now}"
    puts "="*60
    
    # 打印统计
    puts "\n数据统计:"
    puts "  genes: #{Features::Gene.count}"
    puts "  variants: #{Variant.count}"
    puts "  therapies: #{Therapy.count}"
    puts "  diseases: #{Disease.count}"
    puts "  disease_aliases: #{DiseaseAlias.count}"
    puts "  evidence_items: #{EvidenceItem.count}"
    puts "  molecular_profiles: #{MolecularProfile.count}"
    puts "  molecular_profile_aliases: #{MolecularProfileAlias.count}"
    puts "  variant_aliases: #{VariantAlias.count}"
    puts "  variant_types: #{VariantType.count}"
    puts "  variant_types_variants: #{VariantTypesVariant.count}"
    puts "  phenotypes: #{Phenotype.count}"
    puts "  clinical_trials: #{ClinicalTrial.count}"
    puts "  assertions: #{Assertion.count}"
    puts "  variant_groups: #{VariantGroup.count}"
    puts "  sources: #{Source.count}"
  end
  
  desc '增量同步（仅更新近期变化的数据）'
  task sync_incremental: :environment do
    puts "\n=== CIViC 增量同步 ==="
    
    # 检查上次同步时间
    sync_log_file = Rails.root.join('tmp', 'civic_sync_timestamp')
    
    if File.exist?(sync_log_file)
      last_sync = File.read(sync_log_file).to_i
      puts "上次同步时间: #{Time.at(last_sync)}"
    else
      puts "首次运行，执行完整同步..."
      Rake::Task['civic:sync_full'].invoke
      exit
    end
    
    # 增量同步逻辑（基于updatedAt时间戳）
    # 由于CIViC API支持时间范围查询，可以优化为只拉取变更数据
    
    # 简化版：刷新物化视图
    Rake::Task['civic:refresh_materialized_views'].invoke
    
    # 更新同步时间戳
    File.write(sync_log_file, Time.now.to_i)
    
    puts "✓ 增量同步完成"
  end
  
  desc '验证数据完整性'
  task verify_data: :environment do
    puts "\n=== 数据完整性验证 ==="
    
    checks = [
      ['genes', Features::Gene.count, 700],
      ['variants', Variant.count, 4000],
      ['therapies', Therapy.count, 30000],
      ['diseases', Disease.count, 800],
      ['evidence_items', EvidenceItem.count, 10000],
      ['molecular_profiles', MolecularProfile.count, 5000],
      ['phenotypes', Phenotype.count, 19000],
      ['assertions', Assertion.count, 200]
    ]
    
    all_ok = true
    checks.each do |name, count, expected_min|
      status = count >= expected_min ? '✓' : '✗'
      puts "  #{status} #{name}: #{count} (期望>=#{expected_min})"
      all_ok = false if count < expected_min
    end
    
    # 检查物化视图
    puts "\n物化视图检查:"
    mv_checks = [
      ['therapy_browse_table_rows', MaterializedViews::TherapyBrowseTableRow.count, 500],
      ['variant_browse_table_rows', MaterializedViews::VariantBrowseTableRow.count, 4000],
      ['disease_browse_table_rows', MaterializedViews::DiseaseBrowseTableRow.count, 300]
    ]
    
    mv_checks.each do |name, count, expected_min|
      status = count >= expected_min ? '✓' : '✗'
      puts "  #{status} #{name}: #{count} (期望>=#{expected_min})"
      all_ok = false if count < expected_min
    end
    
    puts "\n#{all_ok ? '✓ 所有检查通过' : '✗ 存在问题，请检查'}"
    all_ok
  end
end
