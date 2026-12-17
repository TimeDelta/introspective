#!/usr/bin/env ruby
# Select the existing UI target without building the legacy unit-test mocks.
require 'xcodeproj'
Dir.chdir(File.expand_path('..', __dir__))
project = Xcodeproj::Project.open('Introspective.xcodeproj')
target = project.targets.find { |item| item.name == 'IntrospectiveUITests' }
raise 'Missing IntrospectiveUITests target' unless target
# The UI runner needs SwiftDate only. Catch a missing or widened package link
# before compiling the full application.
products = target.package_product_dependencies.map(&:product_name).sort
raise "UI runner must link only SwiftDateLibrary, found #{products}" unless products == ['SwiftDateLibrary']
embedded = target.copy_files_build_phases.select { |phase| phase.dst_subfolder_spec == '10' }
                 .flat_map(&:files).filter_map { |file| file.product_ref&.product_name }
raise 'Missing SwiftDate embedding in UI runner' unless embedded.include?('SwiftDateLibrary')
scheme = Xcodeproj::XCScheme.new('Introspective.xcodeproj/xcshareddata/xcschemes/CI-CD.xcscheme')
testable = Xcodeproj::XCScheme::TestAction::TestableReference.new(target)
testable.parallelizable = true
scheme.test_action.testables = [testable]
scheme.add_build_target(target, false)
scheme.save_as('Introspective.xcodeproj', 'UIRegressionTests', true)
puts 'Prepared UIRegressionTests scheme for the original UI suite'
