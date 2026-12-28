import Foundation

/// Study days roll over at a local hour, default 4:00.
enum StudyDayClock {
    static let defaultRollover = 4

    static func clampedRollover(_ hour: Int) -> Int {
        min(23, max(0, hour))
    }

    /// Calendar date of the study day that contains `timestamp`.
    /// Before the rollover hour, the study day is still the previous calendar date.
    static func studyDate(for timestamp: Int64, rollover: Int, calendar: Calendar = .current) -> Date {
        let date = Date(timeIntervalSince1970: TimeInterval(timestamp))
        let start = calendar.startOfDay(for: date)
        let hour = calendar.component(.hour, from: date)
        if hour < clampedRollover(rollover) {
            return calendar.date(byAdding: .day, value: -1, to: start) ?? start
        }
        return start
    }

    /// Days from the collection's creation study day to the study day of `timestamp`.
    /// Can be negative for records imported from before this collection existed.
    static func dayIndex(for timestamp: Int64, createdAt: Int64, rollover: Int, calendar: Calendar = .current) -> Int {
        let created = studyDate(for: createdAt, rollover: rollover, calendar: calendar)
        let current = studyDate(for: timestamp, rollover: rollover, calendar: calendar)
        return calendar.dateComponents([.day], from: created, to: current).day ?? 0
    }

    static func todayIndex(now: Int64, createdAt: Int64, rollover: Int, calendar: Calendar = .current) -> Int {
        max(0, dayIndex(for: now, createdAt: createdAt, rollover: rollover, calendar: calendar))
    }

    /// Start of the study day `day`, as a Unix timestamp in seconds.
    static func dayStart(day: Int, createdAt: Int64, rollover: Int, calendar: Calendar = .current) -> Int64 {
        let created = studyDate(for: createdAt, rollover: rollover, calendar: calendar)
        let studyDate = calendar.date(byAdding: .day, value: day, to: created) ?? created
        let start = calendar.date(byAdding: .hour, value: clampedRollover(rollover), to: studyDate) ?? studyDate
        return Int64(start.timeIntervalSince1970)
    }

    static func nextDayAt(now: Int64, rollover: Int, calendar: Calendar = .current) -> Int64 {
        let date = Date(timeIntervalSince1970: TimeInterval(now))
        let start = calendar.startOfDay(for: date)
        let todayRollover = calendar.date(byAdding: .hour, value: clampedRollover(rollover), to: start) ?? start
        if date < todayRollover {
            return Int64(todayRollover.timeIntervalSince1970)
        }
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: todayRollover) ?? todayRollover.addingTimeInterval(86_400)
        return Int64(tomorrow.timeIntervalSince1970)
    }

    static func displayDate(day: Int, createdAt: Int64, rollover: Int, calendar: Calendar = .current) -> Date {
        let created = studyDate(for: createdAt, rollover: rollover, calendar: calendar)
        return calendar.date(byAdding: .day, value: day, to: created) ?? created
    }
}
