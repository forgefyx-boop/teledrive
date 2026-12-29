import { invoke } from "@tauri-apps/api/core";
import { getPlatform } from "@/lib/platform";
import { isTauriRuntime } from "@/lib/runtime/bridge";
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

/**
 * Imports files staged by the iOS Share Extension into TeleDrive's normal
 * upload queue. The extension manifest is acknowledged only after enqueueing.
 */
export async function importPendingSharedFiles(): Promise<number> {
  if (!isTauriRuntime() || getPlatform() !== "ios" || importing) return 0;
  importing = true;
  let queued = 0;
  try {
    const result = await invoke<SharedImportResult>("ios_list_shared_imports");
    if (result.error) throw new Error(result.error);

    for (const batch of result.imports ?? []) {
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

      addFilesToUploadQueue(
        validFiles.map((file) => ({
          name: file.name,
          size: file.size,
          path: file.path,
          type: getMimeFromExtension(file.name),
        }))
      );
      queued += validFiles.length;
      await invoke("ios_ack_shared_import", { manifest: batch.manifest });
    }
  } finally {
    importing = false;
  }
  return queued;
}
