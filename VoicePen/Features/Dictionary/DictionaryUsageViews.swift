import Foundation
import SwiftUI

struct DictionaryRuleUsageView: View {
    @ObservedObject var store: DictionaryStore
    let id: String

    var body: some View {
        Group {
            if let usage = store.usageByID?[id] {
                let inactive = usage.isInactive(at: Date())
                HStack(spacing: 4) {
                    Text("\(usage.count) replacements")
                    if inactive {
                        Text("Inactive")
                            .fontWeight(.medium)
                            .foregroundStyle(.orange)
                    }
                    if let date = usage.lastUsed {
                        Text(date, format: .relative(presentation: .numeric, unitsStyle: .narrow))
                    }
                }
                .help(help(for: usage))
                .accessibilityHint(help(for: usage))
            } else {
                Text(store.usageByID == nil ? "Usage unavailable" : "No data")
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .accessibilityElement(children: .combine)
    }

    private func help(for usage: DictionaryRuleUsage) -> String {
        let date = usage.lastUsed ?? usage.observedSince
        let label = usage.lastUsed == nil ? "Tracking since" : "Last used"
        return "\(label) \(date.formatted(date: .abbreviated, time: .standard)). Includes previews and repeated processing."
    }
}

struct DictionaryPhraseTestView: View {
    @ObservedObject var store: DictionaryStore
    @State private var phrase = ""
    @State private var result: DictionaryPhraseResult?
    @State private var failed = false

    var body: some View {
        Section {
            HStack {
                TextField("Sample phrase", text: $phrase)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(apply)
                Button("Apply", action: apply)
                    .disabled(phrase.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            if let result {
                Text(result.text).textSelection(.enabled)
                Text("\(result.replacementCount) replacements")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else if failed {
                Text("Unable to apply rules. Check the saved dictionary.").foregroundStyle(.red)
            }
        } header: {
            Text("Try a phrase")
        } footer: {
            Text("Uses saved rules and counts each replacement. The phrase stays out of history.")
        }
        .onChange(of: phrase) {
            result = nil
            failed = false
        }
        .onChange(of: store.entries) {
            result = nil
            failed = false
        }
    }

    private func apply() {
        guard !phrase.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        result = try? store.testPhrase(phrase)
        failed = result == nil
    }
}
