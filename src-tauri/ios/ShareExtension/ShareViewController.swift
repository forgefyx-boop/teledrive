import UIKit
import UniformTypeIdentifiers

/// Receives files shared from YTKACE (or any other app) and stages them in
/// TeleDrive's shared App Group inbox. The main TeleDrive app imports these
/// files into its normal upload queue after it becomes active.
final class ShareViewController: UIViewController {
    private let appGroup = "group.com.teledrive.app"
    private let inboxName = "SharedImportInbox"
    private var didStartReceiving = false

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !didStartReceiving else { return }
        didStartReceiving = true
        receiveSharedItems()
    }

    private func receiveSharedItems() {
        guard
            let extensionItems = extensionContext?.inputItems as? [NSExtensionItem],
            let container = FileManager.default.containerURL(
                forSecurityApplicationGroupIdentifier: appGroup
            )
        else {
            finishWithError("TeleDrive's shared storage is not configured.")
            return
        }

        let inbox = container.appendingPathComponent(inboxName, isDirectory: true)
        do {
            try FileManager.default.createDirectory(
                at: inbox, withIntermediateDirectories: true
            )
        } catch {
            finishWithError("Could not open the import folder.")
            return
        }

        let providers = extensionItems.flatMap { $0.attachments ?? [] }
        guard !providers.isEmpty else {
            finishWithError("No files were shared.")
            return
        }

        let group = DispatchGroup()
        let lock = NSLock()
        var imported: [[String: String]] = []
        var failures: [String] = []

        for provider in providers {
            group.enter()
            let registeredTypes = provider.registeredTypeIdentifiers.compactMap { UTType($0) }
            // Prefer the actual media/document type over generic wrappers such
            // as public.file-url. Some providers list the URL type first, which
            // can otherwise make the extension copy a URL representation
            // instead of the shared video/audio file.
            let type = registeredTypes.first(where: {
                $0.conforms(to: .movie) || $0.conforms(to: .audio) ||
                $0.conforms(to: .image) || $0.conforms(to: .pdf)
            }) ?? registeredTypes.first(where: { $0.conforms(to: .data) })
              ?? registeredTypes.first(where: { $0.conforms(to: .item) })
              ?? .data

            provider.loadFileRepresentation(forTypeIdentifier: type.identifier) {
                sourceURL, error in
                defer { group.leave() }
                guard let sourceURL else {
                    lock.lock()
                    failures.append(error?.localizedDescription ?? "A shared file could not be read.")
                    lock.unlock()
                    return
                }

                let id = UUID().uuidString
                let safeName = sourceURL.lastPathComponent.isEmpty ? "Shared file" : sourceURL.lastPathComponent
                let destination = inbox.appendingPathComponent("\(id)-\(safeName)")
                do {
                    // The provider URL is temporary; copy it before this callback returns.
                    try FileManager.default.copyItem(at: sourceURL, to: destination)
                    let attributes = try FileManager.default.attributesOfItem(atPath: destination.path)
                    let size = (attributes[.size] as? NSNumber)?.stringValue ?? "0"
                    lock.lock()
                    imported.append([
                        "id": id,
                        "name": safeName,
                        "filename": destination.lastPathComponent,
                        "size": size
                    ])
                    lock.unlock()
                } catch {
                    lock.lock()
                    failures.append("Could not copy \(safeName).")
                    lock.unlock()
                }
            }
        }

        group.notify(queue: .main) {
            guard !imported.isEmpty else {
                self.finishWithError(failures.first ?? "No files could be imported.")
                return
            }
            let manifest: [String: Any] = [
                "version": 1,
                "createdAt": ISO8601DateFormatter().string(from: Date()),
                "files": imported
            ]
            let manifestURL = inbox.appendingPathComponent("\(UUID().uuidString).json")
            do {
                let data = try JSONSerialization.data(withJSONObject: manifest, options: [.prettyPrinted])
                try data.write(to: manifestURL, options: .atomic)
                self.extensionContext?.completeRequest(returningItems: [], completionHandler: nil)
            } catch {
                self.finishWithError("Files were copied, but the import list could not be saved.")
            }
        }
    }

    private func finishWithError(_ message: String) {
        let item = NSExtensionItem()
        item.attributedTitle = NSAttributedString(string: "TeleDrive")
        item.attributedContentText = NSAttributedString(string: message)
        extensionContext?.cancelRequest(withError: NSError(
            domain: "com.teledrive.share",
            code: 1,
            userInfo: [NSLocalizedDescriptionKey: message]
        ))
    }
}
