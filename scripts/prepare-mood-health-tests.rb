#!/usr/bin/env ruby
# Uses the xcodeproj gem that ships with the runner's Ruby tools.
# Generate a focused test target without changing the legacy suite.
require 'xcodeproj'

Dir.chdir(File.expand_path('..', __dir__))
project = Xcodeproj::Project.open('Introspective.xcodeproj')
app = project.targets.find { |target| target.name == 'Introspective' }
raise 'Missing Introspective target' unless app
name = 'MoodHealthTests'
target = project.targets.find { |item| item.name == name }
unless target
  target = project.new_target(:unit_test_bundle, name, :ios, '18.0')
  group = project.main_group.new_group(name, name)
  target.add_file_references([group.new_file('MoodHealthExchangeTests.swift')])
  target.add_dependency(app)
end

Dir.glob(File.join(name, '**', '*.swift')).sort.each do |source|
  test_file = source.delete_prefix("#{name}/")
  next if target.source_build_phase.files_references.any? { |ref| ref.path == test_file }
  raise "Missing native test source #{test_file}" unless File.exist?(File.join(name, test_file))
  group = project.main_group.groups.find { |item| item.name == name }
  target.add_file_references([group.new_file(test_file)])
end

# Compile the production transfer cells into the hostless lifecycle tests.
%w[
  Introspective/HealthKitDataTestUtil.swift
  Introspective/UI/RecordData/Activities/RecordActivityDefinitionTableViewCell.swift
  Introspective/UI/RecordData/Activities/ActivityTagsTableViewCell.swift
  Introspective/UI/RecordData/Activities/ActivityDefinitionTagsTableViewCell.swift
  Introspective/UI/RecordData/Activities/ActivityRemindersViewController.swift
  Introspective/UI/ActiveImportTableViewCell.swift
  Introspective/UI/Settings/Export/ActiveExportTableViewCell.swift
  Introspective/UI/Results/ResultsProcessing.swift
  Introspective/UI/Query/QueryInspectionDefinition.swift
  Introspective/UI/Query/QueryInspectionService.swift
  Introspective/UI/Query/QueryInspectionViewController.swift
  TestSupport/UITestFixtures.swift
  TestSupport/UITestFixtureLoader.swift
  TestSupport/UILaunchProfile.swift
  Introspective/UI/Explore/MetricContextViewController.swift
  Introspective/UI/Explore/ActivityLevelsViewController.swift
  Introspective/UI/Explore/PinnedQueryDashboardService.swift
  Introspective/UI/Explore/PinnedQueryDashboardViewController.swift
  Introspective/UI/RecordData/LostItemsViewController.swift
  Introspective/UI/RecordData/Mood/MoodTrackingViewController.swift
  Introspective/UI/RecordData/Mood/MoodRemindersViewController.swift
  Introspective/UI/RecordData/Mood/MoodWheelView.swift
  Introspective/UI/RecordData/Mood/MoodWheelViewController.swift
  Introspective/UI/Explore/HealthLibraryViewController.swift
  Introspective/UI/Results/HealthRecordDetailViewController.swift
  Introspective/UI/Results/HealthRecordAttachmentsViewController.swift
  Introspective/UI/RecordData/Stress/StressCheckInViewController.swift
  Introspective/UI/RecordData/Stress/StressorsViewController.swift
  Introspective/UI/RecordData/Stress/StressGuideViewController.swift
  Introspective/UI/RecordData/Stress/StressReviewViewController.swift
  Introspective/UI/RecordData/Stress/StressRemindersViewController.swift
].each do |path|
  reference = project.files.find { |file| file.real_path.to_s == File.expand_path(path) }
  raise "Missing production source #{path}" unless reference
  target.add_file_references([reference]) unless target.source_build_phase.files_references.include?(reference)
end

# Compile the actual app graph sources into the hostless regression target.
# They depend on production frameworks, not on the app's entry point or UI state.
%w[XYGraphDataGenerator SingleSampleTypeXYGraphDataGenerator].each do |basename|
  path = File.expand_path("Introspective/UI/Graphing/GraphDataGenerators/#{basename}.swift")
  reference = project.files.find { |file| file.real_path.to_s == path }
  raise "Missing production graph source #{path}" unless reference
  unless target.source_build_phase.files_references.include?(reference)
    target.add_file_references([reference])
  end
end

# Exercise the actual chart controller lifecycle without launching the application.
chart_path = File.expand_path('Introspective/UI/Graphing/GraphTypes/BasicXYGraph/BasicXYChartViewController.swift')
chart_reference = project.files.find { |file| file.real_path.to_s == chart_path }
raise 'Missing production chart controller source' unless chart_reference
unless target.source_build_phase.files_references.include?(chart_reference)
  target.add_file_references([chart_reference])
end

target.build_configurations.each do |config|
  app_config = app.build_configurations.find { |item| item.name == config.name }
  raise "Missing app configuration #{config.name}" unless app_config
  # The app's Swift packages are linked below, not the legacy test/mocking ones.
  %w[TEST_HOST BUNDLE_LOADER TEST_TARGET_NAME].each { |key| config.build_settings.delete(key) }
  config.build_settings.merge!(
    'PRODUCT_NAME' => '$(TARGET_NAME)',
    'PRODUCT_MODULE_NAME' => name,
    'PRODUCT_BUNDLE_IDENTIFIER' => 'com.bnova.Introspective.MoodHealthTests',
    'SWIFT_VERSION' => '5.0',
    'GENERATE_INFOPLIST_FILE' => 'YES',
    'FRAMEWORK_SEARCH_PATHS' => ['$(inherited)', '$(BUILT_PRODUCTS_DIR)'],
    'LD_RUNPATH_SEARCH_PATHS' => ['$(inherited)', '@executable_path/Frameworks', '@loader_path/Frameworks'],
    'ENABLE_USER_SCRIPT_SANDBOXING' => 'NO'
  )
end
# Bundle the same versioned model and dynamic frameworks used by the app.
model = project.objects.find do |object|
  object.is_a?(Xcodeproj::Project::Object::XCVersionGroup) && object.path == 'Introspective.xcdatamodeld'
end
raise 'Missing production Core Data model' unless model
target.resources_build_phase.add_file_reference(model, true)
embed = target.copy_files_build_phases.find { |phase| phase.name == 'Embed production frameworks' }
embed ||= target.new_copy_files_build_phase('Embed production frameworks')
embed.dst_subfolder_spec = '10'
app.copy_files_build_phases.select { |phase| phase.dst_subfolder_spec == '10' }.each do |phase|
  phase.files.each do |file|
    next unless file.file_ref && file.file_ref.path.end_with?('.framework')
    copied = embed.add_file_reference(file.file_ref, true)
    copied.settings = { 'ATTRIBUTES' => ['CodeSignOnCopy', 'RemoveHeadersOnCopy'] }
  end
end
# Link and embed the same Swift package products as the app.
linked_products = target.package_product_dependencies.map(&:product_name)
app.package_product_dependencies.each do |app_product|
  next if linked_products.include?(app_product.product_name)
  product = project.new(Xcodeproj::Project::Object::XCSwiftPackageProductDependency)
  product.product_name = app_product.product_name
  product.package = app_product.package if app_product.package
  target.package_product_dependencies << product
  linked = project.new(Xcodeproj::Project::Object::PBXBuildFile)
  linked.product_ref = product
  target.frameworks_build_phase.files << linked
  embedded = project.new(Xcodeproj::Project::Object::PBXBuildFile)
  embedded.product_ref = product
  embedded.settings = { 'ATTRIBUTES' => ['CodeSignOnCopy', 'RemoveHeadersOnCopy'] }
  embed.files << embedded
end
raise 'MoodHealthTests must link the app packages' if target.package_product_dependencies.empty?

# Xcode copies a Swift package's resource bundle only into top-level products
# such as the app. This bundle runs hostless, so Bundle.main is xctest and each
# library's Bundle.module looks beside the code that asks for it. That code can
# be in the embedded framework or in this test bundle, so copy each bundle to
# both places and sign the framework again.
resource_phase_name = 'Copy package resources into embedded frameworks'
resource_phase = target.shell_script_build_phases.find { |phase| phase.name == resource_phase_name }
resource_phase ||= target.new_shell_script_build_phase(resource_phase_name)
resource_phase.always_out_of_date = '1'
resource_phase.shell_script = <<~'SCRIPT'
  set -euo pipefail
  embedded_frameworks="$TARGET_BUILD_DIR/$FRAMEWORKS_FOLDER_PATH"
  test_bundle_resources="$TARGET_BUILD_DIR/$UNLOCALIZED_RESOURCES_FOLDER_PATH"
  copy_module_bundles() {
    module_name="$1"
    framework_name="$2"
    copied_count=0
    for resource_bundle in "$BUILT_PRODUCTS_DIR"/*_"$module_name".bundle; do
      [ -d "$resource_bundle" ] || continue
      framework_path="$embedded_frameworks/$framework_name.framework"
      if [ ! -d "$framework_path" ]; then
        echo "error: $framework_name.framework is not embedded for $(basename "$resource_bundle")"
        exit 1
      fi
      for destination in "$framework_path" "$test_bundle_resources"; do
        rm -rf "$destination/$(basename "$resource_bundle")"
        cp -RL "$resource_bundle" "$destination/"
      done
      if [ "${CODE_SIGNING_ALLOWED:-YES}" = YES ]; then
        /usr/bin/codesign --force --sign "${EXPANDED_CODE_SIGN_IDENTITY:--}" \
          --timestamp=none --preserve-metadata=identifier,entitlements,flags "$framework_path"
      fi
      copied_count=$((copied_count + 1))
    done
    echo "$module_name: copied $copied_count resource bundle(s) into $framework_name.framework and the test bundle"
    if [ "$copied_count" = 0 ] && [ "${3:-optional}" = required ]; then
      echo "error: no resource bundle for $module_name in $BUILT_PRODUCTS_DIR"
      exit 1
    fi
  }
  copy_module_bundles AAInfographics AAInfographicsLibrary required
  copy_module_bundles Presentr Presentr required
  copy_module_bundles Instructions InstructionsLibrary
  copy_module_bundles CalendarKit CalendarKitLibrary
  copy_module_bundles NotificationBannerSwift NotificationBannerLibrary
  copy_module_bundles MarqueeLabel NotificationBannerLibrary
  copy_module_bundles SnapKit NotificationBannerLibrary
  copy_module_bundles SwiftDate SwiftDateLibrary
  copy_module_bundles CSV CSVLibrary
SCRIPT
# Run after the frameworks are embedded.
target.build_phases.delete(resource_phase)
target.build_phases << resource_phase

project.save

scheme = Xcodeproj::XCScheme.new('Introspective.xcodeproj/xcshareddata/xcschemes/CI-CD.xcscheme')
scheme.test_action.testables = [Xcodeproj::XCScheme::TestAction::TestableReference.new(target)]
scheme.test_action.build_configuration = 'Debug'
# Debug builds of a package's Bundle.module look in this folder first. Xcode
# builds every package resource bundle into the build products folder.
products_folder = if ENV['CI_DERIVED_DATA']
  File.join(ENV['CI_DERIVED_DATA'], 'Build/Products/Debug-iphonesimulator')
else
  '$(BUILT_PRODUCTS_DIR)'
end
scheme.test_action.should_use_launch_scheme_args_env = false
scheme.test_action.environment_variables = Xcodeproj::XCScheme::EnvironmentVariables.new([
  { key: 'PACKAGE_RESOURCE_BUNDLE_PATH', value: products_folder, enabled: true }
])
# Include production sources compiled into the hostless bundle as well as frameworks.
scheme.test_action.code_coverage_enabled = true
scheme.test_action.add_code_coverage_target(Xcodeproj::XCScheme::BuildableReference.new(target))
scheme.add_build_target(target, false)
scheme.save_as('Introspective.xcodeproj', name, true)
puts 'Prepared independent MoodHealthTests target and scheme'
