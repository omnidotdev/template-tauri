#!/usr/bin/env ruby
# Add GoogleService-Info.plist to the iOS app target's Resources build phase
#
# Why: Firebase reads the plist from the app bundle at launch, but a file merely
# placed in gen/apple/<app>_iOS/ is NOT part of the target: Tauri's generated
# Xcode project is a traditional pbxproj (no PBXFileSystemSynchronizedRootGroup),
# so the file never lands in the .app. FirebaseApp.configure then throws "could
# not find a valid GoogleService-Info.plist" and the app crashes at launch. This
# adds it to the Resources build phase explicitly
#
# Idempotent, and a no-op when no plist is on disk (Firebase not used). Needs
# the xcodeproj gem (it ships with fastlane): run it with `bundle exec ruby` when
# the project has a Gemfile, plain `ruby` otherwise

require "xcodeproj"

apple = File.expand_path("../src-tauri/gen/apple", __dir__)
proj_path = Dir.glob(File.join(apple, "*.xcodeproj")).first
abort("addIosPlistToTarget: no .xcodeproj under gen/apple (run 'tauri ios init' first)") unless proj_path

group_dir = Dir.glob(File.join(apple, "*_iOS")).first
abort("addIosPlistToTarget: no *_iOS group dir under gen/apple") unless group_dir
plist_abs = File.join(group_dir, "GoogleService-Info.plist")
unless File.exist?(plist_abs)
  puts "addIosPlistToTarget: no GoogleService-Info.plist on disk, skipping (Firebase not used)"
  exit 0
end

project = Xcodeproj::Project.open(proj_path)
target = project.targets.find { |t| t.name.end_with?("_iOS") }
abort("addIosPlistToTarget: no *_iOS target in #{File.basename(proj_path)}") unless target

already = target.resources_build_phase.files.any? do |bf|
  bf.file_ref.respond_to?(:path) &&
    bf.file_ref.path.to_s.end_with?("GoogleService-Info.plist")
end
if already
  puts "addIosPlistToTarget: plist already in #{target.name} resources, nothing to do"
  exit 0
end

# Reference it from the app's own group so the stored path stays project-relative
group = project.main_group.find_subpath(File.basename(group_dir), true)
ref = group.new_reference(plist_abs)
target.add_resources([ref])
project.save
puts "addIosPlistToTarget: added GoogleService-Info.plist to #{target.name} Resources build phase"
