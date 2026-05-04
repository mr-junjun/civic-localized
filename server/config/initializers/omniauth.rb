# 本地部署：启用Developer登录
civic_github_key = ENV["CIVIC_GITHUB_KEY"] || Rails.application.credentials&.github_key
civic_github_secret = ENV["CIVIC_GITHUB_SECRET"] || Rails.application.credentials&.github_secret

civic_orcid_key = ENV["CIVIC_ORCID_KEY"] || Rails.application.credentials&.orcid_key
civic_orcid_secret = ENV["CIVIC_ORCID_SECRET"] || Rails.application.credentials&.orcid_secret

civic_google_key = ENV["CIVIC_GOOGLE_KEY"] || Rails.application.credentials&.google_key
civic_google_secret = ENV["CIVIC_GOOGLE_SECRET"] || Rails.application.credentials&.google_secret

Rails.application.config.middleware.use OmniAuth::Builder do
  configure do |config|
    config.path_prefix = "/api/auth"
  end
  
  # 第三方OAuth（需要注册才能用）
  provider :github, civic_github_key, civic_github_secret
  provider :orcid, civic_orcid_key, civic_orcid_secret, authorize_params: { scope: "/authenticate" }, client_options: { token_url: "https://pub.orcid.org/oauth/token" }
  provider :google_oauth2, civic_google_key, civic_google_secret
  
  # 本地开发登录（无需OAuth）
  provider :developer,
    fields: [:email, :name],
    uid_field: :email
end
