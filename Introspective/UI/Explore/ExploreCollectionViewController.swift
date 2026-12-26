//
//  ExploreCollectionViewController.swift
//  Introspective
//
//  Created by Bryan Nova on 9/13/18.
//  Copyright © 2018 Bryan Nova. All rights reserved.
//

import UIKit

import Common
import Queries

final class ExploreCollectionViewController: UICollectionViewController {
	// MARK: - Static Variables

	private typealias Me = ExploreCollectionViewController

	private static let queryCellReuseIdentifier = "query"
	private static let graphCellReuseIdentifier = "graph"
	private static let unifiedViewCellReuseIdentifier = "unifiedView"
	private static let timelineCellReuseIdentifier = "timeline"
	private static let dashboardCellReuseIdentifier = "pinnedQueries"
	private static let healthDataCellReuseIdentifier = "healthData"
	private static let moodLinksCellReuseIdentifier = "moodLinks"
	private static let doseScheduleCellReuseIdentifier = "doseSchedule"

	private static let log = Log()

	// MARK: - UIViewController Overrides

	final override func viewDidLoad() {
		super.viewDidLoad()
		collectionView.register(PinnedQueryExploreCell.self, forCellWithReuseIdentifier: Me.dashboardCellReuseIdentifier)
		collectionView.register(HealthDataExploreCell.self, forCellWithReuseIdentifier: Me.healthDataCellReuseIdentifier)
		collectionView.register(MoodLinksExploreCell.self, forCellWithReuseIdentifier: Me.moodLinksCellReuseIdentifier)
		collectionView.register(DoseScheduleExploreCell.self, forCellWithReuseIdentifier: Me.doseScheduleCellReuseIdentifier)
		navigationItem.rightBarButtonItem = UIBarButtonItem(title: "Time Coverage", style: .plain, target: self, action: #selector(showTimeCoverage))
		navigationItem.rightBarButtonItems = [navigationItem.rightBarButtonItem!, UIBarButtonItem(title: "Activity Levels", style: .plain, target: self, action: #selector(showActivityLevels))]
		observe(selector: #selector(showResultsScreen), name: .showResultsScreen)
	}

	@objc private func showActivityLevels() { pushToNavigationController(ActivityLevelsViewController(style: .grouped)) }

	@objc private func showTimeCoverage() {
		pushToNavigationController(TimeCoverageViewController(style: .grouped))
	}

	deinit {
		NotificationCenter.default.removeObserver(self)
	}

	// MARK: - UICollectionViewDataSource

	final override func numberOfSections(in _: UICollectionView) -> Int {
		1
	}

	final override func collectionView(_: UICollectionView, numberOfItemsInSection _: Int) -> Int {
		7
	}

	final override func collectionView(
		_ collectionView: UICollectionView,
		cellForItemAt indexPath: IndexPath
	) -> UICollectionViewCell {
		if indexPath.row == 0 {
			return collectionView.dequeueReusableCell(withReuseIdentifier: Me.queryCellReuseIdentifier, for: indexPath)
		}
		if indexPath.row == 1 {
			return collectionView.dequeueReusableCell(withReuseIdentifier: Me.graphCellReuseIdentifier, for: indexPath)
		}
		if indexPath.row == 2 {
			return collectionView.dequeueReusableCell(
				withReuseIdentifier: Me.timelineCellReuseIdentifier,
				for: indexPath
			)
		}
		if indexPath.row == 3 {
			return collectionView.dequeueReusableCell(withReuseIdentifier: Me.dashboardCellReuseIdentifier, for: indexPath)
		}
		if indexPath.row == 4 {
			return collectionView.dequeueReusableCell(withReuseIdentifier: Me.healthDataCellReuseIdentifier, for: indexPath)
		}
		if indexPath.row == 5 {
			return collectionView.dequeueReusableCell(withReuseIdentifier: Me.moodLinksCellReuseIdentifier, for: indexPath)
		}
		if indexPath.row == 6 {
			return collectionView.dequeueReusableCell(withReuseIdentifier: Me.doseScheduleCellReuseIdentifier, for: indexPath)
		}

		Me.log.error("Unknown row when trying to create UICollectionViewCell: %d", indexPath.row)
		return UICollectionViewCell()
	}

	// MARK: - UICollectionViewDelegate

	final override func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
		if indexPath.row == 4 {
			pushToNavigationController(HealthLibraryViewController())
			return
		}
		if indexPath.row == 5 {
			pushToNavigationController(MoodAssociationsViewController())
			return
		}
		if indexPath.row == 6 {
			pushToNavigationController(DoseScheduleViewController())
			return
		}
		guard indexPath.row == 3 else { return }
		let dashboard = PinnedQueryDashboardViewController(style: .grouped)
		dashboard.showRecords = { [weak self] records in
			guard let self = self else { return }
			let results = self.viewController(named: "results", fromStoryboard: "Results") as! ResultsViewController
			results.backButtonTitle = "Pinned Queries"
			results.query = records.query; results.samples = records.samples
			self.navigationController?.pushViewController(results, animated: false)
		}
		pushToNavigationController(dashboard)
	}

	final override func collectionView(_: UICollectionView, shouldShowMenuForItemAt indexPath: IndexPath) -> Bool {
		indexPath.row == 1
	}

	final override func collectionView(
		_: UICollectionView,
		canPerformAction _: Selector,
		forItemAt _: IndexPath,
		withSender _: Any?
	) -> Bool {
		true
	}

	final override func collectionView(
		_: UICollectionView,
		performAction _: Selector,
		forItemAt _: IndexPath,
		withSender _: Any?
	) {}

	// MARK: - Received Notifications

	@objc private final func showResultsScreen(notification: Notification) {
		if let query: Query = value(for: .query, from: notification) {
			let resultsController = viewController(
				named: "results",
				fromStoryboard: "Results"
			) as! ResultsViewController
			query.runQuery { (result: QueryResult?, error: Error?) in
				if let error = error {
					DispatchQueue.main.async {
						resultsController.showError(title: String(localized: "Failed to run query"), error: error)
					}
					Me.log.error("Query returned error: %@", errorInfo(error))
					return
				}
				resultsController.samples = result?.samples
			}
			resultsController.query = query
			if let navigationController = navigationController {
				resultsController.backButtonTitle = navigationController.topViewController?.navigationItem.title
				navigationController.pushViewController(resultsController, animated: false)
			} else {
				Me.log.error("no navigation controller found")
			}
		}
	}
}

private final class PinnedQueryExploreCell: UICollectionViewCell {
	override init(frame: CGRect) {
		super.init(frame: frame)
		contentView.backgroundColor = .secondarySystemBackground
		let icon = UIImageView(image: UIImage(systemName: "pin.fill"))
		icon.contentMode = .scaleAspectFit; icon.tintColor = .label
		let label = UILabel(); label.text = "Pinned Queries"; label.font = .systemFont(ofSize: 11)
		label.numberOfLines = 2; label.textAlignment = .center; label.textColor = .label
		icon.translatesAutoresizingMaskIntoConstraints = false; label.translatesAutoresizingMaskIntoConstraints = false
		contentView.addSubview(icon); contentView.addSubview(label)
		NSLayoutConstraint.activate([icon.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 3),
			icon.centerXAnchor.constraint(equalTo: contentView.centerXAnchor), icon.heightAnchor.constraint(equalToConstant: 32),
			icon.widthAnchor.constraint(equalToConstant: 32), label.topAnchor.constraint(equalTo: icon.bottomAnchor, constant: 2),
			label.leadingAnchor.constraint(equalTo: contentView.leadingAnchor), label.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
			label.bottomAnchor.constraint(lessThanOrEqualTo: contentView.bottomAnchor, constant: -1)])
		isAccessibilityElement = true; accessibilityLabel = "Pinned Queries"; accessibilityTraits = .button
		accessibilityIdentifier = "pinnedQueriesExplore"
	}
	required init?(coder: NSCoder) { fatalError("Use init(frame:)") }
}

private final class HealthDataExploreCell: UICollectionViewCell {
	override init(frame: CGRect) {
		super.init(frame: frame)
		contentView.backgroundColor = .secondarySystemBackground
		let icon = UIImageView(image: UIImage(systemName: "heart.text.square"))
		icon.contentMode = .scaleAspectFit; icon.tintColor = .label
		let label = UILabel(); label.text = "Health Data"; label.font = .systemFont(ofSize: 11)
		label.numberOfLines = 2; label.textAlignment = .center; label.textColor = .label
		icon.translatesAutoresizingMaskIntoConstraints = false; label.translatesAutoresizingMaskIntoConstraints = false
		contentView.addSubview(icon); contentView.addSubview(label)
		NSLayoutConstraint.activate([icon.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 3),
			icon.centerXAnchor.constraint(equalTo: contentView.centerXAnchor), icon.heightAnchor.constraint(equalToConstant: 32),
			icon.widthAnchor.constraint(equalToConstant: 32), label.topAnchor.constraint(equalTo: icon.bottomAnchor, constant: 2),
			label.leadingAnchor.constraint(equalTo: contentView.leadingAnchor), label.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
			label.bottomAnchor.constraint(lessThanOrEqualTo: contentView.bottomAnchor, constant: -1)])
		isAccessibilityElement = true; accessibilityLabel = "Health Data"; accessibilityTraits = .button
		accessibilityIdentifier = "healthDataExplore"
	}
	required init?(coder: NSCoder) { fatalError("Use init(frame:)") }
}

private final class MoodLinksExploreCell: UICollectionViewCell {
	override init(frame: CGRect) {
		super.init(frame: frame)
		contentView.backgroundColor = .secondarySystemBackground
		let icon = UIImageView(image: UIImage(systemName: "chart.dots.scatter"))
		icon.contentMode = .scaleAspectFit; icon.tintColor = .label
		let label = UILabel(); label.text = String(localized: "Mood Links"); label.font = .systemFont(ofSize: 11)
		label.numberOfLines = 2; label.textAlignment = .center; label.textColor = .label
		icon.translatesAutoresizingMaskIntoConstraints = false; label.translatesAutoresizingMaskIntoConstraints = false
		contentView.addSubview(icon); contentView.addSubview(label)
		NSLayoutConstraint.activate([icon.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 3),
			icon.centerXAnchor.constraint(equalTo: contentView.centerXAnchor), icon.heightAnchor.constraint(equalToConstant: 32),
			icon.widthAnchor.constraint(equalToConstant: 32), label.topAnchor.constraint(equalTo: icon.bottomAnchor, constant: 2),
			label.leadingAnchor.constraint(equalTo: contentView.leadingAnchor), label.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
			label.bottomAnchor.constraint(lessThanOrEqualTo: contentView.bottomAnchor, constant: -1)])
		isAccessibilityElement = true; accessibilityLabel = String(localized: "Mood Links"); accessibilityTraits = .button
		accessibilityIdentifier = "moodLinksExplore"
	}
	required init?(coder: NSCoder) { fatalError("Use init(frame:)") }
}

private final class DoseScheduleExploreCell: UICollectionViewCell {
	override init(frame: CGRect) {
		super.init(frame: frame)
		contentView.backgroundColor = .secondarySystemBackground
		let icon = UIImageView(image: UIImage(systemName: "pills"))
		icon.contentMode = .scaleAspectFit; icon.tintColor = .label
		let label = UILabel(); label.text = String(localized: "Dose Schedule"); label.font = .systemFont(ofSize: 11)
		label.numberOfLines = 2; label.textAlignment = .center; label.textColor = .label
		icon.translatesAutoresizingMaskIntoConstraints = false; label.translatesAutoresizingMaskIntoConstraints = false
		contentView.addSubview(icon); contentView.addSubview(label)
		NSLayoutConstraint.activate([icon.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 3),
			icon.centerXAnchor.constraint(equalTo: contentView.centerXAnchor), icon.heightAnchor.constraint(equalToConstant: 32),
			icon.widthAnchor.constraint(equalToConstant: 32), label.topAnchor.constraint(equalTo: icon.bottomAnchor, constant: 2),
			label.leadingAnchor.constraint(equalTo: contentView.leadingAnchor), label.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
			label.bottomAnchor.constraint(lessThanOrEqualTo: contentView.bottomAnchor, constant: -1)])
		isAccessibilityElement = true; accessibilityLabel = String(localized: "Dose Schedule"); accessibilityTraits = .button
		accessibilityIdentifier = "doseScheduleExplore"
	}
	required init?(coder: NSCoder) { fatalError("Use init(frame:)") }
}
