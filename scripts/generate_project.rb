#!/usr/bin/env ruby
# Regenerates Aurora.xcodeproj.
#
# You rarely need this. The project points at the App, Shared and AuroraWidgets folders
# as a whole, so files added there are picked up by Xcode without touching the project.
# Run this only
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
WIDGETS_NAME = 'AuroraWidgets'
UI_TESTS_NAME = 'AuroraUITests'

FileUtils.rm_rf(PROJECT_PATH)
project = Xcodeproj::Project.new(PROJECT_PATH, false, 77)
project.root_object.attributes['BuildIndependentTargetsInParallel'] = '1'
project.root_object.development_region = 'en'
project.root_object.known_regions = %w[en Base]
project.root_object.preferred_project_object_version = '77'

# Build settings live in Config so they can be read and diffed as text.
config_group = project.main_group.new_group('Config', 'Config')
xcconfig = config_group.new_file('Aurora.xcconfig')
widgets_xcconfig = config_group.new_file('AuroraWidgets.xcconfig')
config_group.new_file('Shared.xcconfig')
ui_tests_xcconfig = config_group.new_file('AuroraUITests.xcconfig')
config_group.new_file('Local.xcconfig.example')
config_group.new_file('Aurora-Info.plist')
config_group.new_file('AuroraWidgets-Info.plist')
config_group.new_file('Aurora.entitlements')
# Signed into the app instead when Local.xcconfig switches iCloud on.
config_group.new_file('AuroraCloud.entitlements')
config_group.new_file('AuroraWidgets.entitlements')

target = project.new_target(:application, TARGET_NAME, :ios, '17.0', nil, :swift)

# The widget is an app extension, built into the app.
widgets = project.new_target(:app_extension, WIDGETS_NAME, :ios, '17.0', nil, :swift)
widgets.build_configurations.each do |config|
  config.base_configuration_reference = widgets_xcconfig
  config.build_settings = {
    'SDKROOT' => 'iphoneos',
    'LD_RUNPATH_SEARCH_PATHS' => ['$(inherited)', '@executable_path/Frameworks', '@executable_path/../../Frameworks'],
  }
end
target.add_dependency(widgets)
embed = target.new_copy_files_build_phase('Embed Foundation Extensions')
embed.symbol_dst_subfolder_spec = :plug_ins
embed.add_file_reference(widgets.product_reference, true).settings = { 'ATTRIBUTES' => ['RemoveHeadersOnCopy'] }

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
[target, widgets, ui_tests].each do |each_target|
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

# The source folders are synchronized: whatever is on disk is in the target. The Shared
# folder is in both the app and its widget.
{
  'App' => [target],
  'Shared' => [target, widgets],
  'AuroraWidgets' => [widgets],
  'AppUITests' => [ui_tests],
}.each_with_index do |(path, members), index|
  folder = project.new(Xcodeproj::Project::Object::PBXFileSystemSynchronizedRootGroup)
  folder.path = path
  folder.source_tree = '<group>'
  project.main_group.children.insert(index, folder)
  members.each { |member| member.file_system_synchronized_groups << folder }
end

# AuroraCore is a local Swift package.
package = project.new(Xcodeproj::Project::Object::XCLocalSwiftPackageReference)
package.relative_path = 'Packages/AuroraCore'
project.root_object.package_references << package

[target, widgets].each do |each_target|
  core = project.new(Xcodeproj::Project::Object::XCSwiftPackageProductDependency)
  core.product_name = 'AuroraCore'
  each_target.package_product_dependencies << core

  core_build_file = project.new(Xcodeproj::Project::Object::PBXBuildFile)
  core_build_file.product_ref = core
  each_target.frameworks_build_phase.files << core_build_file
end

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
