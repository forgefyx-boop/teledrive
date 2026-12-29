import Foundation

private let teleDriveShareGroup = "group.com.teledrive.app"
private let teleDriveInboxName = "SharedImportInbox"

private struct SharedImportManifest: Decodable {
    struct SharedFile: Decodable {
        let id: String
        let name: String
        let filename: String
        let size: String
    }
    let version: Int
    let createdAt: String
    let files: [SharedFile]
}

@_cdecl("teledrive_ios_list_shared_imports")
public func teledrive_ios_list_shared_imports(
    _ callback: @convention(c) (UnsafePointer<CChar>?, UnsafeMutableRawPointer?) -> Void,
    _ context: UnsafeMutableRawPointer?
) {
    let result: [String: Any]
    do {
        guard let root = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: teleDriveShareGroup
        ) else {
            throw NSError(domain: "TeleDriveShare", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "The TeleDrive App Group is not available."
            ])
        }
        let inbox = root.appendingPathComponent(teleDriveInboxName, isDirectory: true)
        try FileManager.default.createDirectory(at: inbox, withIntermediateDirectories: true)
        let manifests = try FileManager.default.contentsOfDirectory(
            at: inbox, includingPropertiesForKeys: nil
        ).filter { $0.pathExtension.lowercased() == "json" }

        var imports: [[String: Any]] = []
        for manifestURL in manifests {
            guard let data = try? Data(contentsOf: manifestURL),
                  let manifest = try? JSONDecoder().decode(SharedImportManifest.self, from: data),
                  manifest.version == 1 else { continue }

            var files: [[String: Any]] = []
            for file in manifest.files {
                // Only allow a plain filename inside the inbox; never trust manifest paths.
                guard !file.filename.isEmpty,
                      file.filename == URL(fileURLWithPath: file.filename).lastPathComponent else {
                    continue
                }
                let fileURL = inbox.appendingPathComponent(file.filename).standardizedFileURL
                guard fileURL.deletingLastPathComponent() == inbox.standardizedFileURL,
                      FileManager.default.fileExists(atPath: fileURL.path),
                      let size = Int64(file.size), size > 0 else { continue }
                files.append([
                    "id": file.id,
                    "name": file.name,
                    "path": fileURL.path,
                    "size": size
                ])
            }
            if !files.isEmpty {
                imports.append(["manifest": manifestURL.lastPathComponent, "files": files])
            }
        }
        result = ["imports": imports]
    } catch {
        result = ["error": error.localizedDescription, "imports": []]
    }

    guard let data = try? JSONSerialization.data(withJSONObject: result),
          let json = String(data: data, encoding: .utf8) else {
        "{}".withCString { callback($0, context) }
        return
    }
    json.withCString { callback($0, context) }
}

@_cdecl("teledrive_ios_ack_shared_import")
public func teledrive_ios_ack_shared_import(_ manifestName: UnsafePointer<CChar>) {
    let name = String(cString: manifestName)
    guard !name.isEmpty, name == URL(fileURLWithPath: name).lastPathComponent,
          let root = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: teleDriveShareGroup
          ) else { return }
    let inbox = root.appendingPathComponent(teleDriveInboxName, isDirectory: true)
    let manifest = inbox.appendingPathComponent(name).standardizedFileURL
    guard manifest.deletingLastPathComponent() == inbox.standardizedFileURL else { return }

    // The frontend acknowledges a manifest only after every upload reaches
    // "done", so its staged files can now be safely removed.
    if let data = try? Data(contentsOf: manifest),
       let decoded = try? JSONDecoder().decode(SharedImportManifest.self, from: data) {
        for file in decoded.files {
            guard !file.filename.isEmpty,
                  file.filename == URL(fileURLWithPath: file.filename).lastPathComponent else {
                continue
            }
            let fileURL = inbox.appendingPathComponent(file.filename).standardizedFileURL
            guard fileURL.deletingLastPathComponent() == inbox.standardizedFileURL else { continue }
            try? FileManager.default.removeItem(at: fileURL)
        }
    }
    try? FileManager.default.removeItem(at: manifest)
}
