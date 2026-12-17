// swift-tools-version:6.0
//
// Third-party libraries for the Introspective app and its frameworks.
//
// Every remote package is pinned to an exact version. Each library the app's
// frameworks share is wrapped in a dynamic product so it is linked once,
// instead of being copied into every framework that uses it.
//
// Vendor/ holds libraries copied into the repository, each with its license:
// - Presentr 1.9 (no Swift package for this version); loads its resources from Bundle.module.
// - WSTagsField 5.4.0 from github.com/TimeDelta/WSTagsField at 9c629c4, with this repo's
//   change to add the chosen suggestion as a tag (formerly tracked under Pods/).
// - SwiftyMocky 4.0.0 runtime at a431fa7, with the dictionary literal fix the Podfile applied.
// - SwiftHamcrest 2.2.4, built under the module name Hamcrest that the tests import.

import PackageDescription

let package = Package(
	name: "IntrospectiveDependencies",
	platforms: [.iOS(.v18)],
	products: [
		.library(name: "SwiftDateLibrary", type: .dynamic, targets: ["SwiftDateLibrary"]),
		.library(name: "CSVLibrary", type: .dynamic, targets: ["CSVLibrary"]),
		.library(name: "NotificationBannerLibrary", type: .dynamic, targets: ["NotificationBannerLibrary"]),
		.library(name: "CalendarKitLibrary", type: .dynamic, targets: ["CalendarKitLibrary"]),
		.library(name: "InstructionsLibrary", type: .dynamic, targets: ["InstructionsLibrary"]),
		.library(name: "AAInfographicsLibrary", type: .dynamic, targets: ["AAInfographicsLibrary"]),
		.library(name: "Presentr", type: .dynamic, targets: ["Presentr"]),
		.library(name: "WSTagsField", type: .dynamic, targets: ["WSTagsField"]),
		// Only the unit test bundle links these, so they stay static.
		.library(name: "SwiftyMocky", targets: ["SwiftyMocky"]),
		.library(name: "Hamcrest", targets: ["Hamcrest"]),
	],
	dependencies: [
		.package(url: "https://github.com/malcommac/SwiftDate.git", exact: "6.0.3"),
		.package(url: "https://github.com/yaslab/CSV.swift.git", exact: "2.3.1"),
		.package(url: "https://github.com/Daltron/NotificationBanner.git", exact: "3.2.1"),
		.package(url: "https://github.com/SnapKit/SnapKit.git", exact: "5.6.0"),
		.package(url: "https://github.com/cbpowell/MarqueeLabel.git", exact: "4.3.2"),
		.package(url: "https://github.com/richardtop/CalendarKit.git", exact: "1.1.15"),
		.package(url: "https://github.com/ephread/Instructions.git", exact: "2.3.0"),
		.package(url: "https://github.com/AAChartModel/AAChartKit-Swift.git", exact: "9.5.0"),
	],
	targets: [
		.target(
			name: "SwiftDateLibrary",
			dependencies: [.product(name: "SwiftDate", package: "SwiftDate")],
			path: "Sources/SwiftDateLibrary"
		),
		.target(
			name: "CSVLibrary",
			dependencies: [.product(name: "CSV", package: "CSV.swift")],
			path: "Sources/CSVLibrary"
		),
		.target(
			name: "NotificationBannerLibrary",
			dependencies: [
				.product(name: "NotificationBannerSwift", package: "NotificationBanner"),
				.product(name: "SnapKit", package: "SnapKit"),
				.product(name: "MarqueeLabel", package: "MarqueeLabel"),
			],
			path: "Sources/NotificationBannerLibrary"
		),
		.target(
			name: "CalendarKitLibrary",
			dependencies: [.product(name: "CalendarKit", package: "CalendarKit")],
			path: "Sources/CalendarKitLibrary"
		),
		.target(
			name: "InstructionsLibrary",
			dependencies: [.product(name: "Instructions", package: "Instructions")],
			path: "Sources/InstructionsLibrary"
		),
		.target(
			name: "AAInfographicsLibrary",
			dependencies: [.product(name: "AAInfographics", package: "AAChartKit-Swift")],
			path: "Sources/AAInfographicsLibrary"
		),
		.target(
			name: "Presentr",
			path: "Vendor/Presentr/Sources",
			resources: [
				.process("AlertViewController.xib"),
				.copy("Montserrat-Regular.ttf"),
				.copy("SourceSansPro-Regular.ttf"),
			]
		),
		.target(
			name: "WSTagsField",
			path: "Vendor/WSTagsField/Sources"
		),
		.target(
			name: "SwiftyMocky",
			path: "Vendor/SwiftyMocky/Sources",
			exclude: ["Mock.swifttemplate"]
		),
		.target(
			name: "Hamcrest",
			path: "Vendor/SwiftHamcrest/Sources"
		),
	],
	swiftLanguageModes: [.v5]
)
