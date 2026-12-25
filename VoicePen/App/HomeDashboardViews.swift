import AppKit
import Combine
import SwiftUI
import UniformTypeIdentifiers

struct HomeDashboardStats {
    let usage: VoiceTranscriptionUsageStats
    init(stats: VoiceTranscriptionUsageStats) { usage = stats }
}

private func compact(_ seconds: Double) -> String {
    HomeDashboardFormatting.compactClock(abs(seconds))
}

private func comparisonTime(_ seconds: TimeInterval) -> String {
    if seconds != 0 && abs(seconds) < 1 {
        return "\(Int((abs(seconds) * 1000).rounded())) ms"
    }
    return Duration.seconds(abs(seconds).rounded()).formatted(
        .units(allowed: [.hours, .minutes, .seconds], width: .narrow, maximumUnitCount: 2)
    )
}

private func pace(_ speed: Double?) -> String {
    speed.map { $0.formatted(.number.precision(.fractionLength(0))) + " wpm" } ?? "—"
}

private func difference(_ value: Int, _ baseline: Int) -> String {
    guard let delta = DictationActivity.change(value, from: baseline) else { return "No prior baseline" }
    return (delta > 0 ? "+" : "") + delta.formatted(.number.precision(.fractionLength(0))) + "%"
}

private func period(_ days: [DictationActivity.Day]) -> String {
    guard let first = days.first, let last = days.last else { return "Last 30 days" }
    return HomeDashboardDateRangeFormatter.monthDayRangeText(from: first.date, to: last.date)
}

struct HomeDashboardView: View {
    let stats: HomeDashboardStats
    let appState: AppState
    let pushToTalkHint: String
    let statusAction: HomeStatusAction?
    let performStatusAction: (VoicePenSettingsSection) -> Void
    @ObservedObject var settingsStore: AppSettingsStore
    var meetingHistoryStore: MeetingHistoryStore?

    @Environment(\.voicePenTheme) private var theme
    @State private var testTyping = false
    @State private var share: ActivitySnapshot?
    @State private var rateError: String?
    @State private var sliderValue: Int?

    private var report: DictationActivity { stats.usage.report }
    private var rate: Int { sliderValue ?? settingsStore.typingWordsPerMinute }
    private var comparison: DictationActivity.TimeEstimate? { report.timeEstimate(rate: rate) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HomeStatusStrip(
                    appState: appState, pushToTalkHint: pushToTalkHint, action: statusAction,
                    performAction: performStatusAction, theme: theme)
                if report.current.hasDictations {
                    highlights
                } else {
                    ContentUnavailableView(
                        "No dictations in the last 30 complete days", systemImage: "calendar",
                        description: Text("Use \(pushToTalkHint) in any app. Today's totals appear in the report tomorrow."))
                }
                if !report.days.isEmpty {
                    Divider()
                    ContributionCalendar(report: report)
                    Divider()
                    recap
                }
                if report.current.hasDictations {
                    Divider()
                    HourDistribution(hours: report.hours)
                    Divider()
                    lengthBreakdown
                }
                Divider()
                estimate
                if report.current.hasDictations {
                    Divider()
                    latency
                }
                if let meetingHistoryStore {
                    MeetingUsageLine(store: meetingHistoryStore)
                }
                Divider()
                milestones
            }
            .padding(.horizontal, 30)
            .padding(.vertical, 16)
            .frame(maxWidth: 1120, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .background(theme.background)
        .sheet(isPresented: $testTyping) { TypingTest(commit: saveRate) }
        .sheet(item: $share) { ActivityShare(snapshot: $0) }
    }

    private var highlights: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack {
                Text(period(Array(report.days.suffix(30))))
                Text("·  \(report.activeDays) / 30 active days")
                Spacer()
                Text("\(report.current.count) dictations (\(difference(report.current.count, report.previous.count)))")
                Button("Share PNG") { share = ActivitySnapshot(report: report, rate: rate) }
            }
            .foregroundStyle(.secondary)
            HStack(alignment: .top, spacing: 20) {
                metric("Words dictated", report.current.words.formatted(), difference(report.current.words, report.previous.words) + " vs. previous 30 days")
                Divider()
                metric("Dictation pace", pace(report.current.pace), "Previously " + pace(report.previous.pace))
                Divider()
                let net = comparison?.netSeconds
                metric((net ?? 0) < 0 ? "Est. extra time" : "Est. time saved", net.map(comparisonTime) ?? "—", "At \(rate) typed wpm")
            }
        }
    }

    private func metric(_ title: String, _ amount: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
            Text(amount).font(.system(size: 34, weight: .semibold)).tracking(-1).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.65)
            Text(detail).font(.callout).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private var recap: some View {
        let words = report.lastWeek.reduce(0) { $0 + $1.totals.words }
        let prior = report.previousWeek.reduce(0) { $0 + $1.totals.words }
        let count = report.lastWeek.reduce(0) { $0 + $1.totals.count }
        let seconds = report.lastWeek.reduce(0.0) { $0 + $1.totals.seconds }
        let best = report.priorBest?.totals.words ?? 0
        return HStack(alignment: .top, spacing: 24) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Weekly recap · \(period(report.lastWeek))").font(.headline)
                Text("\(words) words   \(difference(words, prior))").font(.title2.weight(.semibold))
                Text("\(count) dictations · \(compact(seconds)) · \(report.lastWeek.filter { $0.totals.hasDictations }.count) active days")
                Text("Previous week · \(prior) words").foregroundStyle(.secondary)
            }.frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    PixelCup().fill(Color.orange).frame(width: 17, height: 17)
                    Text("Personal best").font(.headline)
                }
                if report.today > best {
                    Text("\(report.today) words today").font(.title2.weight(.semibold))
                    Text("New daily record")
                } else if let record = report.priorBest {
                    Text("\(best) words").font(.title2.weight(.semibold))
                    Text("\(report.today) today · \(best - report.today + 1) to set a new record")
                    Text(record.date, style: .date).foregroundStyle(.secondary)
                } else {
                    Text("No personal record yet")
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var lengthBreakdown: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Short phrases or longer thoughts?").font(.headline)
            Text(
                "\((Double(report.bands[0].count + report.bands[1].count) / Double(report.current.count)).formatted(.percent.precision(.fractionLength(0)))) of dictations last up to 15 seconds."
            )
            Grid(alignment: .trailing, horizontalSpacing: 22, verticalSpacing: 7) {
                GridRow {
                    Text("Duration").gridColumnAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                    Text("Dictations")
                    Text("Words")
                    Text("Pace")
                    Text("Words / take")
                }.foregroundStyle(.secondary)
                ForEach(report.bands.indices, id: \.self) { i in
                    let band = report.bands[i]
                    GridRow {
                        Text(["≤ 5 s", "5–15 s", "15–30 s", "Over 30 s"][i])
                        Text(band.count.formatted())
                        Text(band.words.formatted())
                        Text(pace(band.pace))
                        Text(band.hasDictations ? (Double(band.words) / Double(band.count)).formatted(.number.precision(.fractionLength(1))) : "—")
                    }
                }
            }.monospacedDigit()
        }
    }

    private var latency: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("How long until the insertion attempt?").font(.headline)
            HStack {
                delayMetric("Mean wait", report.meanDelay)
                delayMetric("Median wait", report.median)
                delayMetric("90% within", report.p90)
                VStack(alignment: .leading) {
                    Text("Mean recording").foregroundStyle(.secondary)
                    Text((report.current.meanDuration ?? 0).formatted(.number.precision(.fractionLength(1))) + " s").font(.title3.bold())
                }
            }
            Text("Measured from release to insertion attempt · \(report.paired.count) of \(report.current.count) dictations.")
                .foregroundStyle(.secondary)
        }
    }

    private func delayMetric(_ title: String, _ delay: Double?) -> some View {
        VStack(alignment: .leading) {
            Text(title).foregroundStyle(.secondary)
            Text(delay.map { ($0 * 1000).formatted(.number.precision(.fractionLength(0))) + " ms" } ?? "—")
                .font(.title3.bold())
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private var estimate: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("How much time does dictation save?")
                .font(.title2.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
            if let comparison {
                let typing = comparisonTime(comparison.typing)
                let recording = comparisonTime(comparison.recording)
                let waiting = comparisonTime(comparison.waiting)
                let net = comparisonTime(comparison.netSeconds)
                let result = comparison.netSeconds < 0 ? "−\(net) (extra time)" : "\(net) saved"
                Text("\(typing) typing − \(recording) recording − \(waiting) waiting ≈ \(result)")
                    .font(.title3).monospacedDigit()
            } else {
                Text("Waiting for a dictation with full timing data.").foregroundStyle(.secondary)
            }
            typingControls
            if let comparison {
                timeBreakdown(comparison)
            }
        }
    }

    private var typingControls: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Text("Typing speed").accessibilityHidden(true)
                Slider(value: Binding(get: { Double(rate) }, set: { sliderValue = Int($0.rounded()) }), in: 1...250) { editing in
                    if !editing { saveRate(rate) }
                }
                .accessibilityLabel("Typing speed")
                .accessibilityValue("\(rate) words per minute")
                .accessibilityAdjustableAction { saveRate(rate + ($0 == .increment ? 1 : -1)) }
                .onKeyPress(keys: [.leftArrow, .rightArrow, .downArrow, .upArrow]) { press in
                    let increase = press.key == .rightArrow || press.key == .upArrow
                    saveRate(rate + (increase ? 1 : -1))
                    return .handled
                }
                .frame(maxWidth: 320)
                Text("\(rate) wpm").fontWeight(.semibold).monospacedDigit().accessibilityHidden(true)
            }
            Button("Test typing speed") { testTyping = true }
                .buttonStyle(.bordered)
                .controlSize(.large)
                .tint(nil)
            if let rateError { Text(rateError).foregroundStyle(.red) }
        }
    }

    private func timeBreakdown(_ time: DictationActivity.TimeEstimate) -> some View {
        let scale = max(time.typing, time.recording + time.waiting)
        return VStack(alignment: .leading, spacing: 8) {
            GeometryReader { proxy in
                HStack(spacing: 0) {
                    theme.blue.frame(width: proxy.size.width * time.recording / scale)
                        .help("Recording · \(comparisonTime(time.recording))")
                    theme.activityWaiting.frame(width: proxy.size.width * time.waiting / scale)
                        .help("Waiting · \(comparisonTime(time.waiting))")
                }
            }
            .frame(height: 8)
            .background(theme.border)
            .clipShape(Capsule())
            .accessibilityHidden(true)
            HStack(spacing: 8) {
                Text("Break-even at \(pace(time.breakEvenPace)). Editing time is unknown.")
                if report.paired.count < report.current.count {
                    Text("Timing available for \(report.paired.count) of \(report.current.count) dictations.")
                }
            }
            .font(.callout)
            .foregroundStyle(theme.textSecondary)
        }
    }

    private func saveRate(_ value: Int) {
        sliderValue = nil
        do {
            try settingsStore.setTypingWordsPerMinute(value)
            rateError = nil
        } catch { rateError = error.localizedDescription }
    }

    private var milestones: some View {
        let usage = stats.usage
        return VStack(alignment: .leading, spacing: 7) {
            Text("All time · \(usage.totalWordCount) words · \(usage.transcribedSessionCount) dictations").font(.headline)
            Text("Current streak · \(usage.currentStreakDayCount) days    Best · \(usage.bestStreakDayCount) days")
            if let next = usage.nextMilestone {
                Text(
                    "Next milestone · \(next.title) · \(HomeDashboardFormatting.milestoneValue(next.currentValue, unit: next.unit)) / \(HomeDashboardFormatting.milestoneValue(next.targetValue, unit: next.unit))"
                )
                .foregroundStyle(.secondary)
            }
        }
    }
}

private struct MeetingUsageLine: View {
    let store: MeetingHistoryStore
    @State private var count = 0
    @State private var duration = 0.0

    var body: some View {
        Text("Meeting audio · \(count) meetings · \(compact(duration)) in the last 30 complete days. Excluded from dictation metrics.")
            .foregroundStyle(.secondary)
            .onReceive(store.$entries, perform: refresh)
            .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in refresh(store.entries) }
            .onReceive(NotificationCenter.default.publisher(for: .NSSystemTimeZoneDidChange)) { _ in refresh(store.entries) }
    }

    private func refresh(_ entries: [MeetingHistoryEntry]) {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        guard let start = calendar.date(byAdding: .day, value: -30, to: today) else { return }
        var matches = 0
        var seconds = 0.0
        for entry in entries
        where (start..<today).contains(entry.createdAt) && entry.status != .failed
            && entry.duration > 0 && entry.duration.isFinite
        {
            matches += 1
            seconds += entry.duration
        }
        count = matches
        duration = seconds
    }
}

nonisolated private struct PixelCup: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let rows = ["011111110", "110111011", "110111011", "011111110", "001111100", "000010000", "000111000", "001111100"]
        for (y, row) in rows.enumerated() {
            for (x, pixel) in row.enumerated() where pixel == "1" {
                path.addRect(
                    CGRect(
                        x: CGFloat(x) * rect.width / 9, y: CGFloat(y) * rect.height / 8,
                        width: rect.width / 9, height: rect.height / 8))
            }
        }
        return path
    }
}

private struct ContributionCalendar: View {
    let report: DictationActivity
    @State private var byWords = true
    @State private var selected = 364
    @State private var hover: Int?
    @Environment(\.colorScheme) private var scheme
    @FocusState private var focused: Bool
    private var color: Color { scheme == .dark ? Color(red: 0.65, green: 0.54, blue: 1) : Color(red: 0.39, green: 0.21, blue: 0.85) }
    private var days: [DictationActivity.Day] { report.days }
    private var columns: Int { (days.count + report.leadingBlanks + 6) / 7 }

    private func description(_ day: DictationActivity.Day) -> String {
        let date = day.date.formatted(date: .abbreviated, time: .omitted)
        guard day.known else { return date + " · Before saved history" }
        let count = day.totals.count
        let words = day.totals.words
        return "\(date) · \(count) \(count == 1 ? "dictation" : "dictations") · \(words) \(words == 1 ? "word" : "words")" + (day.partial ? " · Partial counts" : "")
    }

    private func value(_ day: DictationActivity.Day) -> Int { byWords ? day.totals.words : day.totals.count }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Last 365 days").font(.headline)
                Text("\(days.filter { $0.totals.hasDictations }.count) active days").foregroundStyle(.secondary)
                Spacer()
                Picker("Calendar metric", selection: $byWords) {
                    Text("Words").tag(true)
                    Text("Dictations").tag(false)
                }.labelsHidden().pickerStyle(.segmented).fixedSize()
            }
            chart
            HStack {
                Text(description(days[hover ?? selected])).monospacedDigit()
                Spacer()
                Text("Less")
                ForEach(0..<5, id: \.self) { i in
                    Rectangle().fill(i == 0 ? Color.secondary.opacity(0.13) : color.opacity(Double(i) / 4))
                        .frame(width: 10, height: 10)
                }
                Text("More")
            }.font(.callout)
            if days.first?.known == false || days.contains(where: \.partial) {
                Text("Outline · before saved history     Slash · incomplete count").foregroundStyle(.secondary).font(.caption)
            }
        }
    }

    private var chart: some View {
        let sorted = days.filter { $0.known && !$0.partial }.map(value).filter { $0 > 0 }.sorted()
        let cuts = sorted.isEmpty ? [] : [1, 2, 3].map { sorted[sorted.count * $0 / 4] }
        let calendar = Calendar.current
        let months = calendar.shortMonthSymbols
        return GeometryReader { proxy in
            let cell = (proxy.size.width - 34) / CGFloat(columns)
            let height = (proxy.size.height - 19) / 7
            Canvas { context, _ in
                for row in [0, 2, 4, 6] {
                    let name = ["Mon", "", "Wed", "", "Fri", "", "Sun"][row]
                    context.draw(
                        Text(name).font(.caption2).foregroundColor(.secondary),
                        at: CGPoint(x: 0, y: 19 + height * (CGFloat(row) + 0.5)), anchor: .leading)
                }
                for (i, day) in days.enumerated() {
                    let position = i + report.leadingBlanks
                    let x = 34 + CGFloat(position / 7) * cell
                    let y = 19 + CGFloat(position % 7) * height
                    let rect = CGRect(x: x, y: y, width: cell - 2, height: height - 2)
                    if calendar.component(.day, from: day.date) == 1, x < proxy.size.width - 21 {
                        let label = months[calendar.component(.month, from: day.date) - 1]
                        context.draw(Text(label).font(.caption2).foregroundColor(.secondary), at: CGPoint(x: x, y: 7), anchor: .leading)
                    }
                    let amount = value(day)
                    let level = 1 + cuts.filter { amount > $0 }.count
                    if day.known {
                        context.fill(Path(rect), with: .color(amount == 0 ? Color.secondary.opacity(0.13) : color.opacity(Double(level) / 4)))
                    } else {
                        context.stroke(Path(rect), with: .color(.secondary.opacity(0.25)))
                    }
                    if day.partial {
                        var slash = Path()
                        slash.move(to: CGPoint(x: rect.minX, y: rect.maxY))
                        slash.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
                        context.stroke(slash, with: .color(.primary))
                    }
                    if i == (hover ?? selected) {
                        context.stroke(Path(rect.insetBy(dx: -0.5, dy: -0.5)), with: .color(.primary), lineWidth: 1.5)
                    }
                }
            }
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                if case .active(let p) = phase { hover = index(p, width: cell, height: height) } else { hover = nil }
            }
            .onTapGesture { p in
                if let i = index(p, width: cell, height: height) {
                    selected = i
                    focused = true
                }
            }
        }
        .frame(height: 124)
        .focusable().focused($focused)
        .onMoveCommand { direction in
            hover = nil
            switch direction {
            case .left: move(-7)
            case .right: move(7)
            case .up: move(-1)
            case .down: move(1)
            default: break
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Activity calendar")
        .accessibilityValue(description(days[selected]))
        .accessibilityAdjustableAction { move($0 == .increment ? 1 : -1) }
    }

    private func move(_ step: Int) { selected = min(days.count - 1, max(0, selected + step)) }
    private func index(_ p: CGPoint, width: CGFloat, height: CGFloat) -> Int? {
        guard width > 0, height > 0, p.x >= 34, p.y >= 19, p.y < 124 else { return nil }
        let i = Int((p.x - 34) / width) * 7 + Int((p.y - 19) / height) - report.leadingBlanks
        return days.indices.contains(i) ? i : nil
    }
}

private struct HourDistribution: View {
    let hours: [DictationActivity.Totals]
    @State private var words = false
    @State private var selection: Int?
    var body: some View {
        let values = hours.map { words ? $0.words : $0.count }
        let peak = values.max() ?? 1
        let index = values.firstIndex(of: peak) ?? 0
        let hour = selection ?? index
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("When you dictate").font(.headline)
                Spacer()
                Picker("Hourly metric", selection: $words) {
                    Text("Dictations").tag(false)
                    Text("Words").tag(true)
                }.pickerStyle(.segmented).labelsHidden().fixedSize().onChange(of: words) { selection = nil }
            }
            HStack(alignment: .bottom, spacing: 4) {
                ForEach(values.indices, id: \.self) { i in
                    Button {
                        selection = i
                    } label: {
                        VStack(spacing: 5) {
                            Spacer(minLength: 0)
                            RoundedRectangle(cornerRadius: 2)
                                .fill(i == hour ? Color.accentColor : Color.secondary.opacity(0.4))
                                .frame(height: max(1, CGFloat(values[i]) * 80 / CGFloat(max(1, peak))))
                            Text(String(format: "%02d", i)).font(.caption2.monospacedDigit())
                        }.frame(maxWidth: .infinity).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("\(i):00 · \(values[i])")
                    .accessibilityLabel("\(i):00 · \(hours[i].count) dictations · \(hours[i].words) words")
                }
            }.frame(height: 103)
            Text("\(hour):00–\(hour + 1):00 · \(hours[hour].count) dictations · \(hours[hour].words) words")
            Text("Peak hour starts at \(index):00 local time.").foregroundStyle(.secondary)
        }
    }
}

private struct TypingTest: View {
    let commit: (Int) -> Void
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focused: Bool
    @State private var typed = ""
    @State private var start: ContinuousClock.Instant?
    @State private var result: Int?
    private let target = "The next version is ready for review. We can test it together after lunch."

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Test typing speed").font(.title2.bold())
            Text(target).font(.body.monospaced()).fixedSize(horizontal: false, vertical: true)
            TextField("Type the sample exactly", text: $typed).focused($focused)
                .textFieldStyle(.roundedBorder)
                .onChange(of: typed) { old, new in
                    result = nil
                    if new.isEmpty || new.count > old.count + 1 {
                        start = nil
                        return
                    }
                    if old.isEmpty { start = .now }
                    guard let start, new == target else { return }
                    let parts = start.duration(to: .now).components
                    let seconds = Double(parts.seconds) + Double(parts.attoseconds) / 1e18
                    result = DictationActivity.calibration(input: new, target: target, elapsed: seconds)
                }
            HStack {
                if let result {
                    Text("\(result) wpm · 5 characters per word")
                } else if !typed.isEmpty && (start == nil || typed == target) {
                    Text("Clear and type again.")
                } else {
                    Text(target.hasPrefix(typed) ? "Timing starts on the first character." : "Check the sample for typos.")
                }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Use speed") {
                    if let result {
                        commit(result)
                        dismiss()
                    }
                }
                .disabled(result == nil).keyboardShortcut(.defaultAction)
            }
        }.padding(24).frame(width: 510).onAppear { focused = true }
    }
}

private struct ActivityShare: View {
    let snapshot: ActivitySnapshot
    @Environment(\.dismiss) private var dismiss
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            Text("Share activity").font(.title2.weight(.semibold))
            card.clipShape(RoundedRectangle(cornerRadius: 14))
            if let error { Text(error).foregroundStyle(.red) }
            HStack {
                Text("Aggregates only · no transcripts").foregroundStyle(.secondary)
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save PNG", action: save).keyboardShortcut(.defaultAction)
            }
        }.padding(22)
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 5) {
                    Text("VoicePen  /  30 days").font(.headline)
                    if let start = snapshot.start, let end = snapshot.end {
                        Text(HomeDashboardDateRangeFormatter.monthDayRangeText(from: start, to: end)).opacity(0.8)
                    }
                    Text(snapshot.words.formatted()).font(.system(size: 60, weight: .semibold)).tracking(-2)
                    Text("words dictated").font(.title3)
                }
                Spacer()
                Image("Listik").resizable().interpolation(.none).frame(width: 100, height: 100)
                    .clipShape(RoundedRectangle(cornerRadius: 20))
            }
            HStack {
                figure("\(snapshot.activeDays) / 30", "active days")
                figure(pace(snapshot.pace), "dictation pace")
                figure(snapshot.netSeconds.map(comparisonTime) ?? "—", (snapshot.netSeconds ?? 0) < 0 ? "est. extra time" : "est. time saved")
            }
            let peak = max(1, snapshot.wordCounts.compactMap { $0 }.max() ?? 1)
            HStack(alignment: .bottom, spacing: 3) {
                ForEach(snapshot.wordCounts.indices, id: \.self) { i in
                    let value = snapshot.wordCounts[i]
                    Rectangle().fill(Color(red: 0.67, green: 0.56, blue: 1))
                        .opacity(value == nil ? 0 : 1)
                        .frame(height: max(2, CGFloat(value ?? 0) * 40 / CGFloat(peak)))
                }
            }.frame(height: 40, alignment: .bottom)
            Text("Time estimate covers \(snapshot.paired) of \(snapshot.count) dictations.").font(.caption).opacity(0.8)
        }
        .padding(28).frame(width: 540).foregroundStyle(.white).background(Color(red: 0.13, green: 0.09, blue: 0.22))
    }

    private func figure(_ number: String, _ detail: String) -> some View {
        VStack(alignment: .leading) {
            Text(number).font(.title2.weight(.semibold))
            Text(detail).opacity(0.8)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func save() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = "VoicePen-30-days.png"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let renderer = ImageRenderer(content: card)
            renderer.scale = 2
            guard let cgImage = renderer.cgImage else { throw CocoaError(.fileWriteUnknown) }
            try ActivitySnapshot.save(NSBitmapImageRep(cgImage: cgImage), to: url)
            dismiss()
        } catch { self.error = error.localizedDescription }
    }
}

struct HomeStatusAction {
    let title: String
    let destination: VoicePenSettingsSection
}

private struct HomeStatusStrip: View {
    let appState: AppState
    let pushToTalkHint: String
    let action: HomeStatusAction?
    let performAction: (VoicePenSettingsSection) -> Void
    let theme: VoicePenTheme

    private var level: HomeStatusLevel {
        switch appState {
        case .ready:
            return .ready
        case .missingMicrophonePermission, .error:
            return .notReady
        case .starting, .meetingRecording, .meetingProcessing,
            .downloadingModel, .preparingModel, .missingAccessibilityPermission,
            .missingSystemAudioPermission, .missingModel:
            return .actionRequired
        }
    }

    private var statusText: String {
        switch appState {
        case .ready:
            return "Ready · Push-to-talk \(pushToTalkHint) · Meeting recording ⌘R"
        case .missingMicrophonePermission:
            return "Not ready · Microphone permission missing"
        case .missingAccessibilityPermission:
            return "Action required · Accessibility permission missing"
        case .missingSystemAudioPermission:
            return "Action required · System audio permission missing"
        case .missingModel:
            return "Action required · Model missing"
        case let .error(message):
            let trimmedMessage = message.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmedMessage.isEmpty ? "Not ready · Error" : "Not ready · \(trimmedMessage)"
        default:
            return appState.menuTitle
        }
    }

    var body: some View {
        HStack(spacing: 12) {
            Circle()
                .fill(level.color)
                .frame(width: 11, height: 11)
                .accessibilityHidden(true)

            Text(statusText)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(theme.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.84)
                .accessibilityValue(statusText)

            Spacer(minLength: 0)

            if let action {
                Button(action.title) {
                    performAction(action.destination)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .tint(theme.blue)
            }
        }
        .padding(.horizontal, 18)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .background(.quaternary.opacity(0.35), in: Capsule())
    }
}

private enum HomeStatusLevel {
    case ready
    case actionRequired
    case notReady

    var color: Color {
        switch self {
        case .ready:
            return .green
        case .actionRequired:
            return .orange
        case .notReady:
            return .red
        }
    }
}
