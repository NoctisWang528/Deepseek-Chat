import UIKit
import WebKit

/// Write one complete archive before giving Files a copy. A cancelled picker leaves no partial backup.
final class ArchiveExporter: NSObject, WKScriptMessageHandlerWithReply, UIDocumentPickerDelegate {
    weak var presenter: UIViewController?
    private(set) var fileURL: URL?
    private var output: FileHandle?
    private var pickerReply: ((Any?, String?) -> Void)?
    private let directory = FileManager.default.temporaryDirectory.appendingPathComponent("ChatHistoryExport")

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage,
                               replyHandler: @escaping (Any?, String?) -> Void) {
        let origin = message.frameInfo.securityOrigin
        guard message.frameInfo.isMainFrame, origin.protocol == BundleContent.home.scheme,
              origin.host == BundleContent.home.host,
              let args = message.body as? [String: String] else {
            replyHandler(nil, "Invalid archive request")
            return
        }
        do {
            switch args["action"] {
            case "begin":
                guard pickerReply == nil, let name = args["name"],
                      name.range(of: #"^deepseek_data-[0-9-]+\.zip$"#, options: .regularExpression) != nil
                else { throw CocoaError(.fileWriteInvalidFileName) }
                reset()
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                let file = directory.appendingPathComponent(name)
                try Data().write(to: file)
                fileURL = file
                output = try FileHandle(forWritingTo: file)
            case "write":
                guard let output, let text = args["data"], text.utf8.count <= 1_398_104,
                      let chunk = Data(base64Encoded: text) else { throw CocoaError(.fileWriteUnknown) }
                try output.write(contentsOf: chunk)
            case "finish":
                guard let fileURL, let output, let presenter, presenter.presentedViewController == nil
                else { throw CocoaError(.fileWriteUnknown) }
                try output.close()
                self.output = nil
                let picker = UIDocumentPickerViewController(forExporting: [fileURL], asCopy: true)
                picker.delegate = self
                pickerReply = replyHandler
                presenter.present(picker, animated: true)
                return
            case "cancel":
                reset()
            default:
                throw CocoaError(.fileWriteUnknown)
            }
            replyHandler(true, nil)
        } catch {
            reset()
            replyHandler(nil, error.localizedDescription)
        }
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        complete(saved: !urls.isEmpty)
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        complete(saved: false)
    }

    private func complete(saved: Bool) {
        let reply = pickerReply
        pickerReply = nil
        reset()
        reply?(saved, nil)
    }

    func reset() {
        try? output?.close()
        output = nil
        fileURL = nil
        try? FileManager.default.removeItem(at: directory)
        pickerReply?(false, nil)
        pickerReply = nil
    }
}
