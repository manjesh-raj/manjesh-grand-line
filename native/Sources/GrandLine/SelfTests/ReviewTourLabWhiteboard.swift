// Grand Line - native macOS app.
//
// The review lab's verbs for the Whiteboard's From image and its board list
// (`fm/grandline-whiteboard-from-image`), so a review can render both from
// the current build rather than from a throwaway probe:
//
//     ux whiteboard seed                       four saved boards, and the
//                                              sample diagram drawn on the
//                                              canvas as the open one
//     ux whiteboard image <name> [state]       From image's popover, where
//                                              state is empty, loaded,
//                                              running, drawn or nodiagram
//     ux whiteboard layout                     logs the canvas's width and
//                                              whether Excalidraw chose its
//                                              compact (mobile) layout
//
// `seed` draws the recorded model answer `WhiteboardImageSelfTest` holds; no
// model is called. The popover is rendered in its own off-screen window, at
// its own fitting size. A picture named `sample-diagram.png` in the tour's
// directory is what the popover loads; without one it draws its own.
// GL-27: debug builds only.

#if FM_SELFTESTS

import AppKit

extension ReviewTourLab {

    static func applyWhiteboardUX(_ parts: [String], shell: WorkspaceShellController, outputDirectory: URL) -> String? {
        guard parts.first == "whiteboard" else { return nil }
        let rest = Array(parts.dropFirst())
        return MainActor.assumeIsolated {
            switch rest.first ?? "" {
            case "seed":
                return seedWhiteboard(shell: shell)
            case "layout":
                return whiteboardLayout(shell: shell)
            case "image":
                guard rest.count >= 2 else { return "ux whiteboard image FAILED - usage: whiteboard image <name> [state]" }
                return renderImagePopover(name: rest[1], state: rest.count > 2 ? rest[2] : "empty",
                                          outputDirectory: outputDirectory)
            default:
                return "ux whiteboard FAILED - usage: whiteboard seed | whiteboard image <name> [state]"
            }
        }
    }

    @MainActor
    private static func seedWhiteboard(shell: WorkspaceShellController) -> String {
        let controller = shell.debugWhiteboard
        _ = controller.view
        let web = controller.debugWebView
        let ready = Date().addingTimeInterval(30)
        while !web.isReady && Date() < ready { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
        guard web.isReady else { return "ux whiteboard seed FAILED - the canvas never reported ready" }

        let history = controller.debugHistory
        let day: TimeInterval = 86_400
        let now = Date()
        for (name, age, count) in [("Login sequence", 34 * day, 6), ("Incident 4127 timeline", 9 * day, 14),
                                   ("Checkout flow", 2 * day, 9), ("Q1 platform roadmap", 1 * day, 21)] {
            _ = history.store.save(id: nil, sceneJSON: WhiteboardBoardsSelfTest.scene([name]), elementCount: count,
                                   name: name, now: now.addingTimeInterval(-age))
        }
        guard case .success(let elements) = WhiteboardImageDiagram.parse(WhiteboardImageSelfTest.recordedReply) else {
            return "ux whiteboard seed FAILED - the recorded reply no longer parses"
        }
        history.nameNextSave("payments-architecture")
        var loaded = false
        controller.debugLoad(elements: elements, append: false) { _ in loaded = true }
        let deadline = Date().addingTimeInterval(10)
        while !loaded && Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
        var saved = false
        history.debugSaveNow { saved = true }
        while !saved && Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
        web.call("fitToContent")
        RunLoop.main.run(until: Date().addingTimeInterval(0.6))
        return "ux whiteboard seed (\(history.store.boards.count) boards, open: \(history.currentID.flatMap { history.store.board(id: $0)?.name } ?? "none"))"
    }

    /// Excalidraw picks its compact layout from its container's width
    /// (under 730pt) through a resize handler throttled to an animation
    /// frame, so a render taken straight after a resize can show the old
    /// layout. This asks the page which one it is really showing.
    @MainActor
    private static func whiteboardLayout(shell: WorkspaceShellController) -> String {
        let web = shell.debugWhiteboard.debugWebView
        // An off-screen web view is given animation frames rarely, so the
        // throttled handler can still be waiting on the last resize. Fire one
        // and give it time, so a render after this shows what a window on a
        // display would.
        web.evaluateJavaScript("window.dispatchEvent(new Event('resize'))", completionHandler: nil)
        RunLoop.main.run(until: Date().addingTimeInterval(1.5))
        var answer: String?
        web.evaluateJavaScript("""
            (() => { const e = document.querySelector('.excalidraw');
              return (e ? e.getBoundingClientRect().width.toFixed(0) : 'none') + 'pt, '
                + (e && e.classList.contains('excalidraw--mobile') ? 'compact' : 'desktop'); })()
            """) { value, error in answer = (value as? String) ?? "error \(String(describing: error))" }
        let deadline = Date().addingTimeInterval(5)
        while answer == nil && Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
        return "ux whiteboard layout: \(answer ?? "no answer") (web view \(Int(web.bounds.width))pt)"
    }

    @MainActor
    private static func renderImagePopover(name: String, state: String, outputDirectory: URL) -> String {
        let content = WhiteboardImageViewController()
        let board = NSPasteboard(name: NSPasteboard.Name("fm.tour.whiteboard-image.\(UUID().uuidString)"))
        defer { board.releaseGlobally() }
        content.pasteboard = board
        content.onGenerated = { _, _, _, done in done(nil) }
        _ = content.view

        let sample = outputDirectory.appendingPathComponent("sample-diagram.png")
        let script = FileManager.default.temporaryDirectory.appendingPathComponent("fm-tour-claude-\(UUID().uuidString).sh")
        defer {
            try? FileManager.default.removeItem(at: script)
            WhiteboardDiagram.claudePathOverrideForTests = nil
        }
        func fake(_ result: String, sleep: Int = 0) {
            let object: [String: Any] = ["type": "result", "is_error": false, "result": result]
            let line = String(data: (try? JSONSerialization.data(withJSONObject: object)) ?? Data(), encoding: .utf8) ?? "{}"
            let body = "#!/bin/sh\ncat >/dev/null\nsleep \(sleep)\nprintf '%s\\n' '\(line.replacingOccurrences(of: "'", with: "'\\''"))'\n"
            try? body.write(to: script, atomically: true, encoding: .utf8)
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
            WhiteboardDiagram.claudePathOverrideForTests = script.path
        }
        func wait(until condition: () -> Bool) {
            let deadline = Date().addingTimeInterval(10)
            while !condition() && Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
        }

        if state != "empty" {
            board.clearContents()
            if FileManager.default.fileExists(atPath: sample.path) {
                board.writeObjects([sample as NSURL])
            } else {
                board.setData(WhiteboardImageSelfTest.pngData(WhiteboardImageSelfTest.diagramImage(width: 900, height: 520)),
                              forType: .png)
            }
            content.debugClickPaste()
        }
        switch state {
        case "running":
            fake(WhiteboardImageSelfTest.recordedReply, sleep: 20)
            content.debugClickDraw()
        case "drawn":
            fake(WhiteboardImageSelfTest.recordedReply)
            content.debugClickDraw()
            wait { !content.debugIsRunning }
        case "nodiagram":
            fake("NO_DIAGRAM")
            content.debugClickDraw()
            wait { !content.debugIsRunning }
        default:
            break
        }
        content.view.layoutSubtreeIfNeeded()
        let size = NSSize(width: WhiteboardImageViewController.width, height: max(content.view.fittingSize.height, 280))
        let url = outputDirectory.appendingPathComponent("\(name).png")
        let written = renderFixed(content.view, size: size, to: url)
        if state == "running" { content.debugClickCancel() }
        return written ? "ux whiteboard image \(state) -> \(url.path)" : "ux whiteboard image FAILED - nothing to cache for \(name)"
    }
}

#endif
