use serde::{Deserialize, Serialize};
use std::ffi::{c_char, c_void, CStr, CString};
use tokio::sync::oneshot;

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SharedImportFile {
    pub id: String,
    pub name: String,
    pub path: String,
    pub size: u64,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct SharedImportBatch {
    pub manifest: String,
    pub files: Vec<SharedImportFile>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct SharedImportResult {
    #[serde(default)]
    pub imports: Vec<SharedImportBatch>,
    #[serde(default)]
    pub error: Option<String>,
}

#[cfg(target_os = "ios")]
mod native {
    use super::*;
    type ImportCallback = extern "C" fn(*const c_char, *mut c_void);

    extern "C" {
        fn teledrive_ios_list_shared_imports(callback: ImportCallback, context: *mut c_void);
        fn teledrive_ios_ack_shared_import(manifest_utf8: *const c_char);
    }

    extern "C" fn on_imports(json_ptr: *const c_char, context: *mut c_void) {
        if context.is_null() { return; }
        let sender = unsafe { Box::from_raw(context as *mut oneshot::Sender<String>) };
        let json = if json_ptr.is_null() {
            "{\"imports\":[]}".to_string()
        } else {
            unsafe { CStr::from_ptr(json_ptr) }.to_string_lossy().into_owned()
        };
        let _ = sender.send(json);
    }

    pub async fn list() -> Result<SharedImportResult, String> {
        let (tx, rx) = oneshot::channel::<String>();
        let context = Box::into_raw(Box::new(tx)) as *mut c_void;
        unsafe { teledrive_ios_list_shared_imports(on_imports, context); }
        let json = rx.await.map_err(|_| "iOS shared-import bridge closed unexpectedly".to_string())?;
        serde_json::from_str(&json).map_err(|e| format!("Could not read shared-import list: {e}"))
    }

    pub fn ack(manifest: &str) -> Result<(), String> {
        let name = CString::new(manifest).map_err(|_| "Invalid manifest name".to_string())?;
        unsafe { teledrive_ios_ack_shared_import(name.as_ptr()); }
        Ok(())
    }
}

#[tauri::command]
pub async fn ios_list_shared_imports() -> Result<SharedImportResult, String> {
    #[cfg(target_os = "ios")]
    { native::list().await }
    #[cfg(not(target_os = "ios"))]
    { Ok(SharedImportResult { imports: Vec::new(), error: None }) }
}

#[tauri::command]
pub fn ios_ack_shared_import(manifest: String) -> Result<(), String> {
    #[cfg(target_os = "ios")]
    { native::ack(&manifest) }
    #[cfg(not(target_os = "ios"))]
    { let _ = manifest; Ok(()) }
}
