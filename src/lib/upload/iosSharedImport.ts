import { invoke } from "@tauri-apps/api/core";
import { getPlatform } from "@/lib/platform";
import { isTauriRuntime } from "@/lib/runtime/bridge";
import { useFileStore } from "@/stores/fileStore";
import { addFilesToUploadQueue, getMimeFromExtension } from "./uploadManager";

interface SharedImportFile {
  id: string;
  name: string;
  path: string;
  size: number;
}

interface SharedImportBatch {
  manifest: string;
  files: SharedImportFile[];
}

interface SharedImportResult {
  imports: SharedImportBatch[];
  error?: string | null;
}

let importing = false;
const claimedManifests = new Set<string>();

function acknowledgeAfterUploadsFinish(manifest: string, queueIds: string[]): void {
  let acknowledging = false;
  let unsubscribe = () => {};

  const checkQueue = () => {
    if (acknowledging) return;
    const queue = useFileStore.getState().uploadQueue;
    const items = queueIds.map((id) => queue.find((item) => item.id === id));
    if (items.every((item) => item?.status === "done")) {
      acknowledging = true;
      unsubscribe();
      void invoke("ios_ack_shared_import", { manifest }).catch((error) => {
        // Keep the manifest claimed for this app session so a failed ack does
        // not enqueue a second copy. It can be retried after the next launch.
        console.error("Could not acknowledge completed TeleDrive import:", error);
      });
    }
  };

  unsubscribe = useFileStore.subscribe(() => checkQueue());
  checkQueue();
}

/**
 * Imports files staged by the iOS Share Extension into TeleDrive's normal
 * upload queue. Manifests remain in the shared inbox until every queued file
 * reaches the successful "done" state, so an app restart can recover uploads.
 */
export async function importPendingSharedFiles(): Promise<number> {
  if (!isTauriRuntime() || getPlatform() !== "ios" || importing) return 0;
  importing = true;
  let queued = 0;
  try {
    const result = await invoke<SharedImportResult>("ios_list_shared_imports");
    if (result.error) throw new Error(result.error);

    for (const batch of result.imports ?? []) {
      if (claimedManifests.has(batch.manifest)) continue;
      const validFiles = (batch.files ?? []).filter(
        (file) =>
          typeof file.path === "string" &&
          file.path.length > 0 &&
          typeof file.name === "string" &&
          file.name.length > 0 &&
          Number.isFinite(file.size) &&
          file.size > 0
      );
      if (validFiles.length === 0) {
        await invoke("ios_ack_shared_import", { manifest: batch.manifest });
        continue;
      }

      claimedManifests.add(batch.manifest);
      const queueIds = addFilesToUploadQueue(
        validFiles.map((file) => ({
          name: file.name,
          size: file.size,
          path: file.path,
          type: getMimeFromExtension(file.name),
        }))
      );
      if (queueIds.length !== validFiles.length) {
        // Do not acknowledge an incomplete queue; the manifest stays available
        // for recovery after the next app launch.
        console.error("TeleDrive did not accept every shared file in the batch.");
        continue;
      }
      queued += validFiles.length;
      acknowledgeAfterUploadsFinish(batch.manifest, queueIds);
    }
  } finally {
    importing = false;
  }
  return queued;
}
