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
5. Use `src-tauri/ios/ShareExtension/Info.plist` as the extension Info.plist.
6. Set the extension bundle ID to `com.teledrive.app.ShareExtension`.
7. Add the App Groups capability to BOTH the TeleDrive app target and the
   ShareExtension target. Enable `group.com.teledrive.app` on both.
8. Set the extension deployment target to the same iOS minimum as TeleDrive.
9. Embed the ShareExtension appex in the TeleDrive app's PlugIns build phase.
10. Sign both targets with the same Apple development team.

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

The app-side importer must validate manifest paths (never accept path traversal),
move or copy files into a durable app-owned staging folder, enqueue them through
the existing upload manager, and delete the manifest only after the queue has
accepted every file. It must preserve the original filename and clean up staged
files after upload completion or cancellation.

## Current status

The Swift receiver and its Info.plist are source scaffolding. The generated
Xcode project target, App Group entitlements, app-side inbox consumer, and
end-to-end device test are still required. Until those steps are completed,
TeleDrive import is not yet a working feature.
