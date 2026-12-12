#!/usr/bin/env ruby
# Force the linker to keep GoogleUtilities' `NSData (GULGzip)` category in the
# iOS app. Only needed when the app links Firebase (e.g. an FCM push plugin);
# scripts/prepareIos.sh runs it only when a GoogleService-Info.plist is bundled
#
# Why: Firebase calls `+[NSData gul_dataByGzippingData:error:]` when it sends its
# heartbeat with the first Firebase Installations request after launch. Tauri
# links the FCM plugin (and Firebase with it) from a static archive, and a
# category adds no symbol anyone references, so the linker drops its object file
# and the call aborts with "unrecognized selector sent to class NSData": a crash
# on every launch, which App Review rejects. The simulator may never reach that
# call, so scripts/smokeIos.sh also checks the binary for the category
#
# The usual fix, -ObjC, cannot work here: every Tauri plugin archive carries its
# own copy of the Tauri Swift runtime, so loading all ObjC members fails with
# hundreds of duplicate symbols. Instead mark a constant defined in the same
# object file (GULNSDataZlibErrorDomain) as undefined, which makes the linker
# load that one object, category included. Firebase's other categories ship
# their own force-include hooks; this is the only one without
#
# Idempotent. Needs the xcodeproj gem (it ships with fastlane): run it with
# `bundle exec ruby` when the project has a Gemfile, plain `ruby` otherwise

require "xcodeproj"

FLAG = "-Wl,-u,_GULNSDataZlibErrorDomain"

apple = File.expand_path("../src-tauri/gen/apple", __dir__)
proj_path = Dir.glob(File.join(apple, "*.xcodeproj")).first
abort("forceLinkIosGzipCategory: no .xcodeproj under gen/apple (run 'tauri ios init' first)") unless proj_path

project = Xcodeproj::Project.open(proj_path)
target = project.targets.find { |t| t.name.end_with?("_iOS") }
abort("forceLinkIosGzipCategory: no *_iOS target in #{File.basename(proj_path)}") unless target

target.build_configurations.each do |config|
  flags = Array(config.build_settings["OTHER_LDFLAGS"] || "$(inherited)")
  flags = flags.flat_map(&:split)
  flags << FLAG unless flags.include?(FLAG)
  config.build_settings["OTHER_LDFLAGS"] = flags
end
project.save
puts "forceLinkIosGzipCategory: #{target.name} OTHER_LDFLAGS += #{FLAG} for " \
     "#{target.build_configurations.map(&:name).join(', ')}"
