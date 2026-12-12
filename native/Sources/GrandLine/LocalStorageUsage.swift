// Grand Line - native macOS app.
//
// FR5-O-02 of full review 5: how much the two growing local folders hold.
//
// Saved article text (`reading-list-articles/`) and voice memo recordings
// (`voice-memos/`) are the two stores from full review 4 that grow with use.
// FR5-B-03 removes each file when its link or memo page goes, and FR5-S-04
// caps one article's text. What was still missing is a place that says how
// big the two folders are, and a way to give the article text back without
// deleting links: Settings › Backup & Restore's Storage row, which reads
// this.
//
// Measured whole, unlike `BackupFileArchiveBuilder.measure`, which stops at
// the backup's own limits because it answers "what would an export carry".
// This answers "what is on the disk".

import Foundation

struct LocalStorageUsage: Equatable {
    var files: Int
    var bytes: Int
    /// The folder is there and could not be listed (GL-21). Never shown as
    /// an empty folder.
    var unreadable: Bool

    static let none = LocalStorageUsage(files: 0, bytes: 0, unreadable: false)

    /// Every regular file under `directory`, hidden ones included, since a
    /// hidden file takes room too. A folder that does not exist is empty.
    static func measure(directory: URL) -> LocalStorageUsage {
        let fm = FileManager.default
        var isDirectory: ObjCBool = false
        guard fm.fileExists(atPath: directory.path, isDirectory: &isDirectory) else { return .none }
        guard isDirectory.boolValue,
              let walker = fm.enumerator(at: directory, includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey]) else {
            return LocalStorageUsage(files: 0, bytes: 0, unreadable: true)
        }
        var usage = LocalStorageUsage.none
        for case let url as URL in walker {
            let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
            guard values?.isRegularFile == true else { continue }
            usage.files += 1
            usage.bytes += values?.fileSize ?? 0
        }
        return usage
    }

    /// "12 files, 3.4 MB", "none", or the unreadable warning.
    var phrase: String {
        if unreadable { return "\u{26A0} the folder could not be read" }
        if files == 0 { return "none" }
        return "\(CountWords.counted(files, "file")), \(SettingsController.byteText(bytes))"
    }
}
