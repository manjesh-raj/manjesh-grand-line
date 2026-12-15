// Grand Line - native macOS app.
//
// How a picture reaches `claude -p` (the Whiteboard's From image).
//
// `claude -p` has no flag that takes an image. What it does take is a
// `stream-json` user message on stdin, and that message's `content` may hold
// an `image` block next to the `text` one - the Messages API's own shape. So
// a run with images writes exactly one such message, one JSON object on one
// line, and closes stdin. `ClaudeOneShot.argv(..., streamsInput: true)` adds
// the three flags that form needs.
//
// Three properties this keeps, and why each matters:
//
//  - **The bytes never touch argv.** argv is readable by every process of the
//    same user through `ps` (SEC-02), and a screenshot is the captain's own
//    material. They travel on stdin, base64-encoded inside the message.
//  - **No temporary file.** The model never needs a path, so there is no copy
//    on disk to clean up afterwards and nothing for a crash to leave behind.
//  - **No built-in tool is needed.** The model reads the image from the
//    message itself, so `--tools ""` stays exactly as fail-closed as it is for
//    every other caller (`ClaudeOneShotToolPolicySelfTest`).
//
// Measured against claude 2.1.345 before this was written: a PNG sent this
// way came back read correctly (every box label of a sample diagram), and the
// last line of the `stream-json` output was the same `result` object the
// `json` envelope prints, so `ClaudeOneShot.parse` needed no change.

import Foundation

/// One picture for the model, already encoded and size-checked by the caller.
struct ClaudeImageAttachment: Equatable {
    /// `image/png` or `image/jpeg` - the two the encoder here produces.
    let mediaType: String
    let data: Data
}

extension ClaudeOneShot {

    /// The single `stream-json` user message a run with images writes to
    /// stdin: every image first, then the prompt, then a newline.
    ///
    /// Images lead because the prompt talks about "the image" - the order the
    /// Messages API's own guidance recommends for a vision request.
    static func streamJSONUserMessage(prompt: String, images: [ClaudeImageAttachment]) -> Data {
        var content: [[String: Any]] = images.map { image in
            [
                "type": "image",
                "source": [
                    "type": "base64",
                    "media_type": image.mediaType,
                    "data": image.data.base64EncodedString(),
                ] as [String: Any],
            ]
        }
        content.append(["type": "text", "text": prompt])
        let message: [String: Any] = [
            "type": "user",
            "message": ["role": "user", "content": content] as [String: Any],
        ]
        // Every value above is a string, a dictionary or an array of them, so
        // this cannot fail; an empty line would only make claude answer with
        // no input, which `parse` already reports as a failure.
        var data = (try? JSONSerialization.data(withJSONObject: message, options: [.withoutEscapingSlashes])) ?? Data()
        data.append(0x0A)
        return data
    }
}
