import AppKit
import SwiftUI

@MainActor
final class ProofModel: ObservableObject {
    @Published var text = ""
    @Published var issues: [Issue] = []          // highlights in the editor
    @Published var showSplit = false
    @Published var before = ""
    @Published var beforeIssues: [Issue] = []
    @Published var after = ""
    @Published var afterIssues: [Issue] = []
    @Published var isWorking = false
    @Published var progress = 0.0
    @Published var status = "Paste some text to begin."
    @Published var focusedIssue: UUID?           // set when a row in the sidebar is clicked

    @Published var languageID: String {
        didSet {
            UserDefaults.standard.set(languageID, forKey: "language")
            invalidate()
        }
    }
    @Published var commentID: String {           // "" = same as the text
        didSet {
            UserDefaults.standard.set(commentID, forKey: "comments")
            for i in issues.indices { issues[i].explanation = nil }
            for i in afterIssues.indices { afterIssues[i].explanation = nil }
        }
    }
    @Published var punctuation: Bool {
        didSet {
            UserDefaults.standard.set(punctuation, forKey: "punctuation")
            invalidate()
        }
    }

    @Published var doubleCheck: Bool {
        didSet {
            UserDefaults.standard.set(doubleCheck, forKey: "doubleCheck")
            invalidate()
        }
    }

    let languages = Proofreader.languages
    private var checked = false                  // do the highlights cover the current text?
    private var task: Task<Void, Never>?
    private var explaining = Set<UUID>()

    init() {
        let defaults = UserDefaults.standard
        let saved = defaults.string(forKey: "language") ?? ""
        let all = Proofreader.languages
        languageID = all.contains { $0.id == saved } ? saved
            : (all.first { $0.id == "en" }?.id ?? all.first?.id ?? "en")
        commentID = defaults.string(forKey: "comments") ?? ""
        punctuation = defaults.object(forKey: "punctuation") as? Bool ?? true
        doubleCheck = defaults.object(forKey: "doubleCheck") as? Bool ?? true
    }

    var hasText: Bool { !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    var listedIssues: [Issue] { showSplit ? afterIssues : issues }

    private func name(_ id: String) -> String {
        languages.first { $0.id == id }?.name ?? "English"
    }

    private func invalidate() {
        task?.cancel()
        checked = false
        issues = []
        showSplit = false
        status = "Settings changed. Check again."
    }

    // MARK: Editing

    func userEdited(_ newText: String) {
        guard newText != text else { return }
        issues = TextLogic.shift(issues, from: text, to: newText)
        text = newText
        checked = false
        status = hasText ? "Ready to check." : "Paste some text to begin."
    }

    func cancel() {
        task?.cancel()
    }

    // MARK: Checking and fixing

    func check() {
        start(thenFix: false)
    }

    func fixAll() {
        if checked { openSplit() } else { start(thenFix: true) }
    }

    private func start(thenFix: Bool) {
        guard hasText, !isWorking, Proofreader.unavailableReason == nil else { return }
        let source = text
        let language = name(languageID)
        let usePunctuation = punctuation
        let useDoubleCheck = doubleCheck
        let chunks = TextLogic.chunks(of: source)

        showSplit = false
        issues = []
        isWorking = true
        progress = 0
        status = "Checking…"

        task = Task {
            var skipped = 0
            var lastError = ""
            for (n, chunk) in chunks.enumerated() {
                if Task.isCancelled { break }
                do {
                    let fixed = try await Proofreader.correct(chunk.text, language: language, punctuation: usePunctuation)
                    if Task.isCancelled { break }
                    if TextLogic.isPlausible(original: chunk.text, corrected: fixed) {
                        let found = TextLogic.issues(original: chunk.text, corrected: fixed,
                                                     punctuation: usePunctuation)
                        for var issue in found {
                            if Task.isCancelled { break }
                            if useDoubleCheck {
                                status = "Double-checking…"
                                // If the second look fails, keep the suggestion for the user to judge.
                                let keep = (try? await Proofreader.confirms(issue, in: chunk.text, language: language)) ?? true
                                status = "Checking…"
                                if !keep { continue }
                            }
                            issue.range.location += chunk.location
                            issues.append(issue)
                        }
                    } else {
                        skipped += 1
                    }
                } catch {
                    skipped += 1
                    lastError = error.localizedDescription
                }
                progress = Double(n + 1) / Double(chunks.count)
            }

            isWorking = false
            if Task.isCancelled {
                status = "Stopped."
                return
            }
            checked = skipped == 0
            var message = issues.isEmpty ? "No mistakes found."
                : "\(issues.count) \(issues.count == 1 ? "suggestion" : "suggestions"). Click a highlight."
            if skipped > 0 {
                message = "\(issues.count) suggestions. \(skipped) of \(chunks.count) parts couldn't be checked. \(lastError)"
            }
            status = message
            if thenFix && !issues.isEmpty { openSplit() }
        }
    }

    func openSplit() {
        guard !issues.isEmpty else {
            status = "Nothing to fix."
            return
        }
        before = text
        beforeIssues = issues
        (after, afterIssues) = TextLogic.apply(issues, to: text)
        showSplit = true
        status = "\(afterIssues.count) \(afterIssues.count == 1 ? "fix" : "fixes") highlighted in green."
    }

    // MARK: Single issues

    func accept(_ id: UUID) {
        guard let issue = issues.first(where: { $0.id == id }) else { return }
        let ns = NSMutableString(string: text)
        ns.replaceCharacters(in: issue.range, with: issue.replacement)
        issues.removeAll { $0.id == id }
        issues = TextLogic.shift(issues, from: text, to: ns as String)
        text = ns as String
    }

    func ignore(_ id: UUID) {
        issues.removeAll { $0.id == id }
    }

    /// Undo one fix in the split view.
    func revert(_ id: UUID) {
        issues.removeAll { $0.id == id }
        beforeIssues = issues
        (after, afterIssues) = TextLogic.apply(issues, to: before)
        if issues.isEmpty { showSplit = false }
    }

    func copyResult() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(after, forType: .string)
        status = "Copied the fixed text."
    }

    func useResult() {
        text = after
        issues = []
        checked = true
        showSplit = false
        status = "Fixed text is now in the editor."
    }

    func issue(_ id: UUID) -> Issue? {
        issues.first { $0.id == id } ?? afterIssues.first { $0.id == id }
    }

    /// Comments are written only when asked for, which keeps checking fast.
    func explain(_ id: UUID) {
        guard let issue = issue(id), issue.explanation == nil, !explaining.contains(id) else { return }
        explaining.insert(id)
        let textLanguage = name(languageID)
        let replyLanguage = commentID.isEmpty ? textLanguage : name(commentID)
        Task {
            let comment: String
            do {
                comment = try await Proofreader.explain(issue, textLanguage: textLanguage, replyLanguage: replyLanguage)
            } catch {
                comment = "No comment available for this one."
            }
            if let i = issues.firstIndex(where: { $0.id == id }) { issues[i].explanation = comment }
            if let i = afterIssues.firstIndex(where: { $0.id == id }) { afterIssues[i].explanation = comment }
            explaining.remove(id)
        }
    }
}
