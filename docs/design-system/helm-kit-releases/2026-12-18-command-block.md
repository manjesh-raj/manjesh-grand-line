# 2026-12-18 - A command block with Copy and Send to terminal

SRE Lead's answers gave the captain commands he could not copy on their own: Copy answer took the whole reply, and selecting a command inside a sentence dragged the prose along (`fm/grandline-sre-lead-phase2`, phase 2 of the SRE Lead redesign).

- `HelmCommandBlock` none → 1.0.0 (new): one command in a monospace well with no prompt, an optional title, a tag (a `HelmStatusPill`, dot and word for the default state), Copy that copies exactly the command, and an optional Send to terminal whose availability the caller answers on build, on hover and on click.
