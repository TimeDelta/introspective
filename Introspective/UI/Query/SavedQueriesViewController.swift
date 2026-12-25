//
//  SavedQueriesViewController.swift
//  Introspective
//

import Instructions
import Presentr
import UIKit
#if canImport(FoundationModels)
import FoundationModels
#endif

import AttributeRestrictions
import BooleanAlgebra
import Common
import DependencyInjection
import Queries
import Samples
import UIExtensions

/// Saved query management uses live fetches so renamed/deleted records never leave stale rows.
final class SavedQueriesViewController: UITableViewController, UISearchResultsUpdating {
	private var saved: [StoredQuery] = []
	private var displayed: [StoredQuery] = []
	private let search = UISearchController(searchResultsController: nil)
	private let run: ((StoredQuery) -> Void)?
	private let requiredSampleType: Sample.Type?
	private let selected: (StoredQuery) -> Void

	init(requiredSampleType: Sample.Type?, run: ((StoredQuery) -> Void)?, selected: @escaping (StoredQuery) -> Void) {
		self.run = run
		self.requiredSampleType = requiredSampleType
		self.selected = selected
		super.init(style: .plain)
	}

	required init?(coder: NSCoder) { fatalError("Use init(requiredSampleType:selected:)") }

	override func viewDidLoad() {
		super.viewDidLoad()
		title = "Saved Queries"
		tableView.accessibilityIdentifier = "savedQueries"
		search.searchResultsUpdater = self
		search.obscuresBackgroundDuringPresentation = false
		search.searchBar.placeholder = "Search names and data types"
		navigationItem.searchController = search
		navigationItem.hidesSearchBarWhenScrolling = false
		definesPresentationContext = true
		reloadQueries()
	}

	private func reloadQueries() {
		do {
			saved = try injected(StoredQueriesDAO.self).getAllQueries()
			if let type = requiredSampleType {
				let id = injected(SampleFactory.self).sampleTypeId(for: type)
				saved = saved.filter { $0.sampleTypeId == id }
			}
			updateSearchResults(for: search)
		} catch { showError(title: String(localized: "Failed to fetch saved queries"), error: error) }
	}

	func updateSearchResults(for searchController: UISearchController) {
		displayed = saved.filter { $0.matchesSearchText(searchController.searchBar.text ?? "") }
		let label = UILabel()
		label.text = saved.isEmpty ? "No saved queries. Save a query from the query builder." : "No matching saved queries."
		label.numberOfLines = 0
		label.textAlignment = .center
		tableView.backgroundView = displayed.isEmpty ? label : nil
		tableView.reloadData()
	}

	override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { displayed.count }

	override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
		let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
		let query = displayed[indexPath.row]
		cell.textLabel?.text = query.name
		let factory = injected(SampleFactory.self)
		cell.detailTextLabel?.text = factory.allTypes().first(where: { factory.sampleTypeId(for: $0) == query.sampleTypeId })?.name
		cell.accessoryType = .disclosureIndicator
		return cell
	}

	override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
		let query = displayed[indexPath.row]
		navigationController?.popViewController(animated: false)
		selected(query)
	}

	override func tableView(_ tableView: UITableView, leadingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration? {
		guard let run = run else { return nil }
		let query = displayed[indexPath.row]
		let action = UIContextualAction(style: .normal, title: "Run") { [weak self] _, _, completion in
			completion(true)
			self?.navigationController?.popViewController(animated: false)
			run(query)
		}
		action.backgroundColor = .systemBlue
		let configuration = UISwipeActionsConfiguration(actions: [action])
		configuration.performsFirstActionWithFullSwipe = false
		return configuration
	}

	override func tableView(_ tableView: UITableView, trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration? {
		let query = displayed[indexPath.row]
		let rename = UIContextualAction(style: .normal, title: "Rename") { [weak self] _, _, completion in
			completion(true)
			self?.rename(query)
		}
		let delete = UIContextualAction(style: .destructive, title: "Delete") { [weak self] _, _, completion in
			completion(true)
			self?.confirmDelete(query)
		}
		let configuration = UISwipeActionsConfiguration(actions: [delete, rename])
		configuration.performsFirstActionWithFullSwipe = false
		return configuration
	}

	private func rename(_ query: StoredQuery) {
		let alert = UIAlertController(title: String(localized: "Rename query"), message: nil, preferredStyle: .alert)
		alert.addTextField { $0.text = query.name }
		alert.addAction(UIAlertAction(title: String(localized: "Cancel"), style: .cancel))
		alert.addAction(UIAlertAction(title: String(localized: "Save"), style: .default) { [weak self, weak alert] _ in
			alert?.dismiss(animated: false) {
			do {
				try injected(StoredQueriesDAO.self).rename(query, to: alert?.textFields?.first?.text ?? "")
				self?.reloadQueries()
			} catch { self?.showError(title: String(localized: "Could not rename query"), error: error) }
			}
		})
		present(alert, animated: true)
	}

	private func confirmDelete(_ query: StoredQuery) {
		let alert = UIAlertController(title: String(localized: "Delete saved query?"), message: query.name, preferredStyle: .alert)
		alert.addAction(UIAlertAction(title: String(localized: "Cancel"), style: .cancel))
		alert.addAction(UIAlertAction(title: String(localized: "Delete"), style: .destructive) { [weak self, weak alert] _ in
			alert?.dismiss(animated: false) {
			do {
				try injected(StoredQueriesDAO.self).delete(query)
				self?.reloadQueries()
			} catch { self?.showError(title: String(localized: "Could not delete query"), error: error) }
			}
		})
		present(alert, animated: true)
	}
}
