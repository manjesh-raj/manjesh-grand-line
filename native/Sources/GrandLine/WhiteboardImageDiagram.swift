// Grand Line - native macOS app.
//
// The Whiteboard's From image: a screenshot of a diagram in, the same diagram
// out as editable board elements.
//
// This is the third way onto the board, beside From text (`DiagramDSL`, no
// model) and Generate (`WhiteboardDiagram`, a description to Claude). It adds
// as little as it can:
//
//  - **The format is Generate's.** The prompt carries
//    `WhiteboardDiagram.formatRules` verbatim and the reply goes through
//    `WhiteboardDiagram.parse`, so the type allowlist, the element cap, the
//    frame `children` check and the `link`/scheme sanitiser all apply to a
//    diagram read from a picture exactly as they do to a described one.
//  - **The insertion path is Generate's.** The popover hands the parsed
//    skeleton to the same `WhiteboardController.load` sink, so `loadScene`
//    in `whiteboard.js` turns it into real elements (boxes, bound arrows,
//    text), never into a picture of the screenshot.
//  - **The model call is `ClaudeOneShot`'s.** The one addition is how the
//    picture travels (`ClaudeOneShot+Images.swift`): inside the stdin
//    message, never in argv and never in a temporary file.
//
// What is new here is the intake: deciding whether what the captain handed
// over is an image at all, how big it may be, and shrinking it to what the
// model actually reads.

import AppKit
import UniformTypeIdentifiers

enum WhiteboardImageDiagram {

    /// A picture the model reads well, from a chosen file, a drop or a paste.
    struct Prepared {
        let attachment: ClaudeImageAttachment
        /// The pixel grid actually sent, after any downscale.
        let pixelWidth: Int
        let pixelHeight: Int
        /// The file's name without its extension, for the board's name. `nil`
        /// for a pasted screenshot, which has no file behind it.
        let sourceName: String?
        /// What the popover shows while the image waits to be drawn.
        let preview: NSImage
    }

    // MARK: Limits

    /// The largest file accepted. A diagram screenshot is a few hundred KB;
    /// this bounds the read before anything is decoded (GL-35), and is
    /// generous enough for a full-screen Retina capture saved as PNG.
    static let maxFileBytes = 20 * 1024 * 1024

    /// The longest edge sent to the model, in pixels. Claude reads images at
    /// about this size and scales anything larger down itself, so sending more
    /// only costs time and upload with nothing gained.
    static let maxPixelDimension: CGFloat = 1568

    /// The most encoded bytes one image may carry. The API's per-image limit
    /// is 5MB of base64, which is 3.75MB of raw bytes.
    static let maxEncodedBytes = 3_750_000

    /// Below this on either edge there is nothing a model can read.
    static let minPixelDimension = 32

    /// A picture is a bigger ask than a description: the model has to read
    /// it before it can lay anything out. Twice Generate's 60s.
    static let timeout: TimeInterval = 120

    // MARK: Intake

    /// A file the captain chose or dropped.
    static func prepare(fileURL url: URL) -> Result<Prepared, WhiteboardDiagramError> {
        let values = try? url.resourceValues(forKeys: [.contentTypeKey, .fileSizeKey, .isRegularFileKey])
        guard values?.isRegularFile ?? FileManager.default.fileExists(atPath: url.path) else {
            return .failure(WhiteboardDiagramError(message: "That isn't a file Grand Line can open."))
        }
        let type = values?.contentType ?? UTType(filenameExtension: url.pathExtension)
        guard let type, type.conforms(to: .image) else {
            return .failure(WhiteboardDiagramError(
                message: "That file isn't an image. Choose a PNG, JPEG, HEIC or another picture of a diagram."))
        }
        if let size = values?.fileSize, size > maxFileBytes {
            return .failure(WhiteboardDiagramError(
                message: "That image is \(byteText(size)). The limit is \(byteText(maxFileBytes))."))
        }
        guard let image = NSImage(contentsOf: url) else {
            return .failure(WhiteboardDiagramError(message: "That image couldn't be read."))
        }
        return prepare(image: image, sourceName: url.deletingPathExtension().lastPathComponent)
    }

    /// A pasted or dropped pasteboard: a file first (a Finder copy or drag),
    /// then raw image data (a clipboard screenshot, which has no file).
    /// Main-actor, because the raw-image half reads through
    /// `ShiftImageAttachmentWell`, a view.
    @MainActor
    static func prepare(pasteboard: NSPasteboard) -> Result<Prepared, WhiteboardDiagramError> {
        // The app's one definition of "a secret is on the pasteboard", asked
        // before anything is read from it.
        guard !CredentialVaultClipboard.isConcealed(pasteboard) else {
            return .failure(WhiteboardDiagramError(message: "The clipboard holds a concealed item, not an image."))
        }
        let fileOnly: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: fileOnly) as? [URL],
           let url = urls.first {
            return prepare(fileURL: url)
        }
        // The shared intake every image well in the app reads a pasteboard
        // through; with no file on the board it is the raw-image half.
        guard let image = ShiftImageAttachmentWell.image(fromPasteboard: pasteboard) else {
            return .failure(WhiteboardDiagramError(
                message: "There's no image on the clipboard. Copy a screenshot first (\u{2303}\u{21E7}\u{2318}4)."))
        }
        return prepare(image: image, sourceName: nil)
    }

    /// Whether a drag or the clipboard offers anything worth trying, without
    /// reading it - the drop target's highlight and the Paste button's state.
    static func canRead(_ pasteboard: NSPasteboard) -> Bool {
        pasteboard.canReadObject(forClasses: [NSURL.self, NSImage.self],
                                 options: [.urlReadingFileURLsOnly: true])
            || pasteboard.canReadObject(forClasses: [NSImage.self], options: nil)
    }

    /// Shrink and encode. PNG keeps a diagram's thin lines and small text
    /// crisp, so it is the first choice; a photo-like screenshot too large as
    /// PNG falls back to JPEG rather than being refused.
    static func prepare(image: NSImage, sourceName: String?,
                        maxEncodedBytes: Int = maxEncodedBytes) -> Result<Prepared, WhiteboardDiagramError> {
        // The F15 capture encoder: draws on the image's own pixel grid and
        // caps the longest edge, which is the downscale this needs.
        guard let encoded = WhiteboardCaptureScene.pngCapture(from: image, maxPixelDimension: maxPixelDimension) else {
            return .failure(WhiteboardDiagramError(message: "That image couldn't be read."))
        }
        guard encoded.pixelWidth >= minPixelDimension, encoded.pixelHeight >= minPixelDimension else {
            return .failure(WhiteboardDiagramError(
                message: "That image is too small to read (\(encoded.pixelWidth) \u{00D7} \(encoded.pixelHeight) pixels)."))
        }
        var attachment = ClaudeImageAttachment(mediaType: "image/png", data: encoded.png)
        if encoded.png.count > maxEncodedBytes {
            guard let rep = NSBitmapImageRep(data: encoded.png),
                  let jpeg = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.8]),
                  jpeg.count <= maxEncodedBytes else {
                return .failure(WhiteboardDiagramError(
                    message: "That image is too detailed to send, even after shrinking it. Crop it to the diagram and try again."))
            }
            attachment = ClaudeImageAttachment(mediaType: "image/jpeg", data: jpeg)
        }
        let preview = NSImage(data: attachment.data) ?? image
        return .success(Prepared(attachment: attachment, pixelWidth: encoded.pixelWidth,
                                 pixelHeight: encoded.pixelHeight, sourceName: sourceName, preview: preview))
    }

    private static func byteText(_ bytes: Int) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }

    // MARK: Prompt

    /// What the model answers when the picture holds no diagram.
    static let noDiagramMarker = "NO_DIAGRAM"

    static func prompt(width: Int, height: Int) -> String {
        """
        The image above is a picture of a diagram. Reproduce it as an Excalidraw \
        diagram so it can be edited on a whiteboard. Reply with ONLY a JSON array \
        of Excalidraw "element skeleton" objects - no prose, no explanation, no \
        markdown code fence.

        Reproduce what the picture shows, not an improved version of it:
        - One shape for every box, circle or diamond, using the same shape type, \
        with its text as the shape's "label".
        - One arrow for every arrow and one line for every plain connector, bound \
        to the shapes it joins with "start" and "end", pointing the same way, \
        with its text as the arrow's "label".
        - Standalone text for titles and notes that are not inside a shape.
        - The same layout: keep every shape where it is relative to the others \
        and at about its size. The picture is \(width) \u{00D7} \(height) pixels; \
        use about that scale, starting near 0,0.
        - The same colours where the picture has them: strokeColor and \
        backgroundColor as hex, with fillStyle "solid" for a filled shape.
        - Copy every piece of text exactly. Do not invent shapes, labels or \
        connections that are not in the picture, and do not leave any out.

        If the picture does not contain a diagram (a photo, a screenshot of \
        ordinary text, a blank image), reply with exactly \(noDiagramMarker) and \
        nothing else.

        \(WhiteboardDiagram.formatRules)
        """
    }

    // MARK: Parsing

    /// The reply, as skeletons the page can load - or the friendly "no
    /// diagram here" answer, which is a result the captain can act on rather
    /// than a parse error.
    static func parse(_ text: String) -> Result<[[String: Any]], WhiteboardDiagramError> {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let opensJSON = trimmed.hasPrefix("[") || trimmed.hasPrefix("{") || trimmed.hasPrefix("```")
        if !opensJSON, trimmed.uppercased().contains(noDiagramMarker) {
            return .failure(WhiteboardDiagramError(message: noDiagramMessage))
        }
        return WhiteboardDiagram.parse(text)
    }

    static let noDiagramMessage =
        "Claude didn't find a diagram in that image. Try a screenshot of boxes and arrows, a flowchart or an architecture diagram."

    // MARK: Generation

    /// One read of one picture. `completion` is called on the main thread
    /// exactly once. The returned token cancels the run; `nil` means nothing
    /// was started (no `claude`), and `completion` has already been called.
    @discardableResult
    static func run(_ prepared: Prepared,
                    completion: @escaping (Result<[[String: Any]], WhiteboardDiagramError>) -> Void) -> SubprocessCancellation? {
        // Generate's own seam and resolver, so a suite's fake `claude` covers
        // both AI paths on this page.
        guard let claude = WhiteboardDiagram.claudePathOverrideForTests ?? SRELead.resolveClaude() else {
            completion(.failure(WhiteboardDiagramError(message: "claude is not installed or not on PATH")))
            return nil
        }
        return ClaudeOneShot.run(executable: claude,
                                 prompt: prompt(width: prepared.pixelWidth, height: prepared.pixelHeight),
                                 timeout: timeout,
                                 label: "claude -p (whiteboard image)",
                                 images: [prepared.attachment]) { result in
            switch result {
            case .success(let reply):
                completion(parse(reply.text))
            case .failure(let error):
                completion(.failure(WhiteboardDiagramError(message: error.message)))
            }
        }
    }
}
