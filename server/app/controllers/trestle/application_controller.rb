# Trestle管理后台基类控制器 - 强制权限检查
# 所有Trestle admin资源都会继承这个控制器

module Trestle
  class ApplicationController < ActionController::Base
    # 保护免受CSRF攻击
    protect_from_forgery with: :exception
    
    # 在所有action之前检查权限
    before_action :require_admin!
    
    private
    
    def require_admin!
      # 从session获取当前用户
      current_user = User.find_by(id: session[:user_id])
      
      # 检查是否为管理员
      unless current_user && current_user.admin?
        flash[:error] = "需要管理员权限才能访问此页面"
        redirect_to main_app.login_path
        return false
      end
      
      @current_user = current_user
    end
    
    def current_user
      @current_user
    end
    
    helper_method :current_user
  end
end
