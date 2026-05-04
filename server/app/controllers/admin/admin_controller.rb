# CIViC 本地管理后台API控制器
# 提供用户管理、同步状态、审核队列等管理功能

class Admin::AdminController < ApplicationController
  skip_before_action :authenticate_user!, raise: false
  before_action :require_admin_api, except: [:status, :stats]
  
  # 系统状态（公开）
  def status
    render json: {
      status: 'ok',
      rails: 'running',
      database: check_database,
      redis: check_redis,
      version: 'CIViC v2 本地部署'
    }
  rescue => e
    render json: { status: 'error', message: e.message }, status: 500
  end
  
  # 用户列表
  def users
    users = User.all.order(:id)
    render json: {
      users: users.map { |u| user_json(u) }
    }
  end
  
  # 创建用户
  def create_user
    email = params[:email].to_s.strip
    name = params[:name].to_s.strip
    role = params[:role].to_i
    
    unless email.present? && name.present?
      return render json: { error: '邮箱和姓名不能为空' }, status: 400
    end
    
    if User.exists?(email: email)
      return render json: { error: '该邮箱已存在' }, status: 400
    end
    
    user = User.create!(
      email: email,
      name: name,
      role: role,
      username: generate_username(name)
    )
    
    # 创建Authorization
    Authorization.create!(
      provider: 'developer',
      uid: email,
      user: user
    )
    
    # 创建API Key
    api_key = ApiKey.create!(bearer: user)
    
    render json: {
      user: user_json(user),
      api_token: api_key.token
    }
  rescue => e
    render json: { error: e.message }, status: 500
  end
  
  # 更新用户
  def update_user
    user = User.find_by(id: params[:id])
    unless user
      return render json: { error: '用户不存在' }, status: 404
    end
    
    update_attrs = {}
    update_attrs[:name] = params[:name] if params[:name].present?
    update_attrs[:role] = params[:role] if params[:role].present?
    user.update!(update_attrs)
    
    render json: { user: user_json(user) }
  rescue => e
    render json: { error: e.message }, status: 500
  end
  
  # 删除用户
  def delete_user
    user = User.find_by(id: params[:id])
    unless user
      return render json: { error: '用户不存在' }, status: 404
    end
    
    if user.id == current_user.id
      return render json: { error: '不能删除自己' }, status: 400
    end
    
    user.destroy
    render json: { success: true }
  rescue => e
    render json: { error: e.message }, status: 500
  end
  
  # 同步状态
  def sync_status
    state_file = Rails.root.join('lib/scripts/.sync_state.json')
    
    if File.exist?(state_file)
      state = JSON.parse(File.read(state_file))
      render json: {
        lastSyncTime: state['last_sync_time'],
        lastCheckedIds: state['last_checked_ids']&.keys&.count || 0
      }
    else
      render json: {
        lastSyncTime: nil,
        message: '尚未执行过同步'
      }
    end
  rescue => e
    render json: { error: e.message }, status: 500
  end
  
  # 执行同步
  def run_sync
    sync_script = Rails.root.join('lib/scripts/civic_incremental_sync.py')
    
    unless File.exist?(sync_script)
      return render json: { error: '同步脚本不存在' }, status: 404
    end
    
    # 异步执行同步
    Thread.new do
      system("python3 #{sync_script}")
    end
    
    render json: {
      message: '同步已启动，请稍后查看状态',
      started_at: Time.now.iso8601
    }
  rescue => e
    render json: { error: e.message }, status: 500
  end
  
  # 审核队列
  def review_queue
    review_file = Rails.root.join('lib/scripts/.review_requests.json')
    
    if File.exist?(review_file)
      data = JSON.parse(File.read(review_file))
      render json: data
    else
      render json: { requests: [] }
    end
  rescue => e
    render json: { error: e.message }, status: 500
  end
  
  # 处理审核
  def process_review
    review_file = Rails.root.join('lib/scripts/.review_requests.json')
    
    unless File.exist?(review_file)
      return render json: { error: '审核队列为空' }, status: 404
    end
    
    data = JSON.parse(File.read(review_file))
    request = data['requests'].find { |r| r['id'] == params[:id] }
    
    unless request
      return render json: { error: '审核项不存在' }, status: 404
    end
    
    action = params[:action_type] # 'accept' or 'reject'
    
    if action == 'accept'
      # TODO: 实现接受逻辑
      request['status'] = 'accepted'
      request['reviewed_at'] = Time.now.iso8601
      request['reviewed_by'] = current_user.email
    elsif action == 'reject'
      request['status'] = 'rejected'
      request['reviewed_at'] = Time.now.iso8601
      request['reviewed_by'] = current_user.email
    end
    
    File.write(review_file, JSON.pretty_generate(data))
    
    render json: { success: true, request: request }
  rescue => e
    render json: { error: e.message }, status: 500
  end
  
  # 汉化字典
  def dictionary
    dict_file = Rails.root.join('../public/translate.js')
    
    if File.exist?(dict_file)
      content = File.read(dict_file)
      match = content.match(/const translations = (\{[\s\S]*?\});/)
      
      if match
        # 简单提取字典内容
        render json: { 
          content: match[1],
          raw: content
        }
      else
        render json: { error: '字典格式错误' }, status: 500
      end
    else
      render json: { error: '字典文件不存在' }, status: 404
    end
  rescue => e
    render json: { error: e.message }, status: 500
  end
  
  # 保存汉化字典
  def save_dictionary
    dict_file = Rails.root.join('../public/translate.js')
    
    # 生成新的字典文件
    content = generate_dict_js(params[:translations])
    File.write(dict_file, content)
    
    render json: { success: true, message: '字典已保存' }
  rescue => e
    render json: { error: e.message }, status: 500
  end
  
  # 数据统计
  
  def stats
    result = {}
    # 使用原始SQL避免模型依赖问题
    conn = ActiveRecord::Base.connection
    result[:users] = conn.select_value('SELECT COUNT(*) FROM users')
    result[:features] = conn.select_value('SELECT COUNT(*) FROM features') rescue 'N/A'
    result[:variants] = conn.select_value('SELECT COUNT(*) FROM variants') rescue 'N/A'
    result[:evidence_items] = conn.select_value('SELECT COUNT(*) FROM evidence_items') rescue 'N/A'
    result[:molecular_profiles] = conn.select_value('SELECT COUNT(*) FROM molecular_profiles') rescue 'N/A'
    result[:diseases] = conn.select_value('SELECT COUNT(*) FROM diseases') rescue 'N/A'
    result[:therapies] = conn.select_value('SELECT COUNT(*) FROM therapies') rescue 'N/A'
    result[:sources] = conn.select_value('SELECT COUNT(*) FROM sources') rescue 'N/A'
    render json: result
  rescue => e
    render json: { error: e.message }, status: 500
  end

  private
  
  def require_admin_api
    # 支持API Token认证或Session认证
    unless current_user&.admin? || admin_by_token?
      render json: { error: '需要管理员权限' }, status: 403
    end
  end
  
  def admin_by_token?
    token = request.headers['Authorization']&.sub('Bearer ', '')
    return false if token.blank?
    begin
      api_key = ApiKey.find_by_token(token)
      api_key&.bearer&.admin?
    rescue
      false
    end
  end
  
  def admin_user
    # 优先使用Token认证的用户
    token = request.headers['Authorization']&.sub('Bearer ', '')
    if token
      api_key = ApiKey.find_by(token: token)
      return api_key.bearer if api_key&.bearer&.admin?
    end
    current_user if current_user&.admin?
  end
  
  def user_json(user)
    {
      id: user.id,
      email: user.email,
      name: user.name,
      username: user.username,
      role: user.role,
      createdAt: user.created_at&.iso8601
    }
  end
  
  def generate_username(name)
    # 生成唯一用户名
    base = name.downcase.gsub(/[^a-z0-9]/, '_')[0..15]
    username = base
    count = 1
    while User.exists?(username: username)
      username = "#{base}_#{count}"
      count += 1
    end
    username
  end
  
  def check_database
    ActiveRecord::Base.connection.execute("SELECT 1")
    'connected'
  rescue
    'error'
  end
  
  def check_redis
    Redis.new.ping
    'connected'
  rescue
    'error'
  end
  
  def generate_dict_js(translations)
    <<~JS
      // CIViC界面汉化脚本 v8.0
      // 本地管理后台生成 - #{Time.now.strftime('%Y-%m-%d %H:%M')}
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
                if (typeof zh === 'string') {
                  text = text.replace(new RegExp(en, 'g'), zh);
                }
              }
              node.nodeValue = text;
            }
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
