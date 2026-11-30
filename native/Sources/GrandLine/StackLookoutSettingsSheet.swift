// Grand Line - native macOS app.
//
// Stack Lookout's settings: where the checkout is, where Node and Terraform
// are, and the captain's projects. A sheet on the tab rather than a Settings
// category, for the reason DevOps Hub gives (`DevOpsHubSettingsSheet.swift`):
// these settings configure one tool, and belong next to it. The values live in
// the app's own preference store (`StackLookoutSettings`).
//
// Every edit here is a draft until Save, projects included, so Cancel really
// does undo a rename or a removal.
//
// `StackLookoutProjectPicker` is the one way a project is added, from the
// tab's header, its first-run hint and this sheet alike: an open panel for a
// `lookout.profile.yaml`, then a check that it is one, with the reason when it
// is not.

import AppKit
import UniformTypeIdentifiers

enum StackLookoutProjectPicker {

    /// Asks for a profile, checks it off the main thread, and adds it to
    /// `settings`. `completion` gets the new project, or nil when the captain
    /// cancelled or the file was refused (the refusal is shown here).
    static func choose(in window: NSWindow, settings: StackLookoutSettings,
                       completion: @escaping (StackLookoutProject?) -> Void) {
        pickProfile(in: window) { url in
            guard let url else { return completion(nil) }
            check(url) { result in
                switch result {
                case .failure(let error):
                    refuse(error.message)
                    completion(nil)
                case .success(let profile):
                    switch settings.add(profileURL: url, profile: profile) {
                    case .success(let project): completion(project)
                    case .failure(.alreadyListed(let name)):
                        refuse("That profile is already in the list, as \(name).")
                        completion(nil)
                    }
                }
            }
        }
    }

    static func pickProfile(in window: NSWindow, completion: @escaping (URL?) -> Void) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [UTType(filenameExtension: "yaml"), UTType(filenameExtension: "yml")].compactMap { $0 }
        panel.prompt = "Add Project"
        panel.message = "Choose the project\u{2019}s lookout.profile.yaml. Grand Line reads it and never writes into its folder."
        panel.beginSheetModal(for: window) { response in
            completion(response == .OK ? panel.url : nil)
        }
    }

    static func check(_ url: URL, completion: @escaping (Result<StackLookoutProfile, StackLookoutProfileError>) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let result = StackLookoutProfile.load(url)
            DispatchQueue.main.async { completion(result) }
        }
    }

    private static func refuse(_ reason: String) {
        HelmConfirm.confirm(HelmConfirm.Request(
            title: "That is not a profile Stack Lookout can use", body: reason, confirmTitle: "OK",
            cancelTitle: nil, symbol: "doc.badge.ellipsis",
            hue: HelmDomainHue(tint: ToolKind.stackLookout.tint)))
    }
}

final class StackLookoutSettingsSheet: NSViewController, NSTextFieldDelegate {

    var onSave: (() -> Void)?

    private let settings: StackLookoutSettings
    private var drafts: [StackLookoutProject]
    private let folderField = HelmTextField(placeholder: "~/path/to/stack-lookout")
    private let nodeField = HelmTextField(placeholder: "Found automatically")
    private let terraformField = HelmTextField(placeholder: "Found automatically")
    private var folderCaption: NSTextField?
    private var nodeCaption: NSTextField?
    private var terraformCaption: NSTextField?
    private let projectsStack = NSStackView()
    private var projectRows: [ProjectRow] = []
    private weak var form: HelmFormSheet?
    private var checkedFolder: String?
    private var checkedNode: String?
    private var checkedTerraform: String?

    init(settings: StackLookoutSettings = .shared) {
        self.settings = settings
        drafts = settings.projects
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    override func loadView() {
        let form = HelmFormSheet(title: "Stack Lookout Settings", scrolls: true,
                                 domainHue: HelmDomainHue(tint: ToolKind.stackLookout.tint))
        view = form
        self.form = form
        // A scrolling sheet keeps the size it is given (`sizeToFitContent`
        // only sizes a fixed one), as the command editor's does.
        form.setFrameSize(NSSize(width: HelmFormSheet.width, height: 660))
        form.setSubtitle("Where Stack Lookout is, the tools its collector runs, and your projects.")

        form.addSection("Stack Lookout")
        folderField.stringValue = settings.checkoutPath ?? ""
        form.addField("Checkout folder", pathRow(folderField, #selector(chooseFolder)))
        folderCaption = form.addCaption("The folder with Stack Lookout\u{2019}s package.json, built with "
                                        + StackLookoutCheckout.buildCommands.joined(separator: " and ") + ".")

        form.addSection("Tools")
        nodeField.stringValue = settings.nodePath ?? ""
        form.addField("Node", pathRow(nodeField, #selector(chooseNode)))
        nodeCaption = form.addCaption("Node \(StackLookoutTools.minimumNodeMajor) or newer runs the collector.")
        terraformField.stringValue = settings.terraformPath ?? ""
        form.addField("Terraform or OpenTofu", pathRow(terraformField, #selector(chooseTerraform)))
        terraformCaption = form.addCaption("Only for profiles with Terraform roots. The collector runs show and "
                                           + "plan, never apply, with test credentials.")

        let add = HelmButton(title: "Add Project\u{2026}", variant: .secondary, size: .small, symbol: "plus",
                             target: self, action: #selector(addProject))
        form.addSection("Projects", actions: [add])
        projectsStack.orientation = .vertical
        projectsStack.alignment = .leading
        projectsStack.spacing = HelmMetrics.s2
        projectsStack.translatesAutoresizingMaskIntoConstraints = false
        form.addRow(projectsStack)
        form.addCaption("Grand Line keeps each project\u{2019}s name and the path of its profile, nothing else. "
                        + "Removing one forgets it and leaves its folder alone.")
        rebuildProjectRows()

        for field in [folderField, nodeField, terraformField] { field.delegate = self }
        form.setFooter(target: self, confirmTitle: "Save", confirm: #selector(save), cancel: #selector(cancel))
        form.onApplyTheme = { [weak self] theme in
            for row in self?.projectRows ?? [] { row.applyTheme(theme) }
        }
        form.refreshTheme()
        checkFields()
    }

    private func pathRow(_ field: HelmTextField, _ action: Selector) -> NSView {
        let choose = HelmButton(title: "Choose\u{2026}", variant: .secondary, target: self, action: action)
        let row = NSStackView(views: [field, choose])
        row.orientation = .horizontal
        row.spacing = HelmMetrics.s2
        row.distribution = .fill
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        choose.setContentHuggingPriority(.required, for: .horizontal)
        choose.setContentCompressionResistancePriority(.required, for: .horizontal)
        return row
    }

    // MARK: Checking what was typed

    func controlTextDidEndEditing(_ obj: Notification) { checkFields() }
    func controlTextDidChange(_ obj: Notification) { checkFields() }

    private func text(_ field: NSTextField) -> String? {
        let value = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }

    /// Each caption says what Grand Line finds at the path, read off the
    /// main thread (GL-12). Node's check asks the binary its version.
    private func checkFields() {
        let folder = text(folderField) ?? ""
        if folder != checkedFolder {
            checkedFolder = folder
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                let line = Self.folderLine(StackLookoutCheckoutCheck.check(path: folder))
                DispatchQueue.main.async {
                    guard let self, self.checkedFolder == folder else { return }
                    self.folderCaption?.stringValue = line
                }
            }
        }
        let node = text(nodeField) ?? ""
        if node != checkedNode {
            checkedNode = node
            nodeCaption?.stringValue = "Looking for Node\u{2026}"
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                // The coordinator's runner, so a suite's fake answers here too.
                let runner = StackLookoutRunCoordinator.shared.runner
                let result = StackLookoutCollector.findNode(configured: node.isEmpty ? nil : node,
                                                            home: NSHomeDirectory(), runner: runner)
                let line: String
                switch result {
                case .success(let path):
                    let version = runner.version(of: path).stdout
                    line = "Found Node \(version.trimmingCharacters(in: .init(charactersIn: "v"))) at \(path)."
                case .failure(let problem):
                    line = problem.message
                }
                DispatchQueue.main.async {
                    guard let self, self.checkedNode == node else { return }
                    self.nodeCaption?.stringValue = line
                }
            }
        }
        let terraform = text(terraformField) ?? ""
        if terraform != checkedTerraform {
            checkedTerraform = terraform
            let candidates = terraform.isEmpty
                ? StackLookoutTools.terraformCandidates(binary: "terraform", configured: nil, home: NSHomeDirectory())
                    + StackLookoutTools.terraformCandidates(binary: "tofu", configured: nil, home: NSHomeDirectory())
                : [(terraform as NSString).expandingTildeInPath]
            let found = candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
            terraformCaption?.stringValue = found.map { "Found at \($0). Only for profiles with Terraform roots." }
                ?? (terraform.isEmpty ? "Not found. Only needed for profiles with Terraform roots."
                                      : "There is no program at that path.")
        }
    }

    static func folderLine(_ status: StackLookoutCheckoutStatus) -> String {
        switch status {
        case .notSet: return "Not set. Clone Stack Lookout, build it, and choose its folder."
        case .missing: return "There is no folder at that path."
        case .notStackLookout(_, let reason): return "Not Stack Lookout: \(reason)"
        case .notBuilt: return "Stack Lookout, not built yet. Run "
            + StackLookoutCheckout.buildCommands.joined(separator: " and ") + " in it."
        case .stale(_, let built, let checkedOut): return "Built from \(built), checked out at \(checkedOut). Rebuild it."
        case .unsafePage(_, let reason): return "Refused: \(reason)"
        case .ready(let checkout):
            let samples = checkout.samples.count == 1 ? "1 sample" : "\(checkout.samples.count) samples"
            let collector = checkout.collectorURL == nil ? ", collector not built" : ""
            return "Stack Lookout \(checkout.version), \(samples)\(collector)."
        }
    }

    // MARK: Choosing

    @objc private func chooseFolder() {
        choose(directory: true, message: "Choose your Stack Lookout checkout.") { [weak self] url in
            self?.folderField.stringValue = LocalProject.abbreviate(url.path)
            self?.checkFields()
        }
    }

    @objc private func chooseNode() {
        choose(directory: false, message: "Choose the node program, for example /opt/homebrew/bin/node.") { [weak self] url in
            self?.nodeField.stringValue = url.path
            self?.checkFields()
        }
    }

    @objc private func chooseTerraform() {
        choose(directory: false, message: "Choose the terraform or tofu program.") { [weak self] url in
            self?.terraformField.stringValue = url.path
            self?.checkFields()
        }
    }

    private func choose(directory: Bool, message: String, then: @escaping (URL) -> Void) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = directory
        panel.canChooseFiles = !directory
        panel.allowsMultipleSelection = false
        panel.treatsFilePackagesAsDirectories = true
        panel.showsHiddenFiles = !directory
        panel.prompt = "Choose"
        panel.message = message
        guard let window = view.window else { return }
        panel.beginSheetModal(for: window) { response in
            guard response == .OK, let url = panel.url else { return }
            then(url)
        }
    }

    @objc private func addProject() {
        guard let window = view.window else { return }
        StackLookoutProjectPicker.pickProfile(in: window) { [weak self] url in
            guard let self, let url else { return }
            StackLookoutProjectPicker.check(url) { [weak self] result in
                guard let self else { return }
                switch result {
                case .failure(let error):
                    HelmConfirm.confirm(HelmConfirm.Request(
                        title: "That is not a profile Stack Lookout can use", body: error.message,
                        confirmTitle: "OK", cancelTitle: nil, symbol: "doc.badge.ellipsis"))
                case .success(let profile):
                    let path = url.standardizedFileURL.path
                    guard !self.drafts.contains(where: { $0.profileURL.standardizedFileURL.path == path }) else { return }
                    self.drafts.append(StackLookoutProject(name: profile.name, profilePath: path))
                    self.rebuildProjectRows()
                }
            }
        }
    }

    // MARK: Projects

    private func rebuildProjectRows() {
        for row in projectRows {
            projectsStack.removeArrangedSubview(row)
            row.removeFromSuperview()
        }
        projectRows = drafts.map { project in
            let row = ProjectRow(project: project)
            row.onRename = { [weak self] name in self?.update(project.id) { $0.name = name } }
            row.onAllowRemote = { [weak self] on in self?.update(project.id) { $0.allowsRemoteEndpoint = on } }
            row.onRemove = { [weak self] in
                self?.drafts.removeAll { $0.id == project.id }
                self?.rebuildProjectRows()
            }
            return row
        }
        if projectRows.isEmpty {
            let empty = NSTextField(wrappingLabelWithString: "No projects yet. The samples from your checkout are "
                                    + "always there.")
            empty.font = HelmType.caption()
            empty.textColor = HelmTheme.mutedInk(ThemeManager.shared.theme)
            projectsStack.addArrangedSubview(empty)
            projectRows = []
            emptyLabel = empty
        } else {
            emptyLabel?.removeFromSuperview()
            emptyLabel = nil
            for row in projectRows {
                projectsStack.addArrangedSubview(row)
                row.widthAnchor.constraint(equalTo: projectsStack.widthAnchor).isActive = true
                row.applyTheme(ThemeManager.shared.theme)
            }
        }
    }

    private var emptyLabel: NSTextField?

    private func update(_ id: String, _ change: (inout StackLookoutProject) -> Void) {
        guard let index = drafts.firstIndex(where: { $0.id == id }) else { return }
        change(&drafts[index])
    }

    // MARK: Save

    @objc private func save() {
        // Gotcha (19): a name typed and not yet committed is read here.
        for row in projectRows { row.commitName() }
        settings.checkoutPath = text(folderField)
        settings.nodePath = text(nodeField)
        settings.terraformPath = text(terraformField)
        settings.replaceProjects(drafts)
        onSave?()
        dismiss(self)
    }

    @objc private func cancel() {
        dismiss(self)
    }

    #if FM_SELFTESTS
    var debugDrafts: [StackLookoutProject] { drafts }
    var debugFolderCaption: String? { folderCaption?.stringValue }
    func debugSetFolder(_ path: String) {
        folderField.stringValue = path
        checkFields()
    }
    func debugSave() { save() }
    var debugProjectRows: [NSView] { projectRows }
    #endif
}

/// One project in the sheet: its name (editable), its profile's path, the
/// remote-endpoint switch and Remove.
private final class ProjectRow: NSView, NSTextFieldDelegate {

    var onRename: ((String) -> Void)?
    var onAllowRemote: ((Bool) -> Void)?
    var onRemove: (() -> Void)?

    private let nameField = HelmTextField(placeholder: "Project name")
    private let pathLabel = NSTextField(labelWithString: "")
    private let remoteRow = HelmToggleRow(
        title: "Allow a remote endpoint",
        subtitle: "Off, only an emulator on this Mac is read. On, Grand Line warns before each run that reads elsewhere.")
    private var removeButton: HelmButton!

    init(project: StackLookoutProject) {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        nameField.stringValue = project.name
        nameField.delegate = self
        nameField.setAccessibilityLabel("Name of \(project.name)")
        pathLabel.stringValue = LocalProject.abbreviate(project.profilePath)
        pathLabel.font = HelmType.captionSmall()
        pathLabel.lineBreakMode = .byTruncatingMiddle
        pathLabel.toolTip = project.profilePath
        pathLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        remoteRow.isOn = project.allowsRemoteEndpoint
        remoteRow.onToggle = { [weak self] in
            guard let self else { return }
            self.onAllowRemote?(self.remoteRow.isOn)
        }
        removeButton = HelmButton(title: "Remove", variant: .quiet, size: .small, target: self,
                                  action: #selector(removeClicked))
        removeButton.setAccessibilityLabel("Remove \(project.name)")

        let top = NSStackView(views: [nameField, removeButton])
        top.orientation = .horizontal
        top.spacing = HelmMetrics.s2
        top.distribution = .fill
        nameField.setContentHuggingPriority(.defaultLow, for: .horizontal)
        nameField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        removeButton.setContentHuggingPriority(.required, for: .horizontal)
        removeButton.setContentCompressionResistancePriority(.required, for: .horizontal)

        let stack = NSStackView(views: [top, pathLabel, remoteRow])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = HelmMetrics.s1 + 2
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -HelmMetrics.s2),
            top.widthAnchor.constraint(equalTo: stack.widthAnchor),
            remoteRow.widthAnchor.constraint(equalTo: stack.widthAnchor),
            pathLabel.widthAnchor.constraint(lessThanOrEqualTo: stack.widthAnchor),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    func controlTextDidEndEditing(_ obj: Notification) { commitName() }

    func commitName() {
        let name = nameField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if !name.isEmpty { onRename?(name) }
    }

    @objc private func removeClicked() { onRemove?() }

    func applyTheme(_ theme: HelmTheme) {
        nameField.applyTheme(theme)
        pathLabel.textColor = HelmTheme.mutedInk(theme)
        remoteRow.applyTheme(theme)
    }
}
