// Grand Line - native macOS app.
//
// Self-test for the Whiteboard's From image (`fm/grandline-whiteboard-from-image`):
// a screenshot of a diagram in, editable Excalidraw skeletons out.
//
// Everything here runs without the real model. A recorded answer - captured
// once from a real `claude -p` run on the sample architecture diagram this
// branch was built against - stands in for the reply, and a fake `claude`
// script stands in for the process, so what is measured is this app's half:
//
//  - **Intake.** What is accepted and refused (a non-image, an oversized
//    file, a tiny picture, a concealed clipboard), the downscale, and the JPEG
//    fallback.
//  - **The request.** The image travels on stdin inside one stream-json user
//    message and never in argv, and `--tools ""` stays on. Asserted from
//    inside a fake `claude` that records what it was really given.
//  - **The reply.** The recorded answer parses into the shapes and bound
//    arrows the picture shows; "no diagram" is a friendly message, not a
//    parse error.
//  - **The run.** Success, a model-side error, a missing `claude`, and Cancel
//    stopping the child.
//  - **The popover.** Draw and Cancel through the popover's own buttons.
//
// The live half - the result landing on a real canvas - is in
// `WhiteboardViewSelfTest`.
//
// `FM_RUN_WHITEBOARD_IMAGE_TESTS=1 .build/debug/GrandLine`.

// GL-27: compiled into debug builds only.
#if FM_SELFTESTS

import AppKit
import Foundation

/// Main-actor: it drives main-actor types (the board history, the
/// popover's controller), and the dispatch enters it on the main thread.
@MainActor
enum WhiteboardImageSelfTest {

    static func run() -> Bool {
        var ok = true
        func check(_ condition: Bool, _ message: String) {
            SelfTestAssertions.record(condition, message, &ok)
        }

        withScratch { dir in
            checkFileIntake(dir, check)
            checkDownscaleAndFallback(check)
            checkPasteboardIntake(dir, check)
            checkRequestShape(check)
            checkBytesNeverReachArgv(dir, check)
            checkRecordedReply(check)
            checkNoDiagram(check)
            checkRuns(dir, check)
            checkCancel(dir, check)
            checkPopoverDrawAndCancel(dir, check)
        }
        WhiteboardDiagram.claudePathOverrideForTests = nil

        print(ok ? "WhiteboardImageSelfTest: OK" : "WhiteboardImageSelfTest: FAILURES")
        return ok
    }

    // MARK: Fixtures

    /// A real `claude -p` answer (claude 2.1.345, 2026-12-15) to this app's own
    /// prompt for a 900 x 520 picture of a browser, a load balancer, two app
    /// servers and Postgres. Recorded once; the suite never calls the model.
    nonisolated static let recordedReply = #"""
    [{"type":"ellipse","id":"browser","x":40,"y":220,"width":140,"height":70,"strokeColor":"#555555","backgroundColor":"#ffffff","fillStyle":"solid","label":{"text":"Browser","fontSize":16}},{"type":"rectangle","id":"lb","x":250,"y":215,"width":170,"height":80,"strokeColor":"#3b78d8","backgroundColor":"#dbeafe","fillStyle":"solid","roundness":{"type":3},"label":{"text":"Load balancer","fontSize":16}},{"type":"rectangle","id":"appa","x":500,"y":100,"width":160,"height":80,"strokeColor":"#2f9e44","backgroundColor":"#dcf5da","fillStyle":"solid","roundness":{"type":3},"label":{"text":"App server A","fontSize":16}},{"type":"rectangle","id":"appb","x":500,"y":330,"width":160,"height":80,"strokeColor":"#2f9e44","backgroundColor":"#dcf5da","fillStyle":"solid","roundness":{"type":3},"label":{"text":"App server B","fontSize":16}},{"type":"rectangle","id":"pg","x":730,"y":215,"width":140,"height":80,"strokeColor":"#d99a0b","backgroundColor":"#fdefc8","fillStyle":"solid","roundness":{"type":3},"label":{"text":"Postgres","fontSize":16}},{"type":"arrow","x":180,"y":255,"width":70,"height":0,"strokeColor":"#555555","start":{"id":"browser"},"end":{"id":"lb"}},{"type":"arrow","x":420,"y":240,"width":80,"height":-90,"strokeColor":"#555555","start":{"id":"lb"},"end":{"id":"appa"}},{"type":"arrow","x":420,"y":270,"width":80,"height":90,"strokeColor":"#555555","start":{"id":"lb"},"end":{"id":"appb"}},{"type":"arrow","x":660,"y":150,"width":70,"height":90,"strokeColor":"#555555","start":{"id":"appa"},"end":{"id":"pg"}},{"type":"arrow","x":660,"y":360,"width":70,"height":-90,"strokeColor":"#555555","start":{"id":"appb"},"end":{"id":"pg"}}]
    """#

    /// A picture of `size` pixels: boxes and lines, so it compresses like a
    /// real diagram screenshot.
    nonisolated static func diagramImage(width: Int, height: Int) -> NSImage {
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height,
                                   bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                   colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSColor.white.setFill()
        NSRect(x: 0, y: 0, width: width, height: height).fill()
        NSColor.systemBlue.setStroke()
        let box = NSBezierPath(rect: NSRect(x: width / 8, y: height / 3, width: width / 4, height: height / 4))
        box.lineWidth = 3
        box.stroke()
        let line = NSBezierPath()
        line.move(to: NSPoint(x: width * 3 / 8, y: height / 2))
        line.line(to: NSPoint(x: width * 3 / 4, y: height / 2))
        line.lineWidth = 3
        line.stroke()
        NSGraphicsContext.restoreGraphicsState()
        let image = NSImage(size: NSSize(width: width, height: height))
        image.addRepresentation(rep)
        return image
    }

    /// Random pixels: the worst case for PNG, so it is what triggers the
    /// JPEG fallback.
    nonisolated static func noiseImage(width: Int, height: Int) -> NSImage {
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height,
                                   bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                   colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        var generator = SystemRandomNumberGenerator()
        if let data = rep.bitmapData {
            for i in 0..<(rep.bytesPerRow * height) {
                data[i] = (i % 4 == 3) ? 255 : UInt8.random(in: 0...255, using: &generator)
            }
        }
        let image = NSImage(size: NSSize(width: width, height: height))
        image.addRepresentation(rep)
        return image
    }

    nonisolated static func pngData(_ image: NSImage) -> Data {
        guard let rep = image.representations.first as? NSBitmapImageRep,
              let png = rep.representation(using: .png, properties: [:]) else { return Data() }
        return png
    }

    // MARK: Intake

    private static func checkFileIntake(_ dir: URL, _ check: (Bool, String) -> Void) {
        let text = dir.appendingPathComponent("notes.txt")
        try? "not a picture".write(to: text, atomically: true, encoding: .utf8)
        check(failure(WhiteboardImageDiagram.prepare(fileURL: text))?.contains("isn't an image") == true,
              "a text file is refused as not an image")

        let missing = dir.appendingPathComponent("gone.png")
        check(failure(WhiteboardImageDiagram.prepare(fileURL: missing)) != nil, "a missing file is refused")

        // A sparse file reports its logical size without writing 21MB.
        let huge = dir.appendingPathComponent("huge.png")
        FileManager.default.createFile(atPath: huge.path, contents: Data())
        if let handle = try? FileHandle(forWritingTo: huge) {
            try? handle.truncate(atOffset: UInt64(WhiteboardImageDiagram.maxFileBytes + 1024 * 1024))
            try? handle.close()
        }
        let hugeMessage = failure(WhiteboardImageDiagram.prepare(fileURL: huge)) ?? ""
        check(hugeMessage.contains("The limit is"), "an oversized file is refused with the limit stated (got \(hugeMessage))")

        let tiny = dir.appendingPathComponent("tiny.png")
        try? pngData(diagramImage(width: 12, height: 12)).write(to: tiny)
        check(failure(WhiteboardImageDiagram.prepare(fileURL: tiny))?.contains("too small") == true,
              "a 12 x 12 picture is refused as too small to read")

        let good = dir.appendingPathComponent("Payments architecture.png")
        try? pngData(diagramImage(width: 900, height: 520)).write(to: good)
        switch WhiteboardImageDiagram.prepare(fileURL: good) {
        case .failure(let error):
            check(false, "a real diagram picture is accepted (got \(error.message))")
        case .success(let prepared):
            check(prepared.attachment.mediaType == "image/png", "a diagram travels as PNG")
            check(prepared.pixelWidth == 900 && prepared.pixelHeight == 520,
                  "a picture under the cap keeps its size (got \(prepared.pixelWidth) x \(prepared.pixelHeight))")
            check(prepared.sourceName == "Payments architecture", "the file name, without its extension, names the board")
        }
    }

    private static func checkDownscaleAndFallback(_ check: (Bool, String) -> Void) {
        switch WhiteboardImageDiagram.prepare(image: diagramImage(width: 4000, height: 2000), sourceName: nil) {
        case .failure(let error):
            check(false, "a large screenshot is accepted (got \(error.message))")
        case .success(let prepared):
            let cap = Int(WhiteboardImageDiagram.maxPixelDimension)
            check(prepared.pixelWidth == cap, "the long edge is shrunk to \(cap) (got \(prepared.pixelWidth))")
            check(abs(prepared.pixelHeight - cap / 2) <= 1, "the aspect ratio is kept (got \(prepared.pixelHeight))")
            check(NSBitmapImageRep(data: prepared.attachment.data)?.pixelsWide == cap,
                  "the bytes sent are the shrunk picture, not the original")
        }

        // The JPEG fallback, with the cap set between the two encodings so
        // the fixture decides the branch rather than the noise.
        let noise = noiseImage(width: 300, height: 300)
        guard case .success(let asPNG) = WhiteboardImageDiagram.prepare(image: noise, sourceName: nil, maxEncodedBytes: .max),
              let rep = NSBitmapImageRep(data: asPNG.attachment.data),
              let jpeg = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.8]) else {
            check(false, "the noise fixture encodes")
            return
        }
        let png = asPNG.attachment.data.count
        check(jpeg.count < png, "fixture: noise is smaller as JPEG (\(jpeg.count)) than as PNG (\(png))")
        let between = (png + jpeg.count) / 2
        switch WhiteboardImageDiagram.prepare(image: noise, sourceName: nil, maxEncodedBytes: between) {
        case .failure(let error): check(false, "a picture too big as PNG falls back to JPEG (got \(error.message))")
        case .success(let prepared):
            check(prepared.attachment.mediaType == "image/jpeg", "a picture too big as PNG travels as JPEG")
            check(prepared.attachment.data.count <= between, "the JPEG is under the cap")
        }
        let tooDetailed = failure(WhiteboardImageDiagram.prepare(image: noise, sourceName: nil, maxEncodedBytes: jpeg.count - 1))
        check(tooDetailed?.contains("too detailed") == true, "a picture too big even as JPEG is refused, with what to do")
    }

    private static func checkPasteboardIntake(_ dir: URL, _ check: (Bool, String) -> Void) {
        let board = NSPasteboard(name: NSPasteboard.Name("fm.selftest.whiteboard-image.\(UUID().uuidString)"))
        defer { board.releaseGlobally() }

        board.clearContents()
        check(!WhiteboardImageDiagram.canRead(board), "an empty clipboard offers nothing")
        check(failure(WhiteboardImageDiagram.prepare(pasteboard: board))?.contains("no image on the clipboard") == true,
              "an empty clipboard says to copy a screenshot first")

        // A screenshot copied to the clipboard has no file.
        board.clearContents()
        board.setData(pngData(diagramImage(width: 600, height: 400)), forType: .png)
        check(WhiteboardImageDiagram.canRead(board), "raw PNG data on the clipboard is readable")
        if case .success(let prepared) = WhiteboardImageDiagram.prepare(pasteboard: board) {
            check(prepared.sourceName == nil && prepared.pixelWidth == 600, "a clipboard screenshot is read, with no file name")
        } else {
            check(false, "a clipboard screenshot is read")
        }

        // A Finder copy or drag carries the file.
        let file = dir.appendingPathComponent("From Finder.png")
        try? pngData(diagramImage(width: 640, height: 360)).write(to: file)
        board.clearContents()
        board.writeObjects([file as NSURL])
        if case .success(let prepared) = WhiteboardImageDiagram.prepare(pasteboard: board) {
            check(prepared.sourceName == "From Finder", "a file on the pasteboard is read as that file")
        } else {
            check(false, "a file on the pasteboard is read")
        }

        // A concealed item is refused before anything is read from it.
        board.clearContents()
        board.declareTypes([.png] + CredentialVaultClipboard.concealedMarkerTypes.prefix(1), owner: nil)
        board.setData(pngData(diagramImage(width: 600, height: 400)), forType: .png)
        board.setString("", forType: CredentialVaultClipboard.concealedMarkerTypes[0])
        check(CredentialVaultClipboard.isConcealed(board), "fixture: the marker makes the board concealed")
        check(failure(WhiteboardImageDiagram.prepare(pasteboard: board))?.contains("concealed") == true,
              "a concealed clipboard is refused even when it carries an image")
    }

    // MARK: The request

    private static func checkRequestShape(_ check: (Bool, String) -> Void) {
        let argv = ClaudeOneShot.argv(extraArguments: [], builtInTools: ClaudeOneShot.noBuiltInTools, streamsInput: true)
        check(argv.first == "-p", "the image run is still `-p`")
        if let tools = argv.firstIndex(of: "--tools") {
            check(argv.indices.contains(tools + 1) && argv[tools + 1] == "", "the image run keeps `--tools \"\"`")
        } else {
            check(false, "the image run keeps `--tools`")
        }
        for (flag, value) in [("--input-format", "stream-json"), ("--output-format", "stream-json")] {
            let i = argv.firstIndex(of: flag)
            check(i.map { argv.indices.contains($0 + 1) && argv[$0 + 1] == value } == true, "\(flag) \(value)")
        }
        check(argv.contains("--verbose"), "stream-json output in -p mode needs --verbose")
        let plain = ClaudeOneShot.argv(extraArguments: [], builtInTools: ClaudeOneShot.noBuiltInTools)
        check(plain.suffix(2) == ["--output-format", "json"] && !plain.contains("--input-format"),
              "a text-only run is unchanged")

        let bytes = pngData(diagramImage(width: 64, height: 64))
        let message = ClaudeOneShot.streamJSONUserMessage(
            prompt: "draw it", images: [ClaudeImageAttachment(mediaType: "image/png", data: bytes)])
        let text = String(data: message, encoding: .utf8) ?? ""
        check(text.hasSuffix("\n") && text.dropLast().contains("\n") == false, "the message is exactly one line")
        guard let object = try? JSONSerialization.jsonObject(with: message) as? [String: Any],
              let inner = object["message"] as? [String: Any],
              let content = inner["content"] as? [[String: Any]] else {
            check(false, "the message decodes as a stream-json user message")
            return
        }
        check(object["type"] as? String == "user" && inner["role"] as? String == "user", "a user message")
        check(content.count == 2, "one image block and one text block")
        let source = content.first?["source"] as? [String: Any]
        check(content.first?["type"] as? String == "image", "the image comes first")
        check(source?["type"] as? String == "base64" && source?["media_type"] as? String == "image/png",
              "the image is base64 with its media type")
        check((source?["data"] as? String).flatMap { Data(base64Encoded: $0) } == bytes, "the image bytes round-trip")
        check(content.last?["type"] as? String == "text" && content.last?["text"] as? String == "draw it",
              "the prompt is the text block")

        let prompt = WhiteboardImageDiagram.prompt(width: 900, height: 520)
        check(prompt.contains("900 \u{00D7} 520"), "the prompt states the picture's size")
        check(prompt.contains(WhiteboardImageDiagram.noDiagramMarker), "the prompt says how to answer when there is no diagram")
        check(prompt.contains(WhiteboardDiagram.formatRules), "the prompt carries Generate's own format rules")
    }

    /// The real proof: a fake `claude` writes down its argv and its stdin.
    private static func checkBytesNeverReachArgv(_ dir: URL, _ check: (Bool, String) -> Void) {
        let argsFile = dir.appendingPathComponent("argv.txt")
        let stdinFile = dir.appendingPathComponent("stdin.txt")
        let reply = resultLine(recordedReply, isError: false)
        let script = writeScript(dir, """
        printf '%s\\n' "$@" > '\(argsFile.path)'
        cat > '\(stdinFile.path)'
        printf '%s\\n' '{"type":"system","subtype":"init"}'
        printf '%s\\n' '\(shellQuoted(reply))'
        """)
        WhiteboardDiagram.claudePathOverrideForTests = script.path
        guard case .success(let prepared) = WhiteboardImageDiagram.prepare(image: diagramImage(width: 900, height: 520),
                                                                           sourceName: nil) else {
            check(false, "fixture: the picture prepares")
            return
        }
        let outcome = runSync(prepared)
        check(outcome.elements?.count == 10, "a stream-json reply with a leading line parses (got \(outcome))")
        let argv = (try? String(contentsOf: argsFile, encoding: .utf8)) ?? ""
        let stdin = (try? Data(contentsOf: stdinFile)) ?? Data()
        let base64 = prepared.attachment.data.base64EncodedString()
        check(!argv.isEmpty && stdin.count > base64.count, "fixture: the fake claude recorded both")
        check(!argv.contains(String(base64.prefix(64))), "no image bytes in argv")
        check(argv.count < 400, "argv stays a handful of flags (\(argv.count) bytes)")
        check(String(data: stdin, encoding: .utf8)?.contains(base64) == true, "the image bytes arrived on stdin")
        let leftovers = (try? FileManager.default.contentsOfDirectory(atPath: FileManager.default.temporaryDirectory.path))?
            .filter { $0.hasSuffix(".png") && $0.contains("whiteboard") } ?? []
        check(leftovers.isEmpty, "no temporary copy of the picture is written")
    }

    // MARK: The reply

    private static func checkRecordedReply(_ check: (Bool, String) -> Void) {
        guard case .success(let elements) = WhiteboardImageDiagram.parse(recordedReply) else {
            check(false, "the recorded reply parses")
            return
        }
        let labels = elements.compactMap { ($0["label"] as? [String: Any])?["text"] as? String }
        check(labels == ["Browser", "Load balancer", "App server A", "App server B", "Postgres"],
              "every box in the picture comes back with its exact text (got \(labels))")
        check(elements.first?["type"] as? String == "ellipse", "the browser keeps its ellipse")
        let arrows = elements.filter { $0["type"] as? String == "arrow" }
        let bound = arrows.filter { ($0["start"] as? [String: Any])?["id"] != nil && ($0["end"] as? [String: Any])?["id"] != nil }
        check(arrows.count == 5 && bound.count == 5, "all five connections come back as bound arrows")
        check(elements.contains { $0["backgroundColor"] as? String == "#dbeafe" }, "the colours survive the parse")

        let fenced = "```json\n" + recordedReply + "\n```"
        if case .success(let again) = WhiteboardImageDiagram.parse(fenced) {
            check(again.count == elements.count, "a fenced reply parses the same")
        } else {
            check(false, "a fenced reply parses")
        }
    }

    private static func checkNoDiagram(_ check: (Bool, String) -> Void) {
        for reply in ["NO_DIAGRAM", "  no_diagram\n", "NO_DIAGRAM - this is a photo of a cat."] {
            check(failure(WhiteboardImageDiagram.parse(reply)) == WhiteboardImageDiagram.noDiagramMessage,
                  "\(reply.debugDescription) reads as the friendly no-diagram message")
        }
        let prose = failure(WhiteboardImageDiagram.parse("Here is your diagram, I think."))
        check(prose != nil && prose != WhiteboardImageDiagram.noDiagramMessage,
              "prose is a failure, but not mistaken for no-diagram")
    }

    // MARK: Runs

    private static func checkRuns(_ dir: URL, _ check: (Bool, String) -> Void) {
        let prepared = try? WhiteboardImageDiagram.prepare(image: diagramImage(width: 300, height: 200), sourceName: nil).get()
        guard let prepared else { return check(false, "fixture: the picture prepares") }

        WhiteboardDiagram.claudePathOverrideForTests = writeScript(dir, "cat >/dev/null\nprintf '%s\\n' '\(shellQuoted(resultLine("NO_DIAGRAM", isError: false)))'").path
        check(runSync(prepared).message == WhiteboardImageDiagram.noDiagramMessage, "a no-diagram reply reaches the captain as such")

        WhiteboardDiagram.claudePathOverrideForTests = writeScript(dir, "cat >/dev/null\nprintf '%s\\n' '\(shellQuoted(resultLine("not logged in", isError: true)))'").path
        check(runSync(prepared).message?.contains("not logged in") == true, "a model-side error is shown as it was given")

        WhiteboardDiagram.claudePathOverrideForTests = "/nonexistent/claude-\(UUID().uuidString)"
        var completed: String?
        let token = WhiteboardImageDiagram.run(prepared) { result in
            if case .failure(let error) = result { completed = error.message }
        }
        let deadline = Date().addingTimeInterval(10)
        while completed == nil && Date() < deadline { RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.05)) }
        check(token != nil || completed != nil, "a missing claude answers rather than going quiet")
        check(completed != nil, "a missing claude fails cleanly")
    }

    /// Cancel terminates the child: the run ends in well under the fake's
    /// sleep.
    private static func checkCancel(_ dir: URL, _ check: (Bool, String) -> Void) {
        let prepared = try? WhiteboardImageDiagram.prepare(image: diagramImage(width: 300, height: 200), sourceName: nil).get()
        guard let prepared else { return check(false, "fixture: the picture prepares") }
        WhiteboardDiagram.claudePathOverrideForTests = writeScript(dir, "cat >/dev/null\nsleep 30\nprintf '%s\\n' '\(shellQuoted(resultLine(recordedReply, isError: false)))'").path
        var finished = false
        let started = Date()
        let token = WhiteboardImageDiagram.run(prepared) { _ in finished = true }
        let settle = Date().addingTimeInterval(0.5)
        while Date() < settle { RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.05)) }
        check(token != nil && !finished, "fixture: the run is still going before Cancel")
        token?.cancel()
        let deadline = Date().addingTimeInterval(10)
        while !finished && Date() < deadline { RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.05)) }
        let elapsed = Date().timeIntervalSince(started)
        check(finished && elapsed < 8, "Cancel stops the child at once (\(String(format: "%.1f", elapsed))s of a 30s run)")
    }

    // MARK: The popover

    /// Draw and Cancel through the popover's own buttons, with the sink a
    /// stand-in for the canvas.
    private static func checkPopoverDrawAndCancel(_ dir: URL, _ check: (Bool, String) -> Void) {
        autoreleasepool {
            let popover = WhiteboardImageViewController()
            let board = NSPasteboard(name: NSPasteboard.Name("fm.selftest.whiteboard-image.\(UUID().uuidString)"))
            defer { board.releaseGlobally() }
            popover.pasteboard = board
            var inserted: (count: Int, append: Bool, name: String?)?
            popover.onGenerated = { elements, append, name, done in
                inserted = (elements.count, append, name)
                done(nil)
            }
            _ = popover.view
            check(!popover.debugDrawEnabled, "Draw is off until there is a picture")
            check(popover.debugPrivacyText.contains("Sends the image to Claude"),
                  "the popover states what leaves the Mac (got \(popover.debugPrivacyText))")

            board.clearContents()
            popover.debugClickPaste()
            check(popover.debugStatus.contains("no image on the clipboard"), "Paste with nothing to paste says so")

            board.clearContents()
            board.setData(pngData(diagramImage(width: 900, height: 520)), forType: .png)
            popover.debugClickPaste()
            check(popover.debugDrawEnabled, "Paste loads the picture and enables Draw")
            check(popover.debugWell.debugSizeText.contains("900 \u{00D7} 520"), "the well shows what was loaded")

            WhiteboardDiagram.claudePathOverrideForTests = writeScript(dir, "cat >/dev/null\nprintf '%s\\n' '\(shellQuoted(resultLine(recordedReply, isError: false)))'").path
            popover.debugSetAppends(false)
            popover.debugClickDraw()
            check(popover.debugIsRunning && popover.debugCancelVisible, "Draw shows Cancel while it runs")
            let deadline = Date().addingTimeInterval(10)
            while inserted == nil && Date() < deadline { RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.05)) }
            check(inserted?.count == 10 && inserted?.append == false, "the parsed diagram reaches the board, replacing it")
            check(popover.debugStatus.hasPrefix("Drew 10 elements on the board"), "the status counts what was drawn (got \(popover.debugStatus))")
            check(!popover.debugIsRunning && !popover.debugCancelVisible, "Cancel goes once the run ends")

            // The checkbox stays live during a run and is read when the reply
            // lands, so a change made while Claude reads still counts.
            inserted = nil
            WhiteboardDiagram.claudePathOverrideForTests = writeScript(dir, "cat >/dev/null\nsleep 1\nprintf '%s\\n' '\(shellQuoted(resultLine(recordedReply, isError: false)))'").path
            popover.debugSetAppends(false)
            popover.debugClickDraw()
            check(popover.debugIsRunning, "the second run is in flight")
            popover.debugSetAppends(true)
            let liveDeadline = Date().addingTimeInterval(10)
            while inserted == nil && Date() < liveDeadline { RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.05)) }
            check(inserted?.append == true, "ticking Add during a run decides where the diagram lands")

            // Cancel: the sink is never reached.
            inserted = nil
            WhiteboardDiagram.claudePathOverrideForTests = writeScript(dir, "cat >/dev/null\nsleep 30\nprintf '%s\\n' '\(shellQuoted(resultLine(recordedReply, isError: false)))'").path
            popover.debugClickDraw()
            popover.debugClickCancel()
            check(popover.debugStatus == "Cancelled. Nothing was added to the board.", "Cancel says nothing was added")
            let settle = Date().addingTimeInterval(1)
            while Date() < settle { RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.05)) }
            check(inserted == nil, "a cancelled run never reaches the board")
            check(popover.debugDrawEnabled, "Draw is available again after Cancel")

            // A failure leaves the board alone and says why.
            WhiteboardDiagram.claudePathOverrideForTests = writeScript(dir, "cat >/dev/null\nprintf '%s\\n' '\(shellQuoted(resultLine("NO_DIAGRAM", isError: false)))'").path
            popover.debugClickDraw()
            let failDeadline = Date().addingTimeInterval(10)
            while popover.debugIsRunning && Date() < failDeadline { RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.05)) }
            check(inserted == nil && popover.debugStatus == WhiteboardImageDiagram.noDiagramMessage,
                  "no diagram leaves the board alone and says so")
        }
    }

    // MARK: Helpers

    private static func failure<T>(_ result: Result<T, WhiteboardDiagramError>) -> String? {
        if case .failure(let error) = result { return error.message }
        return nil
    }

    private struct Outcome: CustomStringConvertible {
        let elements: [[String: Any]]?
        let message: String?
        var description: String { elements.map { "success(\($0.count))" } ?? "failure(\(message ?? "?"))" }
    }

    /// Pumps the main run loop: the completion is dispatched to main.
    private static func runSync(_ prepared: WhiteboardImageDiagram.Prepared) -> Outcome {
        var outcome: Outcome?
        WhiteboardImageDiagram.run(prepared) { result in
            switch result {
            case .success(let elements): outcome = Outcome(elements: elements, message: nil)
            case .failure(let error): outcome = Outcome(elements: nil, message: error.message)
            }
        }
        let deadline = Date().addingTimeInterval(15)
        while outcome == nil && Date() < deadline { RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.05)) }
        return outcome ?? Outcome(elements: nil, message: "timed out")
    }

    /// The last line `claude -p --output-format stream-json` prints.
    private static func resultLine(_ result: String, isError: Bool) -> String {
        let object: [String: Any] = ["type": "result", "subtype": isError ? "error" : "success",
                                     "is_error": isError, "result": result, "session_id": "fixture"]
        let data = (try? JSONSerialization.data(withJSONObject: object)) ?? Data()
        return String(data: data, encoding: .utf8) ?? "{}"
    }

    private static func shellQuoted(_ text: String) -> String {
        text.replacingOccurrences(of: "'", with: "'\\''")
    }

    private static func writeScript(_ dir: URL, _ body: String) -> URL {
        let url = dir.appendingPathComponent("fake-claude-\(UUID().uuidString).sh")
        try? "#!/bin/sh\n\(body)\n".write(to: url, atomically: true, encoding: .utf8)
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        return url
    }

    private static func withScratch(_ body: (URL) -> Void) {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("fm-whiteboard-image-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        body(dir)
    }
}

#endif
