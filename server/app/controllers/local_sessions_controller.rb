class LocalSessionsController < ApplicationController
  # 本地登录不需要认证
  skip_before_action :authenticate_user!, raise: false
  skip_before_action :verify_authenticity_token, only: [:create], raise: false
  
  def show_login
    render html: %{
      <!DOCTYPE html>
      <html lang="zh-CN">
      <head>
        <meta charset="UTF-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <title>CIViC 本地登录</title>
        <style>
          * { box-sizing: border-box; margin: 0; padding: 0; }
          body { font-family: -apple-system, BlinkMacSystemFont, sans-serif; background: linear-gradient(135deg, #667eea 0%, #764ba2 100%); min-height: 100vh; display: flex; justify-content: center; align-items: center; }
          .card { background: #fff; border-radius: 16px; box-shadow: 0 20px 60px rgba(0,0,0,0.3); padding: 48px; width: 420px; }
          h1 { text-align: center; color: #333; margin-bottom: 8px; font-size: 28px; }
          .subtitle { text-align: center; color: #888; margin-bottom: 36px; }
          .form-group { margin-bottom: 24px; }
          label { display: block; margin-bottom: 8px; color: #555; font-weight: 500; }
          input { width: 100%; padding: 14px 18px; border: 2px solid #e0e0e0; border-radius: 10px; font-size: 16px; transition: border-color 0.2s; }
          input:focus { outline: none; border-color: #667eea; }
          .btn { width: 100%; padding: 16px; background: linear-gradient(135deg, #667eea 0%, #764ba2 100%); color: #fff; border: none; border-radius: 10px; font-size: 18px; font-weight: 600; cursor: pointer; transition: transform 0.2s; }
          .btn:hover { transform: translateY(-2px); }
          .notice { text-align: center; margin-top: 20px; color: #999; font-size: 13px; }
        </style>
      </head>
      <body>
        <div class="card">
          <h1>🧬 CIViC</h1>
          <p class="subtitle">精准医学知识库 · 本地部署</p>
          <form method="POST" action="/api/local_login">
            <div class="form-group">
              <label>邮箱地址</label>
              <input type="email" name="email" value="admin@local.dev" required autofocus>
            </div>
            <button type="submit" class="btn">登 录</button>
          </form>
          <p class="notice">本地部署版 · Developer模式</p>
        </div>
      </body>
      </html>
    }.squish.html_safe
  end
  
  def create
    email = params[:email].to_s.strip
    
    # 查找Authorization记录
    auth = Authorization.find_by(provider: 'developer', uid: email)
    
    if auth&.user
      sign_in(auth.user)
      # 返回JSON或重定向
      respond_to do |format|
        format.html { redirect_to '/', notice: '登录成功！' }
        format.json { render json: { status: 'ok', user: { id: auth.user.id, email: auth.user.email, name: auth.user.name } } }
      end
    else
      respond_to do |format|
        format.html { render html: '<script>alert("用户不存在，请先创建账户"); history.back();</script>'.html_safe }
        format.json { render json: { error: 'User not found' }, status: 404 }
      end
    end
  rescue => e
    Rails.logger.error "Login error: #{e.message}"
    respond_to do |format|
      format.html { render html: '<script>alert("登录失败"); history.back();</script>'.html_safe }
      format.json { render json: { error: e.message }, status: 500 }
    end
  end
end
