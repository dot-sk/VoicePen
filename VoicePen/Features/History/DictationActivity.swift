import AppKit
import Foundation

nonisolated struct DictationActivity: Equatable, Sendable {
    struct Totals: Equatable, Sendable {
        var words = 0
        var count = 0
        var seconds = 0.0
        var hasDictations: Bool { count >= 1 }
        var pace: Double? { seconds > 0 ? Double(words) * 60 / seconds : nil }
        var meanDuration: Double? { hasDictations ? seconds / Double(count) : nil }

        mutating func add(_ words: Int, _ seconds: Double) {
            self.words += words
            self.seconds += seconds
            count += 1
        }
    }

    struct Day: Equatable, Sendable {
        let date: Date
        let totals: Totals
        let known: Bool
        let partial: Bool
    }

    struct Builder {
        let start: Date
        let previousStart: Date
        var current = Totals()
        var previous = Totals()
        var paired = Totals()
        var hours = Array(repeating: Totals(), count: 24)
        var bands = Array(repeating: Totals(), count: 4)
        var partialDays = Set<Date>()
        var delays = [Double]()
        var earliest: Date?

        init(today: Date, calendar: Calendar) {
            start = calendar.date(byAdding: .day, value: -30, to: today) ?? today
            previousStart = calendar.date(byAdding: .day, value: -60, to: today) ?? start
        }

        mutating func record(_ entry: VoiceHistoryEntry, day: Date, words: Int, seconds: Double, calendar: Calendar) {
            earliest = min(earliest ?? day, day)
            guard words > 0 else {
                if entry.recognizedWordCount == nil && entry.isTextPayloadEvicted { partialDays.insert(day) }
                return
            }
            guard day >= start else {
                if day >= previousStart { previous.add(words, seconds) }
                return
            }
            current.add(words, seconds)
            hours[calendar.component(.hour, from: entry.createdAt)].add(words, seconds)
            let band = seconds <= 5 ? 0 : seconds <= 15 ? 1 : seconds <= 30 ? 2 : 3
            bands[band].add(words, seconds)
            guard let delay = entry.timings?.releaseToInsertion, delay >= 0, delay.isFinite else { return }
            paired.add(words, seconds)
            delays.append(delay)
        }
    }

    var days = [Day]()
    var lastWeek = [Day]()
    var previousWeek = [Day]()
    var leadingBlanks = 0
    var activeDays = 0
    var today = 0
    var priorBest: Day?
    var current = Totals()
    var previous = Totals()
    var paired = Totals()
    var hours = [Totals]()
    var bands = [Totals]()
    var totalDelay = 0.0
    var median: Double?
    var p90: Double?
    var meanDelay: Double? { paired.hasDictations ? totalDelay / Double(paired.count) : nil }

    init() {}

    init(builder: Builder, calendar: Calendar, today: Date, totals: (Date) -> Totals, priorBest: Date?) {
        current = builder.current
        previous = builder.previous
        paired = builder.paired
        hours = builder.hours
        bands = builder.bands
        self.today = totals(today).words
        func day(_ date: Date) -> Day {
            Day(
                date: date, totals: totals(date), known: date >= (builder.earliest ?? today),
                partial: builder.partialDays.contains(date))
        }
        self.priorBest = priorBest.map(day)
        days = (-365..<0).map { day(calendar.date(byAdding: .day, value: $0, to: today) ?? today) }
        leadingBlanks = (calendar.component(.weekday, from: days[0].date) + 5) % 7
        activeDays = days.suffix(30).filter { $0.totals.hasDictations }.count
        let monday = days.count - (calendar.component(.weekday, from: today) + 5) % 7
        lastWeek = Array(days[(monday - 7)..<monday])
        previousWeek = Array(days[(monday - 14)..<(monday - 7)])
        let samples = builder.delays.sorted()
        if !samples.isEmpty {
            totalDelay = samples.reduce(0, +)
            median = (samples[(samples.count - 1) / 2] + samples[samples.count / 2]) / 2
            p90 = samples[Int(ceil(0.9 * Double(samples.count))) - 1]
        }
    }

    struct TimeEstimate {
        let typing: TimeInterval
        let recording: TimeInterval
        let waiting: TimeInterval
        let breakEvenPace: Double
        var netSeconds: TimeInterval { typing - recording - waiting }
    }

    func timeEstimate(rate: Int) -> TimeEstimate? {
        let elapsed = paired.seconds + totalDelay
        guard paired.hasDictations, rate > 0, elapsed > 0, elapsed.isFinite else { return nil }
        let words = Double(paired.words)
        return TimeEstimate(
            typing: words * 60 / Double(rate), recording: paired.seconds,
            waiting: totalDelay, breakEvenPace: words * 60 / elapsed)
    }

    func netSeconds(rate: Int) -> Double? {
        timeEstimate(rate: rate)?.netSeconds
    }

    static func change(_ value: Int, from baseline: Int) -> Double? {
        guard baseline > 0 else { return nil }
        return (Double(value) / Double(baseline) - 1) * 100
    }

    static func calibration(input: String, target: String, elapsed: Double) -> Int? {
        guard input == target, elapsed > 0, elapsed.isFinite else { return nil }
        let speed = (Double(target.count) * 12 / elapsed).rounded()
        guard (1...250).contains(speed) else { return nil }
        return Int(speed)
    }
}

nonisolated struct ActivitySnapshot: Identifiable {
    let id = UUID()
    let words: Int
    let activeDays: Int
    let pace: Double?
    let netSeconds: Double?
    let wordCounts: [Int?]
    let start: Date?
    let end: Date?
    let paired: Int
    let count: Int

    init(report: DictationActivity, rate: Int) {
        words = report.current.words
        activeDays = report.activeDays
        pace = report.current.pace
        netSeconds = report.netSeconds(rate: rate)
        let days = report.days.suffix(30)
        wordCounts = days.map { $0.known && !$0.partial ? $0.totals.words : nil }
        start = days.first?.date
        end = days.last?.date
        paired = report.paired.count
        count = report.current.count
    }

    @MainActor static func save(_ bitmap: NSBitmapImageRep, to url: URL?) throws {
        guard let url else { return }
        guard url.isFileURL, let data = bitmap.representation(using: .png, properties: [:]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        try data.write(to: url, options: .atomic)
    }
}
