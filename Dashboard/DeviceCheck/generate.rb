require 'xcodeproj'
p = Xcodeproj::Project.new("DeviceCheck.xcodeproj")
t = p.new_target(:ui_test_bundle, "DeviceCheck", :ios, '26.0')
t.add_file_references([p.main_group.new_file("DeviceCheck.swift")])
t.build_configurations.each do |config|
  config.build_settings.merge!({"CODE_SIGN_STYLE"=>"Automatic","PRODUCT_BUNDLE_IDENTIFIER"=>"in.sidekick.voicecheck","GENERATE_INFOPLIST_FILE"=>"YES","SWIFT_VERSION"=>"5.0","TARGETED_DEVICE_FAMILY"=>"1"})
end
p.save
s=Xcodeproj::XCScheme.new
s.add_build_target(t)
s.add_test_target(t)
s.save_as(p.path,"DeviceCheck",true)
