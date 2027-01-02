//! The phone: the folder of notes the user picked, reached through
//! `PhonePlugin.kt`, and the few things only Android can do.
use std::{collections::HashMap, path::PathBuf};

use base64::prelude::*;
use blobnot_core::{
    error::{Error, Result},
    home::Home,
    saf::{Level, Saf, SafEntry, SafFiles, walk},
    safe_file::decode,
    vault::Vault,
};
use serde::{Deserialize, Serialize, de::DeserializeOwned};
use serde_json::{Value, json};
use tauri::{
    AppHandle, Emitter, Manager, Wry,
    async_runtime::spawn_blocking,
    plugin::{Builder, PluginHandle, TauriPlugin},
};

use crate::{
    commands::{Answer, with_session, with_vault},
    export,
    session::{Place, Session},
    words::Problem,
};

#[derive(Clone)]
struct Android(PluginHandle<Wry>);

#[derive(Deserialize)]
struct Said<T> {
    value: T,
}

impl Android {
    /// Waits for the answer: not to be called on the window's thread.
    fn ask<T: DeserializeOwned>(&self, command: &str, args: Value) -> std::result::Result<T, String> {
        self.0.run_mobile_plugin::<Said<T>>(command, args).map(|said| said.value).map_err(|e| e.to_string())
    }
}

pub fn plugin() -> TauriPlugin<Wry> {
    Builder::new("phone")
        .setup(|app, api| {
            let android = Android(api.register_android_plugin("dev.bloknot.blobnot", "PhonePlugin")?);
            // Where 2.x on the phone keeps its settings, its password and the
            // small files of its vaults: this version goes on with them.
            let home = app.path().app_data_dir()?.join("files");
            let picked = Picked {
                app: app.clone(),
                android: android.clone(),
                copy: app.path().app_cache_dir()?.join("notes.json"),
            };
            app.manage(android);
            app.manage(Session::with(home, Box::new(picked)));
            Ok(())
        })
        .build()
}

/// The vault is a folder the user picked in the system's window.
struct Picked {
    app: AppHandle,
    android: Android,
    copy: PathBuf,
}

impl Place for Picked {
    fn has_vault(&self, home: &Home) -> Result<bool> {
        let folder = |id| PickedFolder { android: self.android.clone(), tree: id };
        Ok(home.vault()?.map(folder).is_some_and(|folder| folder.has_permission()))
    }

    fn open(&self, home: &Home) -> Result<Vault> {
        let id = home.vault()?.ok_or_else(|| Error::Unreachable(String::new()))?;
        let folder = PickedFolder { android: self.android.clone(), tree: id.clone() };
        let app = self.app.clone();
        // The notes are read all the same if no one listens.
        let notes = Saf::new(&id, folder).telling(move |progress| drop(app.emit("reading", progress)));
        Vault::open(Box::new(notes), &home.small_files_of(&id), Some(self.copy.clone()))
    }
}

/// What is in a file: its text, or its bytes when they are not UTF-8.
#[derive(Deserialize)]
#[serde(untagged)]
enum Content {
    Text(String),
    Bytes { base64: String },
}

struct PickedFolder {
    android: Android,
    tree: String,
}

impl PickedFolder {
    fn ask<T: DeserializeOwned>(&self, command: &str, path: &str, more: Value) -> Result<T> {
        let mut args = HashMap::from([("tree", json!(self.tree)), ("path", json!(path))]);
        args.extend(["uri", "text", "newPath"].into_iter().filter_map(|key| Some((key, more.get(key)?.clone()))));
        let failed = |cause| Error::Io { path: path.to_string(), cause };
        self.android.ask(command, json!(args)).map_err(failed)
    }
}

impl SafFiles for PickedFolder {
    fn has_permission(&self) -> bool {
        self.ask("hasAccess", "", json!({})).unwrap_or(false)
    }

    fn list_notes(&self, told: &dyn Fn(usize, usize)) -> Result<Vec<SafEntry>> {
        walk(|uri| self.ask::<Level>("listLevel", "", json!({ "uri": uri })), told)
    }

    fn list_folder(&self, folder: &str) -> Result<Vec<SafEntry>> {
        self.ask("listFolder", folder, json!({}))
    }

    fn list_dirs(&self) -> Result<Vec<String>> {
        self.ask("listDirs", "", json!({}))
    }

    fn read(&self, path: &str, uri: Option<&str>) -> Result<String> {
        match self.ask("readFile", path, json!({ "uri": uri }))? {
            Content::Text(text) => Ok(text),
            Content::Bytes { base64 } => {
                let bytes = BASE64_STANDARD.decode(base64);
                bytes.map(|b| decode(&b)).map_err(|e| Error::Io { path: path.to_string(), cause: e.to_string() })
            }
        }
    }

    fn has_text(&self, path: &str) -> Result<bool> {
        self.ask("hasText", path, json!({}))
    }

    fn last_modified(&self, path: &str) -> Result<i64> {
        self.ask("lastModified", path, json!({}))
    }

    fn write(&self, path: &str, text: &str) -> Result<()> {
        self.ask("writeFile", path, json!({ "text": text }))
    }

    fn delete(&self, path: &str) -> Result<()> {
        self.ask("deleteFile", path, json!({}))
    }

    fn rename(&self, path: &str, new_path: &str) -> Result<()> {
        self.ask("renameFile", path, json!({ "newPath": new_path }))
    }

    fn create_dir(&self, path: &str) -> Result<()> {
        self.ask("createDir", path, json!({}))
    }
}

/// Asks Android from a thread that may wait.
async fn ask<T: DeserializeOwned + Send + 'static>(app: AppHandle, command: &'static str, args: Value) -> Answer<T> {
    let work = move || app.state::<Android>().ask(command, args);
    spawn_blocking(work).await.map_err(Problem::other)?.map_err(Problem::other)
}

/// A folder the user picked, not used yet.
#[derive(Serialize)]
pub struct Offer {
    id: String,
    name: Option<String>,
    notes: usize,
}

/// Lets the user pick the folder of the notes; nothing is changed yet.
#[tauri::command]
pub async fn pick_folder(app: AppHandle) -> Answer<Option<Offer>> {
    let Some(id) = ask::<Option<String>>(app.clone(), "pickTree", json!({})).await? else { return Ok(None) };
    with_session(app.clone(), move |_| {
        let folder = PickedFolder { android: app.state::<Android>().inner().clone(), tree: id.clone() };
        let name = folder.ask("folderName", "", json!({})).unwrap_or_default();
        Ok(Some(Offer { id, name, notes: folder.list_notes(&|_, _| ())?.len() }))
    })
    .await
}

/// Whether this is the trial version, which stands beside 2.x.
#[tauri::command]
pub async fn is_trial(app: AppHandle) -> Answer<bool> {
    ask(app, "isTrial", json!({})).await
}

/// Writes the note at `path`, drawn by the page as `body`, as one web page into
/// a place the user chooses; false when they did not.
#[tauri::command]
pub async fn save_page(app: AppHandle, path: String, body: String) -> Answer<bool> {
    let title =
        with_vault(app.clone(), move |vault| vault.note(&path).map(|n| n.title.clone()).ok_or(Error::NoNote(path)))
            .await?;
    let sticker = |address: &str| export::sticker(&app, address);
    let args = json!({ "name": format!("{title}.html"), "text": export::html_page(&title, &body, sticker) });
    ask(app.clone(), "savePage", args).await
}

/// Opens the system's print window for what the page has laid out for paper.
#[tauri::command]
pub async fn print(app: AppHandle, name: String) -> Answer<()> {
    ask(app, "print", json!({ "name": name })).await
}

#[tauri::command]
pub async fn leave(app: AppHandle) -> Answer<()> {
    ask(app, "leave", json!({})).await
}

#[tauri::command]
pub async fn set_bars(app: AppHandle, colour: String, is_dark: bool) -> Answer<()> {
    ask(app, "setBars", json!({ "colour": colour, "isDark": is_dark })).await
}
