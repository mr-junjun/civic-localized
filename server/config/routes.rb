Rails.application.routes.draw do
  root to: "static#index"

  get "/sign_in" =>"static#index"

  scope "api", defaults: { format: :json } do
    get "/status", to: "static#status"
    post "/graphql", to: "graphql#execute"
    get "/auth/:provider/callback" => "sessions#create"
    get "/sign_out" => "sessions#destroy", as: :signout
    post "/upload_profile_image" => "profile_images#upload"
    
    # 本地部署登录（旧方式保留兼容）
    get "/local_login", to: "local_sessions#show_login"
    post "/local_login", to: "local_sessions#create"
    
    # 本地邮箱密码认证
    get "/auth/login", to: "local_auth#login_page"
    post "/auth/login", to: "local_auth#login"
    get "/auth/register", to: "local_auth#register_page"
    post "/auth/register", to: "local_auth#register"
    get "/auth/logout", to: "local_auth#logout"
    get "/auth/me", to: "local_auth#me"
    
    # 本地管理后台API
    get "/admin/users", to: "admin/admin#users"
    post "/admin/users", to: "admin/admin#create_user"
    patch "/admin/users/:id", to: "admin/admin#update_user"
    delete "/admin/users/:id", to: "admin/admin#delete_user"
    get "/admin/sync-status", to: "admin/admin#sync_status"
    post "/admin/run-sync", to: "admin/admin#run_sync"
    get "/admin/review-queue", to: "admin/admin#review_queue"
    post "/admin/review/:id", to: "admin/admin#process_review"
    get "/admin/dictionary", to: "admin/admin#dictionary"
    post "/admin/dictionary", to: "admin/admin#save_dictionary"
    get "/admin/stats", to: "admin/admin#stats"

    if Rails.env.development?
      post "/auth/:provider/callback" => "sessions#create"
    end
  end

  get "/links" => "links#redirect"
  get "links/:idtype/:id" => "links#redirect"
  get "/genes/:id" => "links#redirect_legacy_gene_id"

  get "/api/graphiql" => "graphiql#show"

  get "/curation-chat", to: "chats/chats#new", defaults: { chat_type: "curation" }, as: :curation_chat
  get "/mcp-chat", to: "chats/chats#new", defaults: { chat_type: "mcp" }, as: :mcp_chat

  get "/chats/shared/:public_id", to: "chats/shared_chats#show", as: :shared_chat

  namespace :chats, path: "chats" do
    root to: "chats#index"
    resources :chats, path: "" do
      member do
        post :share
        delete :unshare
      end
      resources :messages, only: [ :create ]
    end
    resources :models, only: [ :index, :show ] do
      collection do
        post :refresh
      end
    end
  end

  require "sidekiq/web"
  require "sidekiq/cron/web"
  mount Sidekiq::Web, at: "/jobs", constraints: UserLoggedInConstraint.new
  mount SolidErrors::Engine, at: "/errors", constraints: UserLoggedInConstraint.new
  
  # Trestle管理后台 - 仅管理员可访问
  mount Trestle::Engine, at: "/admin", constraints: UserLoggedInConstraint.new
end
