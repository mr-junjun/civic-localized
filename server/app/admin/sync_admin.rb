# 数据同步管理
Trestle.resource(:sync, name: "数据同步", singular: true) do
  menu do
    item :sync, icon: "fa fa-sync", label: "数据同步"
  end
  
  # 不使用数据库模型
  collection do
    [OpenStruct.new(id: 1)]
  end
  
  # 自定义页面
  form do
    # 同步状态
    panel "同步状态" do
      sync_state = get_sync_state
      
      if sync_state[:last_sync_time]
        para "上次同步时间: #{sync_state[:last_sync_time]}"
      else
        para "尚未执行过同步"
      end
      
      if sync_state[:last_check_count]
        para "已检查ID数量: #{sync_state[:last_check_count]}"
      end
    end
    
    # 同步操作按钮
    panel "同步操作" do
      div class: "sync-actions" do
        # 全量更新按钮
        button_to "执行全量更新",
          run_sync_admin_sync_path(mode: 'full'),
          method: :post,
          class: "btn btn-primary",
          data: { confirm: "确定要执行全量更新吗？这将从官网同步所有数据，可能需要较长时间。" }
        
        # 增量更新按钮
        button_to "执行增量更新",
          run_sync_admin_sync_path(mode: 'incremental'),
          method: :post,
          class: "btn btn-info",
          style: "margin-top: 10px;",
          data: { confirm: "确定要执行增量更新吗？将同步最近变更的数据。" }
      end
    end
    
    # 数据统计
    panel "数据统计" do
      stats = get_data_stats
      
      table class: "table table-striped" do
        tr do
          th "数据表"
          th "记录数"
        end
        
        stats.each do |name, count|
          tr do
            td name
            td count
          end
        end
      end
    end
    
    # 同步日志
    panel "最近同步日志" do
      logs = get_sync_logs
      
      if logs.any?
        table class: "table table-condensed" do
          tr do
            th "时间"
            th "操作"
            th "结果"
          end
          
          logs.last(10).each do |log|
            tr do
              td log[:time]
              td log[:action]
              td do
                status_tag(log[:status], log[:status] == 'success' ? :success : :danger)
              end
            end
          end
        end
      else
        para "暂无同步日志"
      end
    end
  end
  
  controller do
    # 执行同步
    def run_sync
      mode = params[:mode] || 'incremental'
      
      sync_script = Rails.root.join('lib', 'tasks', 'sync_civic_full.rake')
      
      unless File.exist?(sync_script)
        flash[:error] = "同步脚本不存在"
        redirect_to admin_sync_path
        return
      end
      
      # 记录同步开始
      log_sync_start(mode)
      
      # 异步执行同步（使用后台线程）
      Thread.new do
        begin
          if mode == 'full'
            # 执行全量同步
            result = system("cd #{Rails.root} && bundle exec rake civic:sync_full RAILS_ENV=#{Rails.env}")
          else
            # 执行增量同步
            result = system("cd #{Rails.root} && bundle exec rake civic:sync_incremental RAILS_ENV=#{Rails.env}")
          end
          
          log_sync_complete(mode, result ? 'success' : 'failed')
        rescue => e
          log_sync_complete(mode, "error: #{e.message}")
        end
      end
      
      flash[:success] = "#{mode == 'full' ? '全量' : '增量'}同步已启动，请稍后刷新页面查看结果"
      redirect_to admin_sync_path
    end
    
    private
    
    def get_sync_state
      state_file = Rails.root.join('tmp', 'civic_sync_state.json')
      
      if File.exist?(state_file)
        data = JSON.parse(File.read(state_file))
        {
          last_sync_time: data['last_sync_time'],
          last_check_count: data['last_check_count']
        }
      else
        {}
      end
    end
    
    def get_data_stats
      conn = ActiveRecord::Base.connection
      {
        'Genes' => conn.select_value('SELECT COUNT(*) FROM features WHERE feature_instance_type = \'Features::Gene\'') rescue 'N/A',
        'Variants' => conn.select_value('SELECT COUNT(*) FROM variants') rescue 'N/A',
        'Molecular Profiles' => conn.select_value('SELECT COUNT(*) FROM molecular_profiles') rescue 'N/A',
        'Evidence Items' => conn.select_value('SELECT COUNT(*) FROM evidence_items') rescue 'N/A',
        'Diseases' => conn.select_value('SELECT COUNT(*) FROM diseases') rescue 'N/A',
        'Therapies' => conn.select_value('SELECT COUNT(*) FROM therapies') rescue 'N/A',
        'Clinical Trials' => conn.select_value('SELECT COUNT(*) FROM clinical_trials') rescue 'N/A',
        'Sources' => conn.select_value('SELECT COUNT(*) FROM sources') rescue 'N/A',
        'Phenotypes' => conn.select_value('SELECT COUNT(*) FROM phenotypes') rescue 'N/A',
        'Assertions' => conn.select_value('SELECT COUNT(*) FROM assertions') rescue 'N/A'
      }
    end
    
    def get_sync_logs
      log_file = Rails.root.join('tmp', 'civic_sync_logs.json')
      
      if File.exist?(log_file)
        JSON.parse(File.read(log_file), symbolize_names: true)
      else
        []
      end
    end
    
    def log_sync_start(mode)
      log_file = Rails.root.join('tmp', 'civic_sync_logs.json')
      
      logs = File.exist?(log_file) ? JSON.parse(File.read(log_file)) : []
      
      logs << {
        time: Time.now.strftime('%Y-%m-%d %H:%M:%S'),
        action: "#{mode == 'full' ? '全量' : '增量'}同步开始",
        status: 'running'
      }
      
      File.write(log_file, JSON.pretty_generate(logs.last(100)))
    end
    
    def log_sync_complete(mode, status)
      log_file = Rails.root.join('tmp', 'civic_sync_logs.json')
      state_file = Rails.root.join('tmp', 'civic_sync_state.json')
      
      logs = File.exist?(log_file) ? JSON.parse(File.read(log_file)) : []
      
      logs << {
        time: Time.now.strftime('%Y-%m-%d %H:%M:%S'),
        action: "#{mode == 'full' ? '全量' : '增量'}同步完成",
        status: status == 'success' ? 'success' : 'failed'
      }
      
      File.write(log_file, JSON.pretty_generate(logs.last(100)))
      
      # 更新状态
      state = {
        last_sync_time: Time.now.strftime('%Y-%m-%d %H:%M:%S'),
        last_sync_mode: mode
      }
      File.write(state_file, JSON.pretty_generate(state))
    end
  end
end