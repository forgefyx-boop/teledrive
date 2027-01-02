# iOS Share Extension import (YTKACE -> TeleDrive)

This is the native receiving side for sending downloaded files from YTKACE to
TeleDrive. The extension stages shared files in an App Group inbox. It does not
upload them by itself: the TeleDrive app must consume the inbox and enqueue each
file with the existing `addFilesToUploadQueue()` function.

## Xcode target setup

1. Run `npm run ios:init` if the generated iOS project does not exist.
2. Open the generated `src-tauri/gen/apple/TeleDrive.xcodeproj` in Xcode.
3. Add a new **Share Extension** target named `ShareExtension`.
4. Add `src-tauri/ios/ShareExtension/ShareViewController.swift` to that target.
5. Add `src-tauri/ios/SharedImportBridge.swift` to the **TeleDrive app target** (not the extension target). This exports the native bridge used by Rust to read the shared inbox.
6. Use `src-tauri/ios/ShareExtension/Info.plist` as the extension Info.plist.
7. Set the extension bundle ID to `com.teledrive.app.ShareExtension`.
8. Add the App Groups capability to BOTH the TeleDrive app target and the
   ShareExtension target. Enable `group.com.teledrive.app` on both.
9. Set the extension deployment target to the same iOS minimum as TeleDrive.
10. Embed the ShareExtension appex in the TeleDrive app's PlugIns build phase.
11. Add the App Group entry from `src-tauri/ios/TeleDrive.entitlements` to the TeleDrive app's existing entitlements (merge it; do not remove other required entitlements). Set the extension target's Code Signing Entitlements to `src-tauri/ios/ShareExtension/ShareExtension.entitlements`.
12. Sign both targets with the same Apple development team.

## Inbox contract

The extension writes to:

`<App Group container>/SharedImportInbox/`

Each shared file is copied there using a unique prefix. A JSON manifest is
written only after the batch has finished copying. Manifest shape:

```json
{
  "version": 1,
  "createdAt": "ISO-8601 timestamp",
  "files": [
    {
      "id": "unique id",
      "name": "video.mp4",
      "filename": "unique-id-video.mp4",
      "size": "123456"
    }
  ]
}
```

The app-side importer validates each filename, checks that the file is inside the
App Group inbox, and enqueues its path through the existing upload manager after
TeleDrive restores the signed-in account and loads the drive. The app keeps the manifest until every queued file reaches the successful
`done` state. It then acknowledges the manifest, and the native bridge removes
the manifest and its staged media files. If an upload fails or the app closes,
the manifest and files stay in the inbox so the next app launch can retry.

## Current status

The Swift receiver, app-side native bridge, Rust commands, and frontend queue
consumer are now in the source branch. The generated Xcode Share Extension target
and App Group capabilities still need to be added in Xcode as described above.
The feature also needs an iOS device build and end-to-end test before it can be
called complete.
