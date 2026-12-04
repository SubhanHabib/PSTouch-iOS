#if os(iOS)
import UIKit
import UniformTypeIdentifiers

// "Sync saves with a folder": the Files app folder picker. Pick a folder in iCloud Drive to sync through iCloud
// with no Apple developer account; the same folder picked on another iPhone or iPad shares the saves.
@objc public final class PortKitSaveFolderPicker: NSObject, UIDocumentPickerDelegate {
    private var done: ((Bool) -> Void)?
    private static var current: PortKitSaveFolderPicker?

    @objc public static func present(from controller: UIViewController, completion: @escaping (Bool) -> Void) {
        let me = PortKitSaveFolderPicker(); me.done = completion; current = me
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.folder], asCopy: false)
        picker.delegate = me
        picker.directoryURL = FileManager.default.url(forUbiquityContainerIdentifier: nil)
        controller.present(picker, animated: true)
    }
    public func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        let ok = urls.first.map { (try? PortKitSaveSync.shared.useFolder($0)) != nil } ?? false
        done?(ok); Self.current = nil
    }
    public func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { done?(false); Self.current = nil }
}
#endif
