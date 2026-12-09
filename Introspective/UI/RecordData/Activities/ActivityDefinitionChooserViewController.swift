import UIKit

import Samples

/// A searchable list of saved definition values. Choosing a result returns to
/// the caller before its next screen or action sheet is presented.
final class ActivityDefinitionChooserViewController: UITableViewController, UISearchResultsUpdating, UISearchControllerDelegate {
	private let definitions: [ActivityRecordingDefinition]
	private var shown: [ActivityRecordingDefinition]
	private let selectedID: String?
	private let tableIdentifier: String
	private let rowIdentifierPrefix: String
	private let choose: (ActivityRecordingDefinition) -> Void
	private let search = UISearchController(searchResultsController: nil)
	private var pendingSelection: ActivityRecordingDefinition?
	private var selecting = false

	init(definitions: [ActivityRecordingDefinition], selectedID: String? = nil, title: String,
		tableIdentifier: String, rowIdentifierPrefix: String, choose: @escaping (ActivityRecordingDefinition) -> Void) {
		self.definitions = definitions
		shown = definitions
		self.selectedID = selectedID
		self.tableIdentifier = tableIdentifier
		self.rowIdentifierPrefix = rowIdentifierPrefix
		self.choose = choose
		super.init(style: .insetGrouped)
		self.title = title
	}
	required init?(coder: NSCoder) { fatalError("Use init(definitions:selectedID:title:tableIdentifier:rowIdentifierPrefix:choose:)") }

	override func viewDidLoad() {
		super.viewDidLoad()
		tableView.accessibilityIdentifier = tableIdentifier
		tableView.rowHeight = UITableView.automaticDimension
		tableView.estimatedRowHeight = 44
		search.searchResultsUpdater = self
		search.delegate = self
		search.obscuresBackgroundDuringPresentation = false
		search.searchBar.placeholder = "Search Activities"
		search.searchBar.searchTextField.accessibilityIdentifier = "activityDefinitionSearch"
		navigationItem.searchController = search
		definesPresentationContext = true
		updateEmptyState()
	}

	func updateSearchResults(for searchController: UISearchController) {
		let query = (searchController.searchBar.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
		shown = query.isEmpty ? definitions : definitions.filter { $0.name.localizedCaseInsensitiveContains(query) }
		updateEmptyState()
		tableView.reloadData()
	}

	override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { shown.count }
	override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
		let definition = shown[indexPath.row]
		let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
		cell.textLabel?.text = definition.name
		cell.textLabel?.font = .preferredFont(forTextStyle: .body)
		cell.textLabel?.numberOfLines = 0
		cell.textLabel?.adjustsFontForContentSizeCategory = true
		cell.accessoryType = definition.id == selectedID ? .checkmark : .none
		cell.accessibilityIdentifier = rowIdentifierPrefix + definition.id
		return cell
	}
	override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
		guard !selecting, shown.indices.contains(indexPath.row) else { return }
		selecting = true
		let selected = shown[indexPath.row]
		if search.isActive {
			pendingSelection = selected
			search.isActive = false
		} else {
			finish(selected)
		}
	}
	func didDismissSearchController(_ searchController: UISearchController) {
		guard searchController === search, let selected = pendingSelection else { return }
		pendingSelection = nil
		finish(selected)
	}

	private func finish(_ selected: ActivityRecordingDefinition) {
		guard let navigation = navigationController, navigation.topViewController === self else { return }
		navigation.popViewController(animated: false)
		choose(selected)
	}

	private func updateEmptyState() {
		guard shown.isEmpty else {
			tableView.backgroundView = nil
			return
		}
		let label = UILabel()
		label.text = definitions.isEmpty ? "No activities available." : "No activities match your search."
		label.font = .preferredFont(forTextStyle: .body)
		label.adjustsFontForContentSizeCategory = true
		label.textColor = .secondaryLabel
		label.textAlignment = .center
		label.numberOfLines = 0
		label.accessibilityIdentifier = "activityDefinitionEmptyResults"
		tableView.backgroundView = label
	}
}
