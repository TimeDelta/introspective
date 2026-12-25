import UIKit

import Attributes
import Common
import DependencyInjection
import Samples

/// Builds the results screen's row for one sample, so that `ResultsViewControllerImpl` holds the
/// screen's state and navigation and this file holds how each type of sample is shown.
@MainActor
enum ResultsSampleCells {
	static func cell(for sample: Sample, in tableView: UITableView, at indexPath: IndexPath) -> UITableViewCell {
		switch sample {
		case is Activity:
			let cell = (tableView.dequeueReusableCell(withIdentifier: "activityCell") as! ActivityTableViewCell)
			cell.activity = (sample as! Activity)
			return cell
		case is BloodPressure:
			let cell = (tableView.dequeueReusableCell(
				withIdentifier: "bloodPressureCell",
				for: indexPath
			) as! BloodPressureTableViewCell)
			cell.sample = (sample as! BloodPressure)
			cell.accessoryType = .disclosureIndicator
			return cell
		case is Fatigue:
			let cell = (tableView.dequeueReusableCell(
				withIdentifier: "fatigueCell",
				for: indexPath
			) as! FatigueTableViewCell)
			cell.fatigue = (sample as! Fatigue)
			return cell
		case is Steps: // must come before HealthKitQuantitySample
			let cell = (tableView.dequeueReusableCell(
				withIdentifier: "stepsCell",
				for: indexPath
			) as! StepsTableViewCell)
			cell.steps = (sample as! Steps)
			cell.accessoryType = .disclosureIndicator
			return cell
		case let checkIn as StressCheckIn:
			return stressCell(title: "Overall stress: " + (StressRating(rawValue: Int(checkIn.overallRating))?.title ?? "Invalid rating"),
				date: checkIn.timestamp, note: checkIn.note)
		case let response as StressorResponse:
			let answer = response.status == .rated ? response.rating.flatMap { StressRating(rawValue: $0)?.title } ?? "Invalid rating" : response.status.title
			return stressCell(title: response.nameSnapshot + ": " + answer,
				date: response.timestamp, note: response.checkIn.note)
		case let context as MetricContextEntry:
			let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
			cell.textLabel?.text = context.category + " · " + context.metric.title + (context.note.flatMap { $0.isEmpty ? nil : " · " + $0 } ?? "")
			var date = injected(CalendarUtil.self).string(for: context.timestamp, dateStyle: .medium, timeStyle: .short)
			if let end = context.endDate { date += " – " + injected(CalendarUtil.self).string(for: end, dateStyle: .medium, timeStyle: .short) }
			cell.detailTextLabel?.text = date
			cell.textLabel?.numberOfLines = 0; cell.detailTextLabel?.numberOfLines = 0
			cell.accessoryType = .disclosureIndicator
			return cell
		case let event as LostItemEvent:
			let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
			cell.textLabel?.text = event.description + " · " + (event.note ?? "")
			cell.detailTextLabel?.text = injected(CalendarUtil.self).string(for: event.timestamp, dateStyle: .medium, timeStyle: .short)
			return cell
		case let workout as Workout:
			let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
			cell.textLabel?.text = workout.typeName + " · " + TimeDuration(workout.workout.duration).description
			cell.detailTextLabel?.text = injected(CalendarUtil.self).string(for: workout.workout.startDate, dateStyle: .medium, timeStyle: .short)
			cell.accessoryType = .disclosureIndicator
			return cell
		case is HealthKitQuantitySample:
			let cell = (tableView.dequeueReusableCell(
				withIdentifier: "healthKitQuantitySampleCell",
				for: indexPath
			) as! HealthKitQuantitySampleTableViewCell)
			cell.sample = (sample as! HealthKitQuantitySample)
			cell.accessoryType = .disclosureIndicator
			return cell
		case is MedicationDose:
			let cell = tableView.dequeueReusableCell(
				withIdentifier: "medicationDoseCell",
				for: indexPath
			) as! MedicationDoseTableTableViewCell
			cell.medicationDose = (sample as! MedicationDose)
			return cell
		case is Mood:
			let cell = injected(UiUtil.self).tableViewCell(from: tableView, withIdentifier: "moodSampleCell", for: indexPath, as: UITableViewCell.self) as! MoodTableViewCell
			cell.mood = (sample as! Mood)
			return cell
		case is Pain:
			let cell = injected(UiUtil.self).tableViewCell(from: tableView, withIdentifier: "painCell", for: indexPath, as: UITableViewCell.self) as! PainTableViewCell
			cell.pain = (sample as! Pain)
			return cell
		case is SexualActivity:
			let cell = (
				tableView
					.dequeueReusableCell(
						withIdentifier: "sexualActivityCell",
						for: indexPath
					) as! SexualActivityTableViewCell
			)
			cell.sample = (sample as! SexualActivity)
			cell.accessoryType = .disclosureIndicator
			return cell
		case is Sleep:
			let cell = (
				tableView
					.dequeueReusableCell(withIdentifier: "sleepCell", for: indexPath) as! SleepTableViewCell
			)
			cell.sleep = (sample as! Sleep)
			cell.accessoryType = .disclosureIndicator
			return cell
		case let health as HealthKitSample:
			return HealthResultSummaryCell.make(in: tableView, sample: health)
		default:
			Log().error("Forgot a type of Sample")
			return UITableViewCell()
		}
	}

	private static func stressCell(title: String, date: Date, note: String?) -> UITableViewCell {
		let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
		cell.textLabel?.text = title
		cell.detailTextLabel?.text = injected(CalendarUtil.self).string(for: date, dateStyle: .medium, timeStyle: .short)
			+ (note.flatMap { $0.isEmpty ? nil : " · " + $0 } ?? "")
		cell.textLabel?.numberOfLines = 0; cell.detailTextLabel?.numberOfLines = 0
		cell.accessoryType = .disclosureIndicator
		return cell
	}
}
