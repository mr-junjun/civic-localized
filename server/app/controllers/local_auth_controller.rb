# 本地认证控制器 - 支持邮箱密码注册和登录
class LocalAuthController < ApplicationController
  skip_before_action :authenticate_user!, raise: false
  skip_before_action :verify_authenticity_token, raise: false
  
  # 显示登录页面
  def login_page
    render html: login_html.html_safe
  end
  
  # 显示注册页面
  def register_page
    render html: register_html.html_safe
  end
  
  # 登录
  def login
    email = params[:email].to_s.strip.downcase
    password = params[:password].to_s
    
    user = User.find_by(email: email)
    
    if user && user.authenticate(password)
      sign_in(user)
      
      # 返回JSON或重定向
      if request.format.json?
        render json: {
          success: true,
          user: user_json(user),
          redirect_to: user.admin? ? '/admin/' : '/'
        }
      else
        redirect_to user.admin? ? '/admin/' : '/', notice: '登录成功！'
      end
    else
      if request.format.json?
        render json: { success: false, error: '邮箱或密码错误' }, status: 401
      else
        redirect_to '/login', alert: '邮箱或密码错误'
      end
    end
  end
  
  # 注册
  def register
    email = params[:email].to_s.strip.downcase
    password = params[:password].to_s
    password_confirmation = params[:password_confirmation].to_s
    name = params[:name].to_s.strip
    
    # 验证
    if email.blank? || password.blank? || name.blank?
      return render_error('请填写完整信息')
    end
    
    if password != password_confirmation
      return render_error('两次密码输入不一致')
    end
    
    if password.length < 8
      return render_error('密码长度至少8位')
    end
    
    if User.exists?(email: email)
      return render_error('该邮箱已被注册')
    end
    
    # 创建用户
    user = User.new(
      email: email,
      name: name,
      password: password,
      password_confirmation: password_confirmation,
      role: 0,  # 默认curator角色
      username: generate_username(name)
    )
    
    if user.save
      # 创建Authorization
      Authorization.create!(
        provider: 'local',
        uid: email,
        user: user
      )
      
      # 创建API Key
      api_key = ApiKey.create!(bearer: user)
      
      sign_in(user)
      
      if request.format.json?
        render json: {
          success: true,
          user: user_json(user),
          api_token: api_key.token,
          redirect_to: '/'
        }
      else
        redirect_to '/', notice: '注册成功！欢迎加入CIViC'
      end
    else
      render_error(user.errors.full_messages.join(', '))
    end
  rescue => e
    render_error("注册失败: #{e.message}")
  end
  
  # 登出
  def logout
    sign_out
    redirect_to '/login', notice: '已退出登录'
  end
  
  # 当前用户信息
  def me
    if current_user
      render json: { user: user_json(current_user) }
    else
      render json: { user: nil }
    end
  end
  
  private
  
  def render_error(message)
    if request.format.json?
      render json: { success: false, error: message }, status: 400
    else
      redirect_to '/register', alert: message
    end
  end
  
  def user_json(user)
    {
      id: user.id,
      email: user.email,
      name: user.name,
      username: user.username,
      role: user.role,
      isAdmin: user.admin?
    }
  end
  
  def generate_username(name)
    base = name.downcase.gsub(/[^a-z0-9]/, '_')[0..15]
    username = base
    count = 1
    while User.exists?(username: username)
      username = "#{base}_#{count}"
      count += 1
    end
    username
  end
  
  def login_html
    <<~HTML
      <!DOCTYPE html>
      <html lang="zh-CN">
      <head>
        <meta charset="UTF-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <title>CIViC 登录</title>
        <style>
          *{margin:0;padding:0;box-sizing:border-box}
          body{font-family:-apple-system,BlinkMacSystemFont,'Segoe UI',Roboto,'Helvetica Neue',Arial,sans-serif;background:#f0f2f5;min-height:100vh;display:flex;justify-content:center;align-items:center}
          .container{width:400px;max-width:90vw}
          .logo{text-align:center;margin-bottom:24px}
          .logo h1{font-size:28px;color:#1890ff;margin:0;display:flex;align-items:center;justify-content:center;gap:8px}
          .logo p{color:#666;font-size:14px;margin-top:8px}
          .card{background:#fff;border-radius:8px;box-shadow:0 2px 8px rgba(0,0,0,0.08);padding:32px}
          .form-group{margin-bottom:20px}
          .form-group label{display:block;font-size:14px;color:#333;margin-bottom:8px;font-weight:500}
          .form-group input{width:100%;padding:10px 12px;border:1px solid #d9d9d9;border-radius:4px;font-size:14px;transition:all .3s}
          .form-group input:focus{outline:none;border-color:#1890ff;box-shadow:0 0 0 2px rgba(24,144,255,.2)}
          .btn{width:100%;padding:10px 16px;border:none;border-radius:4px;font-size:14px;font-weight:500;cursor:pointer;transition:all .3s}
          .btn-primary{background:#1890ff;color:#fff}
          .btn-primary:hover{background:#40a9ff}
          .btn-primary:disabled{background:#d9d9d9;cursor:not-allowed}
          .error-msg{color:#ff4d4f;font-size:13px;margin-top:8px;display:none}
          .links{text-align:center;margin-top:16px;font-size:14px;color:#666}
          .links a{color:#1890ff;text-decoration:none}
          .links a:hover{text-decoration:underline}
          .divider{margin:20px 0;border-top:1px solid #f0f0f0;position:relative}
          .divider span{position:absolute;top:-10px;left:50%;transform:translateX(-50%);background:#fff;padding:0 8px;color:#999;font-size:12px}
          .oauth-btn{width:100%;padding:10px 16px;border:1px solid #d9d9d9;border-radius:4px;background:#fff;font-size:14px;cursor:pointer;margin-bottom:8px;display:flex;align-items:center;justify-content:center;gap:8px}
          .oauth-btn:hover{border-color:#1890ff}
          .notice{background:#e6f7ff;border:1px solid #91d5ff;color:#1890ff;padding:10px 12px;border-radius:4px;font-size:13px;margin-bottom:16px}
          .alert{background:#fff2f0;border:1px solid #ffccc7;color:#ff4d4f;padding:10px 12px;border-radius:4px;font-size:13px;margin-bottom:16px}
        </style>
      </head>
      <body>
        <div class="container">
          <div class="logo">
            <h1>🧬 CIViC</h1>
            <p>精准医学知识库 · 本地部署</p>
          </div>
          
          <div class="card">
            <form id="loginForm" onsubmit="return handleLogin(event)">
              <div class="form-group">
                <label>邮箱地址</label>
                <input type="email" id="email" placeholder="输入邮箱" required autocomplete="email">
              </div>
              <div class="form-group">
                <label>密码</label>
                <input type="password" id="password" placeholder="输入密码" required autocomplete="current-password">
              </div>
              <div id="error" class="error-msg"></div>
              <button type="submit" class="btn btn-primary" id="submitBtn">登 录</button>
            </form>
            
            <div class="divider"><span>或</span></div>
            
            <button class="oauth-btn" onclick="location.href='/api/auth/developer'">
              🔑 Developer快速登录
            </button>
            
            <div class="links">
              还没有账号？<a href="/register">立即注册</a>
            </div>
          </div>
        </div>
        
        <script>
          function handleLogin(e) {
            e.preventDefault();
            const btn = document.getElementById('submitBtn');
            const error = document.getElementById('error');
            
            btn.disabled = true;
            btn.textContent = '登录中...';
            error.style.display = 'none';
            
            const email = document.getElementById('email').value;
            const password = document.getElementById('password').value;
            
            fetch('/api/auth/login', {
              method: 'POST',
              headers: { 'Content-Type': 'application/json' },
              body: JSON.stringify({ email, password })
            })
            .then(r => r.json())
            .then(data => {
              if (data.success) {
                location.href = data.redirect_to || '/';
              } else {
                error.textContent = data.error || '登录失败';
                error.style.display = 'block';
                btn.disabled = false;
                btn.textContent = '登 录';
              }
            })
            .catch(err => {
              error.textContent = '网络错误，请重试';
              error.style.display = 'block';
              btn.disabled = false;
              btn.textContent = '登 录';
            });
            
            return false;
          }
        </script>
      </body>
      </html>
    HTML
  end
  
  def register_html
    <<~HTML
      <!DOCTYPE html>
      <html lang="zh-CN">
      <head>
        <meta charset="UTF-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <title>CIViC 注册</title>
        <style>
          *{margin:0;padding:0;box-sizing:border-box}
          body{font-family:-apple-system,BlinkMacSystemFont,'Segoe UI',Roboto,'Helvetica Neue',Arial,sans-serif;background:#f0f2f5;min-height:100vh;display:flex;justify-content:center;align-items:center;padding:20px 0}
          .container{width:400px;max-width:90vw}
          .logo{text-align:center;margin-bottom:24px}
          .logo h1{font-size:28px;color:#1890ff;margin:0;display:flex;align-items:center;justify-content:center;gap:8px}
          .logo p{color:#666;font-size:14px;margin-top:8px}
          .card{background:#fff;border-radius:8px;box-shadow:0 2px 8px rgba(0,0,0,0.08);padding:32px}
          .form-group{margin-bottom:16px}
          .form-group label{display:block;font-size:14px;color:#333;margin-bottom:8px;font-weight:500}
          .form-group input{width:100%;padding:10px 12px;border:1px solid #d9d9d9;border-radius:4px;font-size:14px;transition:all .3s}
          .form-group input:focus{outline:none;border-color:#1890ff;box-shadow:0 0 0 2px rgba(24,144,255,.2)}
          .form-group .hint{font-size:12px;color:#999;margin-top:4px}
          .btn{width:100%;padding:10px 16px;border:none;border-radius:4px;font-size:14px;font-weight:500;cursor:pointer;transition:all .3s}
          .btn-primary{background:#1890ff;color:#fff}
          .btn-primary:hover{background:#40a9ff}
          .btn-primary:disabled{background:#d9d9d9;cursor:not-allowed}
          .error-msg{color:#ff4d4f;font-size:13px;margin-top:8px;display:none}
          .links{text-align:center;margin-top:16px;font-size:14px;color:#666}
          .links a{color:#1890ff;text-decoration:none}
          .links a:hover{text-decoration:underline}
          .role-info{background:#f6ffed;border:1px solid #b7eb8f;color:#52c41a;padding:12px;border-radius:4px;font-size:13px;margin-bottom:16px}
          .role-info strong{display:block;margin-bottom:4px}
        </style>
      </head>
      <body>
        <div class="container">
          <div class="logo">
            <h1>🧬 CIViC</h1>
            <p>精准医学知识库 · 本地部署</p>
          </div>
          
          <div class="card">
            <div class="role-info">
              <strong>📢 注册说明</strong>
              新注册用户默认为"策展人"角色，可提交数据修订建议。管理员可后续调整角色权限。
            </div>
            
            <form id="registerForm" onsubmit="return handleRegister(event)">
              <div class="form-group">
                <label>姓名</label>
                <input type="text" id="name" placeholder="真实姓名" required>
              </div>
              <div class="form-group">
                <label>邮箱地址</label>
                <input type="email" id="email" placeholder="user@example.com" required autocomplete="email">
              </div>
              <div class="form-group">
                <label>密码</label>
                <input type="password" id="password" placeholder="至少8位字符" required minlength="8" autocomplete="new-password">
                <div class="hint">密码长度至少8位</div>
              </div>
              <div class="form-group">
                <label>确认密码</label>
                <input type="password" id="password_confirm" placeholder="再次输入密码" required autocomplete="new-password">
              </div>
              <div id="error" class="error-msg"></div>
              <button type="submit" class="btn btn-primary" id="submitBtn">注 册</button>
            </form>
            
            <div class="links">
              已有账号？<a href="/login">立即登录</a>
            </div>
          </div>
        </div>
        
        <script>
          function handleRegister(e) {
            e.preventDefault();
            const btn = document.getElementById('submitBtn');
            const error = document.getElementById('error');
            
            const name = document.getElementById('name').value.trim();
            const email = document.getElementById('email').value.trim();
            const password = document.getElementById('password').value;
            const password_confirm = document.getElementById('password_confirm').value;
            
            if (password !== password_confirm) {
              error.textContent = '两次密码输入不一致';
              error.style.display = 'block';
              return false;
            }
            
            if (password.length < 8) {
              error.textContent = '密码长度至少8位';
              error.style.display = 'block';
              return false;
            }
            
            btn.disabled = true;
            btn.textContent = '注册中...';
            error.style.display = 'none';
            
            fetch('/api/auth/register', {
              method: 'POST',
              headers: { 'Content-Type': 'application/json' },
              body: JSON.stringify({ name, email, password, password_confirmation: password_confirm })
            })
            .then(r => r.json())
            .then(data => {
              if (data.success) {
                location.href = data.redirect_to || '/';
              } else {
                error.textContent = data.error || '注册失败';
                error.style.display = 'block';
                btn.disabled = false;
                btn.textContent = '注 册';
              }
            })
            .catch(err => {
              error.textContent = '网络错误，请重试';
              error.style.display = 'block';
              btn.disabled = false;
              btn.textContent = '注 册';
            });
            
            return false;
          }
        </script>
      </body>
      </html>
    HTML
  end
end
