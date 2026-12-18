// Grand Line - native macOS app.
//
// Phase 2 of the SRE Lead redesign (`fm/grandline-sre-lead-phase2`): an
// answer's commands as `HelmCommandBlock`s. `SRELeadCommands.plan` decides
// which text is a command and where it goes; this builds the blocks and wires
// their Send to terminal to the controller's closures.
//
// The structured `sre-steps` block gets a "Do this next" kicker and numbered
// titles, the shape of the captain's mockup. The card around it (verdict line,
// evidence rows, a step's run status) is phase 4, and the evidence trail is
// phase 3; neither is here.

import AppKit

extension SRELeadChatView {

    static let stepsKicker = "Do this next"

    /// A column of command blocks, at the answer's text width.
    func commandGroupView(_ commands: [SRELeadCommand], steps: Bool) -> NSView {
        let group = NSStackView()
        group.orientation = .vertical
        group.alignment = .leading
        group.spacing = HelmMetrics.s2
        group.translatesAutoresizingMaskIntoConstraints = false
        if steps {
            let kicker = NSTextField(labelWithString: "")
            kicker.attributedStringValue = NSAttributedString(
                string: Self.stepsKicker.uppercased(),
                attributes: HelmType.kickerAttributes(color: HelmTheme.mutedInk(theme)))
            group.addArrangedSubview(kicker)
        }
        for (index, command) in commands.enumerated() {
            let block = makeCommandBlock(command, title: stepTitle(command, index: index, steps: steps))
            group.addArrangedSubview(block)
            block.widthAnchor.constraint(equalTo: group.widthAnchor).isActive = true
        }
        return group
    }

    /// "2. Roll back to revision 41" for a step, the plain title (if any)
    /// otherwise. A step the model left untitled is still numbered.
    func stepTitle(_ command: SRELeadCommand, index: Int, steps: Bool) -> String? {
        guard steps else { return command.title }
        return "\(index + 1). " + (command.title ?? "Step \(index + 1)")
    }

    private func makeCommandBlock(_ command: SRELeadCommand, title: String?) -> HelmCommandBlock {
        let content = HelmCommandBlock.Content(command: command.text, title: title, tagText: command.tagText,
                                               tagTint: command.risk.tint, tagIsDefault: command.isReadOnly)
        let block = HelmCommandBlock(content: content, availableWidth: answerTextWidth, theme: theme)
        let text = command.text
        if commandSendAvailability != nil {
            block.onSend = { [weak self] _ in
                guard let outcome = self?.onSendCommand?(text) else { return nil }
                return outcome.isReady ? SRELeadSendToTerminal.pastedNote : outcome.reason
            }
            block.sendAvailability = { [weak self] in
                let availability = self?.commandSendAvailability?(text) ?? .notAShell(nil)
                return (availability.isReady,
                        availability.isReady ? SRELeadSendToTerminal.readyTooltip : availability.reason)
            }
        }
        commandBlocks.append(block)
        return block
    }
}
