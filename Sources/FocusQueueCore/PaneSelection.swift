import Foundation

/// The agent tmux pane the user last selected. The managed tmux server's
/// select hooks report it, and the app scrolls its task into view in the
/// queue beside the terminal.
public struct PaneSelection: Codable, Equatable, Sendable {
    public let taskID: String
    public let subtaskID: String
    public let paneID: String
    public let serial: Int
    public let date: Date

    public init(taskID: String, subtaskID: String, paneID: String, serial: Int, date: Date) {
        self.taskID = taskID
        self.subtaskID = subtaskID
        self.paneID = paneID
        self.serial = serial
        self.date = date
    }
}

public struct PaneSelectionStore: Sendable {
    public static let fileName = "pane-selection.json"
    public static let notificationName = "com.ecc.focusqueue.pane-selection"

    public let root: URL

    public init(root: URL) { self.root = root }

    private var fileURL: URL { root.appendingPathComponent(Self.fileName) }

    public func load() -> PaneSelection? {
        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        return try? JSONDecoder().decode(PaneSelection.self, from: data)
    }

    /// Records a selection. Returns false when it repeats the stored one, so
    /// a hook that fires twice for the same pane never re-flashes the queue.
    @discardableResult
    public func record(taskID: String, subtaskID: String, paneID: String, date: Date = Date()) -> Bool {
        let current = load()
        if let current,
           current.taskID == taskID, current.subtaskID == subtaskID, current.paneID == paneID {
            return false
        }
        let selection = PaneSelection(
            taskID: taskID, subtaskID: subtaskID, paneID: paneID,
            serial: (current?.serial ?? 0) + 1, date: date)
        guard let data = try? JSONEncoder().encode(selection),
              (try? data.write(to: fileURL, options: .atomic)) != nil else { return false }
        DistributedNotificationCenter.default().postNotificationName(
            Notification.Name(Self.notificationName), object: nil, userInfo: nil,
            deliverImmediately: true)
        return true
    }
}

extension TmuxController {
    /// The tmux hook entry point: resolves the selected pane's agent marker
    /// and records it. Panes without a live agent marker are ignored quietly,
    /// so plain shells never disturb the queue.
    public func recordPaneSelection(
        _ paneID: String, executable: String, supportDirectory: URL
    ) async throws {
        guard paneID.range(of: "^%[0-9]+$", options: .regularExpression) != nil else {
            return
        }
        let result = try await run(executable, [
            "display-message", "-p", "-t", paneID, "#{session_name}\t#{@focus-queue-agent}",
        ])
        guard result.succeeded,
              let context = Self.paneSelectionContext(from: result.standardOutput) else { return }
        let store = PaneSelectionStore(root: supportDirectory)
        store.record(taskID: context.taskID, subtaskID: context.subtaskID, paneID: paneID)
    }

    /// Parses `display-message` output into a task and agent. The session
    /// name must be a managed task session and the pane must carry a live
    /// agent marker; completed or restored panes carry a different one.
    public static func paneSelectionContext(from output: String) -> (taskID: String, subtaskID: String)? {
        let fields = output.trimmingCharacters(in: .whitespacesAndNewlines)
            .split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
        guard let session = fields.first, session.hasPrefix("fq-task-") else { return nil }
        let agent = fields.count > 1 ? fields[1] : ""
        guard !agent.isEmpty else { return nil }
        return (String(session.dropFirst("fq-task-".count)), agent)
    }
}
