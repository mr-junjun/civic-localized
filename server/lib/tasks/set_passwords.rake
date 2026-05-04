namespace :local do
  desc '设置用户密码'
  task set_passwords: :environment do
    require 'bcrypt'
    
    [['admin@local.dev', 'admin123'],
     ['curator@local.dev', 'curator123'],
     ['editor@local.dev', 'editor123']].each do |email, pwd|
      u = User.find_by(email: email)
      if u
        u.update_column(:password_digest, BCrypt::Password.create(pwd))
        puts "#{email} 密码已设置"
      end
    end
  end
end
