#!/usr/bin/env ruby
# Regenerates Aurora.xcodeproj.
#
# You rarely need this. The project points at the App folder as a whole, so files
# added there are picked up by Xcode without touching the project. Run this only
# to change the project's structure: targets, packages, or configuration files.
#
#   gem install xcodeproj
#   ruby scripts/generate_project.rb
#
# Requires xcodeproj 1.26 or newer. The project opens in Xcode 16 or newer.

require 'fileutils'
require 'xcodeproj'

ROOT = File.expand_path('..', __dir__)
PROJECT_PATH = File.join(ROOT, 'Aurora.xcodeproj')
TARGET_NAME = 'Aurora'
UI_TESTS_NAME = 'AuroraUITests'

FileUtils.rm_rf(PROJECT_PATH)
project = Xcodeproj::Project.new(PROJECT_PATH, false, 77)
project.root_object.attributes['BuildIndependentTargetsInParallel'] = '1'
project.root_object.development_region = 'en'
project.root_object.known_regions = %w[en Base]
project.root_object.preferred_project_object_version = '77'

# Build settings live in Config/Aurora.xcconfig so they can be read and diffed as text.
config_group = project.main_group.new_group('Config', 'Config')
xcconfig = config_group.new_file('Aurora.xcconfig')
ui_tests_xcconfig = config_group.new_file('AuroraUITests.xcconfig')
config_group.new_file('Local.xcconfig.example')
# Signed into the app only when Local.xcconfig switches iCloud backup on.
config_group.new_file('Aurora.entitlements')

target = project.new_target(:application, TARGET_NAME, :ios, '17.0', nil, :swift)

# The UI smoke tests launch the app in a simulator and open every screen.
ui_tests = project.new_target(:ui_test_bundle, UI_TESTS_NAME, :ios, '17.0', nil, :swift)
ui_tests.add_dependency(target)
ui_tests.build_configurations.each do |config|
  config.base_configuration_reference = ui_tests_xcconfig
  config.build_settings = {
    'SDKROOT' => 'iphoneos',
    'LD_RUNPATH_SEARCH_PATHS' => ['$(inherited)', '@executable_path/Frameworks', '@loader_path/Frameworks'],
  }
end
project.root_object.attributes['TargetAttributes'] = {
  ui_tests.uuid => { 'TestTargetID' => target.uuid },
}

# The generator links system frameworks through paths tied to one SDK version. Swift
# links the frameworks it imports on its own, so those references are dropped.
[target, ui_tests].each do |each_target|
  each_target.frameworks_build_phase.files.to_a.each(&:remove_from_project)
end
if (frameworks = project.main_group['Frameworks'])
  frameworks.recursive_children.reverse_each(&:remove_from_project)
  frameworks.remove_from_project
end
target.build_configurations.each do |config|
  config.base_configuration_reference = xcconfig
  config.build_settings = {
    'SDKROOT' => 'iphoneos',
    'LD_RUNPATH_SEARCH_PATHS' => ['$(inherited)', '@executable_path/Frameworks'],
  }
end

project.build_configurations.each do |config|
  # The app's own deployment target comes from the xcconfig.
  config.build_settings.delete('IPHONEOS_DEPLOYMENT_TARGET')
end

# The App folder is synchronized: whatever is on disk is in the target.
app_folder = project.new(Xcodeproj::Project::Object::PBXFileSystemSynchronizedRootGroup)
app_folder.path = 'App'
app_folder.source_tree = '<group>'
project.main_group.children.insert(0, app_folder)
target.file_system_synchronized_groups << app_folder

ui_tests_folder = project.new(Xcodeproj::Project::Object::PBXFileSystemSynchronizedRootGroup)
ui_tests_folder.path = 'AppUITests'
ui_tests_folder.source_tree = '<group>'
project.main_group.children.insert(1, ui_tests_folder)
ui_tests.file_system_synchronized_groups << ui_tests_folder

# AuroraCore is a local Swift package.
package = project.new(Xcodeproj::Project::Object::XCLocalSwiftPackageReference)
package.relative_path = 'Packages/AuroraCore'
project.root_object.package_references << package

core = project.new(Xcodeproj::Project::Object::XCSwiftPackageProductDependency)
core.product_name = 'AuroraCore'
target.package_product_dependencies << core

core_build_file = project.new(Xcodeproj::Project::Object::PBXBuildFile)
core_build_file.product_ref = core
target.frameworks_build_phase.files << core_build_file

# Identifiers derived from names, so regenerating the project gives the same file.
project.predictabilize_uuids
project.save

# A shared scheme, so `xcodebuild -scheme Aurora` works on a fresh clone and in CI.
scheme = Xcodeproj::XCScheme.new
scheme.add_build_target(target)
scheme.add_test_target(ui_tests)
scheme.set_launch_target(target)
scheme.save_as(PROJECT_PATH, TARGET_NAME, true)

puts "Wrote #{PROJECT_PATH}"
