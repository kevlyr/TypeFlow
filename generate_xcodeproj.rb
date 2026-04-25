require "rubygems"
Gem.use_paths(Dir.home + "/.gem/ruby/2.6.0")
require "xcodeproj"

project_path = "TypeFlow.xcodeproj"
File.delete(File.join(project_path, "project.pbxproj")) if File.exist?(File.join(project_path, "project.pbxproj"))

project = Xcodeproj::Project.new(project_path)
project.root_object.attributes["LastSwiftUpdateCheck"] = "2640"
project.root_object.attributes["LastUpgradeCheck"] = "2640"

app_target = project.new_target(:application, "TypeFlow", :ios, "17.0")
keyboard_target = project.new_target(:app_extension, "TypeFlowKeyboard", :ios, "17.0")

project.products_group.set_source_tree("<group>")

main_group = project.main_group
app_group = main_group.new_group("TypeFlowApp", "TypeFlowApp")
keyboard_group = main_group.new_group("TypeFlowKeyboard", "TypeFlowKeyboard")
shared_group = main_group.new_group("Shared", "Shared")

app_files = %w[
  TypeFlowApp.swift
  SettingsView.swift
]

shared_files = %w[
  AppConfig.swift
  SuggestionModels.swift
  GeminiClient.swift
]

keyboard_files = %w[
  KeyboardViewController.swift
]

app_files.each do |file|
  ref = app_group.new_file(file)
  app_target.add_file_references([ref])
end

shared_files.each do |file|
  ref = shared_group.new_file(file)
  app_target.add_file_references([ref])
  keyboard_target.add_file_references([ref])
end

keyboard_files.each do |file|
  ref = keyboard_group.new_file(file)
  keyboard_target.add_file_references([ref])
end

app_target.build_configurations.each do |config|
  config.build_settings["INFOPLIST_FILE"] = "TypeFlowApp/Info.plist"
  config.build_settings["PRODUCT_BUNDLE_IDENTIFIER"] = "com.kevinluo.typeflow"
  config.build_settings["SWIFT_VERSION"] = "5.0"
  config.build_settings["CODE_SIGN_ENTITLEMENTS"] = "TypeFlowApp/TypeFlowApp.entitlements"
  config.build_settings["IPHONEOS_DEPLOYMENT_TARGET"] = "17.0"
  config.build_settings["TARGETED_DEVICE_FAMILY"] = "1,2"
  config.build_settings["GENERATE_INFOPLIST_FILE"] = "NO"
  config.build_settings["CURRENT_PROJECT_VERSION"] = "1"
  config.build_settings["MARKETING_VERSION"] = "1.0"
  config.build_settings["DEVELOPMENT_TEAM"] = ""
  config.build_settings["ENABLE_PREVIEWS"] = "YES"
end

keyboard_target.build_configurations.each do |config|
  config.build_settings["INFOPLIST_FILE"] = "TypeFlowKeyboard/Info.plist"
  config.build_settings["PRODUCT_BUNDLE_IDENTIFIER"] = "com.kevinluo.typeflow.keyboard"
  config.build_settings["SWIFT_VERSION"] = "5.0"
  config.build_settings["CODE_SIGN_ENTITLEMENTS"] = "TypeFlowKeyboard/TypeFlowKeyboard.entitlements"
  config.build_settings["IPHONEOS_DEPLOYMENT_TARGET"] = "17.0"
  config.build_settings["TARGETED_DEVICE_FAMILY"] = "1,2"
  config.build_settings["GENERATE_INFOPLIST_FILE"] = "NO"
  config.build_settings["CURRENT_PROJECT_VERSION"] = "1"
  config.build_settings["MARKETING_VERSION"] = "1.0"
  config.build_settings["DEVELOPMENT_TEAM"] = ""
  config.build_settings["APPLICATION_EXTENSION_API_ONLY"] = "YES"
  config.build_settings["SKIP_INSTALL"] = "YES"
end

copy_phase = app_target.new_copy_files_build_phase("Embed App Extensions")
copy_phase.symbol_dst_subfolder_spec = :plug_ins
copy_phase.add_file_reference(keyboard_target.product_reference, true)

project.save
