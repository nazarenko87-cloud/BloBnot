//! Settings, hot tasks, reminders, fields and the shelves.
use blobnot_core::{
    error::Error,
    moment::Moment,
    settings::Settings,
    vault::{Due, Shelf, Vault},
};
use serde::{Deserialize, Serialize};
use serde_json::Value;
use tauri::AppHandle;

use super::{Answer, change, with_vault};
use crate::view::{self, Hot, Screen, Task};

fn moment(text: &str) -> Result<Moment, Error> {
    Moment::parse(text).ok_or_else(|| Error::BadName(text.to_string()))
}

/// Changes one setting; others may have been changed on another PC meanwhile.
#[tauri::command]
pub async fn change_setting(app: AppHandle, key: String, value: Value) -> Answer<Screen> {
    change(app, move |vault| {
        let with_value = |settings: &Settings| {
            let mut json = serde_json::to_value(settings).ok()?;
            let old = json.get_mut(&key)?;
            // The page sends 100 % as 1, not as 1.0.
            *old = if old.is_f64() { value.as_f64()?.into() } else { value.clone() };
            let changed = Settings::from_json(&json);
            // A value that is not one of this setting would reset them all.
            (serde_json::to_value(&changed).ok()? == json).then_some(changed)
        };
        let changed = with_value(&vault.files().settings()).ok_or_else(|| Error::BadName(key.clone()))?;
        vault.files().change_settings(|settings| *settings = changed)
    })
    .await
}

async fn change_hot(app: AppHandle, work: impl FnOnce(&Vault) -> Result<(), Error> + Send + 'static) -> Answer<Hot> {
    with_vault(app, |vault| work(vault).map(|()| view::hot(vault))).await
}

#[tauri::command]
pub async fn add_task(app: AppHandle, text: String) -> Answer<Hot> {
    change_hot(app, move |vault| vault.add_hot(&text)).await
}

#[tauri::command]
pub async fn edit_task(app: AppHandle, id: u64, text: String) -> Answer<Hot> {
    change_hot(app, move |vault| vault.edit_hot(id, &text)).await
}

#[tauri::command]
pub async fn complete_task(app: AppHandle, id: u64) -> Answer<Hot> {
    change_hot(app, move |vault| vault.complete_hot(id)).await
}

#[tauri::command]
pub async fn reopen_task(app: AppHandle, id: u64) -> Answer<Hot> {
    change_hot(app, move |vault| vault.reopen_hot(id)).await
}

#[tauri::command]
pub async fn delete_task(app: AppHandle, id: u64) -> Answer<Hot> {
    change_hot(app, move |vault| vault.delete_hot(id)).await
}

#[tauri::command]
pub async fn task_archive(app: AppHandle) -> Answer<Vec<Task>> {
    with_vault(app, |vault| Ok(vault.load_hot_archive()?.into_iter().map(view::task).collect())).await
}

/// The first reminder whose time has come. It stays due until `settle`.
#[tauri::command]
pub async fn due(app: AppHandle) -> Answer<Option<Due>> {
    with_vault(app, |vault| Ok(vault.check_due(Moment::now()))).await
}

/// Takes a due reminder off, or puts it off `until` a later time.
#[tauri::command]
pub async fn settle(app: AppHandle, due: Due, until: Option<String>) -> Answer<Screen> {
    change(app, move |vault| {
        let until = until.as_deref().map(moment).transpose()?;
        vault.settle(&due, Moment::now(), until)
    })
    .await
}

#[tauri::command]
pub async fn set_reminder(app: AppHandle, title: String, when: Option<String>) -> Answer<Screen> {
    change(app, move |vault| vault.set_reminder(&title, when.as_deref().map(moment).transpose()?)).await
}

#[tauri::command]
pub async fn add_event(app: AppHandle, title: String, when: String) -> Answer<Screen> {
    change(app, move |vault| vault.add_event(&title, moment(&when)?)).await
}

#[tauri::command]
pub async fn delete_event(app: AppHandle, id: String) -> Answer<Screen> {
    change(app, move |vault| vault.delete_event(&id)).await
}

#[tauri::command]
pub async fn set_field(app: AppHandle, path: String, key: String, value: String) -> Answer<Screen> {
    change(app, move |vault| vault.set_property(&path, &key, &value)).await
}

#[tauri::command]
pub async fn toggle_secret(app: AppHandle, title: String) -> Answer<Screen> {
    change(app, move |vault| vault.toggle_secret(&title)).await
}

#[tauri::command]
pub async fn set_glyph(app: AppHandle, title: String, glyph: Option<String>) -> Answer<Screen> {
    change(app, move |vault| {
        vault.files().note_glyphs.set(&title, glyph);
        vault.files().note_glyphs.sync()
    })
    .await
}

#[tauri::command]
pub async fn set_folder_colour(app: AppHandle, name: String, colour: Option<i64>) -> Answer<Screen> {
    change(app, move |vault| {
        vault.files().folder_colours.set(&name, colour);
        vault.files().folder_colours.sync()
    })
    .await
}

#[tauri::command]
pub async fn move_folder(app: AppHandle, from: usize, to: usize) -> Answer<Screen> {
    change(app, move |vault| vault.reorder_folders(from, to)).await
}

#[derive(Clone, Copy, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum ShelfName {
    Archive,
    Trash,
}

impl From<ShelfName> for Shelf {
    fn from(name: ShelfName) -> Self {
        match name {
            ShelfName::Archive => Shelf::Archive,
            ShelfName::Trash => Shelf::Trash,
        }
    }
}

#[derive(Serialize)]
pub struct Shelved {
    path: String,
    title: String,
    modified: i64,
}

#[tauri::command]
pub async fn archive_note(app: AppHandle, path: String) -> Answer<Screen> {
    change(app, move |vault| vault.put_away(&path, Shelf::Archive)).await
}

/// Notes put away, the last changed first.
#[tauri::command]
pub async fn load_shelf(app: AppHandle, shelf: ShelfName) -> Answer<Vec<Shelved>> {
    with_vault(app, move |vault| {
        let mut notes = vault.load_shelf(shelf.into())?;
        notes.sort_by_key(|note| std::cmp::Reverse(note.modified));
        let shelved = |n: &blobnot_core::note::Note| Shelved {
            path: n.path.clone(),
            title: n.title.clone(),
            modified: n.modified,
        };
        Ok(notes.iter().map(|note| shelved(note)).collect())
    })
    .await
}

#[tauri::command]
pub async fn restore_note(app: AppHandle, shelf: ShelfName, path: String) -> Answer<Screen> {
    change(app, move |vault| {
        let notes = vault.load_shelf(shelf.into())?;
        let note = notes.iter().find(|note| note.path == path).ok_or(Error::NoNote(path))?;
        vault.restore(note, shelf.into())
    })
    .await
}

/// Deletes these notes of a shelf for good, and no others that came since.
#[tauri::command]
pub async fn delete_forever(app: AppHandle, shelf: ShelfName, paths: Vec<String>) -> Answer<()> {
    with_vault(app, move |vault| {
        let notes = vault.load_shelf(shelf.into())?;
        notes.iter().filter(|note| paths.contains(&note.path)).try_for_each(|note| vault.delete_forever(note))
    })
    .await
}

/// Makes a note of the template called `template`.
#[tauri::command]
pub async fn use_template(app: AppHandle, template: String, title: String, folder: String) -> Answer<Screen> {
    change(app, move |vault| {
        let templates = vault.load_templates()?;
        let template = templates.iter().find(|t| t.title == template).ok_or(Error::NoNote(template))?;
        vault.create_from(template, &title, &folder)
    })
    .await
}

#[tauri::command]
pub async fn templates(app: AppHandle) -> Answer<Vec<String>> {
    with_vault(app, |vault| Ok(vault.load_templates()?.iter().map(|n| n.title.clone()).collect())).await
}
