import Foundation
import Testing
@testable import FocusQueueCore

private func paneSelectionFixture() throws -> URL {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("pane-selection-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    return root
}

@Test("Only a live agent marker in a task session reports a selection")
func paneSelectionContextParsing() {
    let context = TmuxController.paneSelectionContext(from: "fq-task-kai-121\tA1\n")
    #expect(context?.taskID == "kai-121" && context?.subtaskID == "A1")
    // Plain shell: no agent marker, nothing to locate.
    #expect(TmuxController.paneSelectionContext(from: "fq-task-kai-121\t\n") == nil)
    // A session outside the task naming never maps to a queue task.
    #expect(TmuxController.paneSelectionContext(from: "fq-claude-abc\tA1\n") == nil)
    #expect(TmuxController.paneSelectionContext(from: "\n") == nil)
}

@Test("A repeated selection of the same pane is recorded once")
func paneSelectionStoreDedupe() throws {
    let root = try paneSelectionFixture()
    defer { try? FileManager.default.removeItem(at: root) }
    let store = PaneSelectionStore(root: root)

    #expect(store.record(taskID: "KAI-121", subtaskID: "A1", paneID: "%7"))
    let first = try #require(store.load())
    #expect(first.serial == 1 && first.taskID == "KAI-121" && first.subtaskID == "A1")

    // The select-window hook can fire right after select-pane for the same
    // pane; the repeat must not bump the serial or re-notify.
    #expect(!store.record(taskID: "KAI-121", subtaskID: "A1", paneID: "%7"))
    #expect(store.load() == first)

    // A different pane advances the serial so the app scrolls again.
    #expect(store.record(taskID: "KAI-121", subtaskID: "A2", paneID: "%8"))
    #expect(store.load()?.serial == 2 && store.load()?.subtaskID == "A2")
}
