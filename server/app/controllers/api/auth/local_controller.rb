# 本地用户登录API
class Api::Auth::LocalController < ApplicationController
  skip_before_action :authorize_token
  respond_to :json

  # 本地登录
  def login
    email = params[:email].to_s.strip.downcase
    password = params[:password]
    
    user = User.find_by(email: email)
    
    if user.nil?
      return render json: { error: '用户不存在' }, status: 404
    end
    
    if user.password_digest.blank?
      return render json: { error: '该用户未设置密码，请联系管理员' }, status: 400
    end
    
    if user.authenticate(password)
      sign_in(user)
      api_key = user.api_keys.first || ApiKey.create!(bearer: user)
      
      render json: {
        success: true,
        user: {
          id: user.id,
          email: user.email,
          name: user.name,
          username: user.username,
          role: user.role,
          display_name: user.display_name
        },
        api_token: api_key.token
      }
    else
      render json: { error: '密码错误' }, status: 401
    end
  end
  
  def logout
    sign_out
    render json: { success: true, message: '已退出登录' }
  end
  
  def me
    if current_user
      render json: {
        signed_in: true,
        user: {
          id: current_user.id,
          email: current_user.email,
          name: current_user.name,
          username: current_user.username,
          role: current_user.role,
          display_name: current_user.display_name
        }
      }
    else
      render json: { signed_in: false, user: nil }
    end
  end
end
