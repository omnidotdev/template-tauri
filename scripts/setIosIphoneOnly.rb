#!/usr/bin/env ruby
# Make the iOS app target iPhone-only (TARGETED_DEVICE_FAMILY = 1).
#
# Why: `tauri ios init` regenerates gen/apple (gitignored) with the default
# iPhone + iPad family ("1,2"), and an iPad build traps at launch on the iOS 27
# SDK: UIKit requires an iPad app to adopt the UIScene lifecycle through a
# static scene manifest, which the generated project lacks
# (tauri-apps/tauri#15719). Declaring iPad also makes App Store Connect require
# 13" iPad screenshots and has App Review exercise an iPad layout the app was
# never designed for. Apple lets an app ADD iPad support in a later update but
# never remove it once shipped, so iPhone-only keeps both options open. iPads
# still run the app in iPhone compatibility mode
#
# Idempotent. Uses the xcodeproj gem (it ships with fastlane), so run it with
# `bundle exec ruby` where a Gemfile exists

require "xcodeproj"

apple = File.expand_path("../src-tauri/gen/apple", __dir__)
proj_path = Dir.glob(File.join(apple, "*.xcodeproj")).first
abort("setIosIphoneOnly: no .xcodeproj under gen/apple (run 'tauri ios init' first)") unless proj_path

project = Xcodeproj::Project.open(proj_path)
target = project.targets.find { |t| t.name.end_with?("_iOS") }
abort("setIosIphoneOnly: no *_iOS target in #{File.basename(proj_path)}") unless target

# Set it on the target AND the project-level configs, so no inherited "1,2" is
# left anywhere in the pbxproj (the CI step greps the whole file)
(target.build_configurations + project.build_configurations).each do |config|
  config.build_settings["TARGETED_DEVICE_FAMILY"] = "1"
end
project.save
puts "setIosIphoneOnly: #{target.name} TARGETED_DEVICE_FAMILY = 1 for " \
     "#{target.build_configurations.map(&:name).join(', ')}"
