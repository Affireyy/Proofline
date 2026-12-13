import SwiftUI

struct ContentView: View {
    @ObservedObject var model: ProofModel

    var body: some View {
        NavigationSplitView {
            Sidebar(model: model)
                .navigationSplitViewColumnWidth(min: 240, ideal: 270, max: 340)
        } detail: {
            VStack(spacing: 0) {
                if let reason = Proofreader.unavailableReason {
                    Label(reason, systemImage: "exclamationmark.triangle")
                        .frame(maxWidth: .infinity)
                        .padding(10)
                        .background(.yellow.opacity(0.2))
                }
                if model.showSplit { split } else { editor }
                Divider()
                statusBar
            }
            .navigationTitle("Proofline")
        }
    }

    private var editor: some View {
        ZStack(alignment: .topLeading) {
            HighlightTextView(model: model, kind: .editor)
            if model.text.isEmpty {
                Text("Paste or type your text here…")
                    .font(.system(size: 15))
                    .foregroundStyle(.tertiary)
                    .padding(.leading, 25)
                    .padding(.top, 20)
                    .allowsHitTesting(false)
            }
        }
    }

    private var split: some View {
        HSplitView {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("Before").font(.headline)
                    Spacer()
                    Button("Back to editing") { model.showSplit = false }
                }
                .padding(12)
                HighlightTextView(model: model, kind: .before)
            }
            .frame(minWidth: 260, maxWidth: .infinity, maxHeight: .infinity)

            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("After").font(.headline)
                    Spacer()
                    Button("Copy") { model.copyResult() }
                    Button("Use this text") { model.useResult() }
                        .buttonStyle(.borderedProminent)
                }
                .padding(12)
                HighlightTextView(model: model, kind: .after)
            }
            .frame(minWidth: 300, maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var statusBar: some View {
        HStack(spacing: 10) {
            if model.isWorking {
                ProgressView(value: model.progress).frame(width: 140)
                Button("Stop") { model.cancel() }
            }
            Text(model.status).foregroundStyle(.secondary).lineLimit(2)
            Spacer()
        }
        .font(.callout)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }
}

struct Sidebar: View {
    @ObservedObject var model: ProofModel

    var body: some View {
        List {
            Section("Language") {
                Picker("Text", selection: $model.languageID) {
                    ForEach(model.languages) { Text($0.name).tag($0.id) }
                }
                Picker("Comments", selection: $model.commentID) {
                    Text("Same as text").tag("")
                    ForEach(model.languages) { Text($0.name).tag($0.id) }
                }
                Toggle("Fix punctuation and capitals", isOn: $model.punctuation)
                Toggle("Double-check suggestions", isOn: $model.doubleCheck)
                    .help("Slower, but removes more unnecessary changes")
            }
            .disabled(model.isWorking)

            Section("Actions") {
                Button { model.check() } label: {
                    Label("Check grammar", systemImage: "text.magnifyingglass").frame(maxWidth: .infinity)
                }
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(!model.hasText || model.isWorking)

                Button { model.fixAll() } label: {
                    Label("Fix everything", systemImage: "wand.and.stars").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.return, modifiers: [.command, .shift])
                .disabled(!model.hasText || model.isWorking)
            }
            .controlSize(.large)

            if !model.listedIssues.isEmpty {
                Section("Suggestions (\(model.listedIssues.count))") {
                    ForEach(model.listedIssues) { issue in
                        Button { model.focusedIssue = issue.id } label: {
                            ChangeLabel(issue: issue)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .listStyle(.sidebar)
    }
}

struct ChangeLabel: View {
    let issue: Issue

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(issue.original).strikethrough().foregroundStyle(.secondary)
            Text(issue.replacement.isEmpty ? "(remove)" : issue.replacement).fontWeight(.medium)
            if let hint = issue.hint {
                Text(hint).font(.caption).foregroundStyle(.orange)
            }
        }
        .lineLimit(2)
    }
}

struct IssueCard: View {
    @ObservedObject var model: ProofModel
    let id: UUID
    let kind: PaneKind
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let issue = model.issue(id) {
                ChangeLabel(issue: issue)
                Divider()
                if let comment = issue.explanation {
                    Text(comment).fixedSize(horizontal: false, vertical: true)
                } else {
                    HStack {
                        ProgressView().controlSize(.small)
                        Text("Writing a comment…").foregroundStyle(.secondary)
                    }
                }
                HStack {
                    if kind == .editor {
                        Button("Apply") { close(); model.accept(id) }
                            .buttonStyle(.borderedProminent)
                        Button("Ignore") { close(); model.ignore(id) }
                    } else if kind == .after {
                        Button("Keep original") { close(); model.revert(id) }
                    }
                }
                .disabled(model.isWorking)
            }
        }
        .padding(14)
        .frame(width: 300, alignment: .leading)
    }
}
