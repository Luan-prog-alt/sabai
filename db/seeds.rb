# This file should ensure the existence of records required to run the application in every environment (production,
# development, test). The code here should be idempotent so that it can be executed at any point in every environment.
# The data can then be loaded with the bin/rails db:seed command (or created alongside the database with db:setup).
#
# Example:
#
#   ["Action", "Comedy", "Drama", "Horror"].each do |genre_name|
#     MovieGenre.find_or_create_by!(name: genre_name)
#   end

(1..4).each do |number|
  email = ENV.fetch("SABAI_ADMIN_#{number}_EMAIL", nil)
  password = ENV.fetch("SABAI_ADMIN_#{number}_PASSWORD", nil)
  next if email.blank? && password.blank?
  raise ArgumentError, "Both email and password are required for admin #{number}" if email.blank? || password.blank?

  admin = User.find_or_initialize_by(email: email)
  admin.assign_attributes(role: :admin, name: admin.name.presence || "Sabai Admin #{number}", password: password)
  admin.save!
end
