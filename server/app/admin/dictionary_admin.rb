# 汉化字典管理
Trestle.resource(:dictionary) do
  menu do
    item :dictionary, icon: "fa fa-language", label: "汉化字典"
  end
  
  # 不使用数据库模型，直接管理JSON文件
  collection do
    # 返回字典项列表（从translate.js读取）
    dict_file = Rails.root.join('public', 'translate.js')
    
    if File.exist?(dict_file)
      content = File.read(dict_file)
      match = content.match(/const translations = (\{[\s\S]*?\});/)
      
      if match
        translations = JSON.parse(match[1])
        # 转换为数组格式供Trestle显示
        translations.map do |en, zh|
          OpenStruct.new(
            id: Digest::MD5.hexdigest(en),
            source_text: en,
            translated_text: zh,
            module: classify_module(en)
          )
        end
      else
        []
      end
    else
      []
    end
  end
  
  table do
    column :source_text, label: "源文（英文）", header: true
    column :translated_text, label: "翻译（中文）" do |item|
      if item.translated_text.present? && item.translated_text != item.source_text
        status_tag(item.translated_text, :success)
      else
        status_tag("未翻译", :warning)
      end
    end
    column :module, label: "所属模块" do |item|
      badge(item.module, style: "margin-right: 8px;")
    end
  end
  
  form do |item|
    text_field :source_text, label: "源文（英文）", disabled: true
    text_field :translated_text, label: "翻译（中文）"
    static_field :module, label: "所属模块"
  end
  
  # 自定义控制器
  controller do
    include ActiveStorage::SetCurrent
    
    # 保存字典更新
    def update
      source_text = params[:dictionary][:source_text]
      translated_text = params[:dictionary][:translated_text]
      
      dict_file = Rails.root.join('public', 'translate.js')
      
      if File.exist?(dict_file)
        content = File.read(dict_file)
        match = content.match(/const translations = (\{[\s\S]*?\});/)
        
        if match
          translations = JSON.parse(match[1])
          translations[source_text] = translated_text
          
          # 重新生成translate.js
          new_content = generate_dict_js(translations)
          File.write(dict_file, new_content)
          
          flash[:success] = "字典更新成功！"
          redirect_to admin_dictionary_path
        end
      else
        flash[:error] = "字典文件不存在"
        redirect_to admin_dictionary_path
      end
    end
    
    # 批量更新
    def batch_update
      updates = params[:updates] || {}
      
      dict_file = Rails.root.join('public', 'translate.js')
      
      if File.exist?(dict_file)
        content = File.read(dict_file)
        match = content.match(/const translations = (\{[\s\S]*?\});/)
        
        if match
          translations = JSON.parse(match[1])
          
          updates.each do |source, translated|
            translations[source] = translated if translated.present?
          end
          
          new_content = generate_dict_js(translations)
          File.write(dict_file, new_content)
          
          flash[:success] = "批量更新成功！共更新 #{updates.size} 条"
        end
      end
      
      redirect_to admin_dictionary_path
    end
    
    private
    
    def generate_dict_js(translations)
      <<~JS
        // CIViC界面汉化脚本
        // 更新时间: #{Time.now.strftime('%Y-%m-%d %H:%M:%S')}
        // 管理后台生成
        
        (function() {
            const translations = #{translations.to_json};
            
            window.civicTranslations = translations;
            
            function applyTranslations() {
              const walker = document.createTreeWalker(
                document.body,
                NodeFilter.SHOW_TEXT,
                null,
                false
              );
              
              let node;
              while (node = walker.nextNode()) {
                let text = node.nodeValue;
                for (const [en, zh] of Object.entries(translations)) {
                  if (typeof zh === 'string' && zh !== en) {
                    text = text.replace(new RegExp(escapeRegex(en), 'g'), zh);
                  }
                }
                node.nodeValue = text;
              }
            }
            
            function escapeRegex(string) {
              return string.replace(/[.*+?^${}()|[\\]\\\\]/g, '\\$&');
            }
            
            if (document.readyState === 'loading') {
              document.addEventListener('DOMContentLoaded', applyTranslations);
            } else {
              applyTranslations();
            }
            
            const observer = new MutationObserver(() => applyTranslations());
            observer.observe(document.body, { childList: true, subtree: true });
        })();
      JS
    end
  end
  
  # 辅助方法
  def classify_module(text)
    # 根据文本内容判断所属模块
    case text.downcase
    when /evidence|assertion|item/i
      "证据模块"
    when /variant|gene|mutation/i
      "变异模块"
    when /disease|cancer|tumor/i
      "疾病模块"
    when /therapy|drug|treatment/i
      "治疗模块"
    when /molecular|profile/i
      "分子特征"
    when /source|publication|citation/i
      "来源模块"
    when /user|sign|login|register/i
      "用户模块"
    when /search|browse|filter/i
      "浏览模块"
    when /comment|revision|review/i
      "协作模块"
    when /admin|manage|config/i
      "管理模块"
    when /accept|reject|submit|status/i
      "状态操作"
    else
      "通用"
    end
  end
end