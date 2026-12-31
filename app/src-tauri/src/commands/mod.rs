//! What the page can ask for. Everything touches files, so nothing here runs
//! on the window's thread.
pub mod boards;
pub mod files;
pub mod pages;
pub mod views;

use blobnot_core::{
    error::Error,
    moment::Moment,
    search,
    text::clean_title,
    vault::{Shelf, Vault},
};
use serde::Serialize;
use tauri::{AppHandle, Manager, async_runtime::spawn_blocking};

use crate::{
    session::{self, Session},
    view::{self, Card, Found, Opened, Screen},
    words::Problem,
};

const MAX_FOUND: usize = 60;

pub(crate) type Answer<T> = Result<T, Problem>;

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Start {
    is_locked: bool,
    has_password: bool,
    /// There is a vault to open; its folder may be away for now.
    has_vault: bool,
    needs_backup: bool,
    vault: Option<String>,
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Text {
    is_secret: bool,
    body: String,
}

/// The typed text is in the vault; with an `error` it is not in its file yet.
#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Saved {
    card: Card,
    error: Option<Problem>,
    /// A text from elsewhere was kept as a note: the next [`Screen`] has it.
    has_conflicts: bool,
}

pub(crate) async fn with_session<T: Send + 'static>(
    app: AppHandle,
    work: impl FnOnce(&Session) -> Result<T, Error> + Send + 'static,
) -> Answer<T> {
    let work = move || work(&app.state::<Session>()).map_err(Problem::from);
    spawn_blocking(work).await.map_err(Problem::other)?
}

/// Refused until the password was given.
pub(crate) async fn with_vault<T: Send + 'static>(
    app: AppHandle,
    work: impl FnOnce(&Vault) -> Result<T, Error> + Send + 'static,
) -> Answer<T> {
    let work = move |session: &Session| {
        let Some(vault) = session.vault()? else { return Ok(None) };
        let result = work(&vault);
        session.save_tabs(&vault);
        result.map(Some)
    };
    with_session(app, work).await?.ok_or_else(|| Problem::new("Enter the password first"))
}

/// Refused until the password was given; the vault need not be open.
pub(crate) async fn once_unlocked<T: Send + 'static>(
    app: AppHandle,
    work: impl FnOnce(&Session) -> Result<T, Error> + Send + 'static,
) -> Answer<T> {
    let work = |session: &Session| if session.is_locked()? { Ok(None) } else { work(session).map(Some) };
    with_session(app, work).await?.ok_or_else(|| Problem::new("Enter the password first"))
}

/// Does `work` and gives the window as it is afterwards.
async fn change<T>(app: AppHandle, work: impl FnOnce(&Vault) -> Result<T, Error> + Send + 'static) -> Answer<Screen> {
    with_vault(app, |vault| work(vault).map(|_| view::screen(vault))).await
}

#[tauri::command]
pub async fn start(app: AppHandle) -> Answer<Start> {
    with_session(app, |session| {
        let is_locked = session.is_locked()?;
        Ok(Start {
            is_locked,
            has_password: session.has_password()?,
            has_vault: session.has_vault()?,
            // Asked again after the password. A phone makes no backups yet.
            needs_backup: cfg!(desktop) && !is_locked && session.needs_backup()?,
            vault: session.vault_id()?,
        })
    })
    .await
}

#[tauri::command]
pub async fn unlock(app: AppHandle, password: String) -> Answer<bool> {
    with_session(app, move |session| session.unlock(&password)).await
}

#[tauri::command]
pub async fn set_password(app: AppHandle, current: String, new: String) -> Answer<bool> {
    with_session(app, move |session| session.set_password(&current, &new)).await
}

#[tauri::command]
pub async fn open_vault(app: AppHandle) -> Answer<Screen> {
    change(app, |_| Ok(())).await
}

/// Goes on with a folder the user chose.
#[tauri::command]
pub async fn use_folder(app: AppHandle, id: String) -> Answer<()> {
    once_unlocked(app, move |session| session.use_vault(&id)).await
}

#[tauri::command]
pub async fn reload(app: AppHandle) -> Answer<Screen> {
    change(app, |vault| vault.reload()).await
}

/// The text of a secret note only comes when `reveal` asks for it.
#[tauri::command]
pub async fn read_note(app: AppHandle, path: String, reveal: bool) -> Answer<Text> {
    with_vault(app, move |vault| {
        let note = vault.note(&path).ok_or(Error::NoNote(path))?;
        let is_secret = vault.files().secret.has(&note.title);
        let body = if is_secret && !reveal { String::new() } else { note.body.clone() };
        Ok(Text { is_secret, body })
    })
    .await
}

#[tauri::command]
pub async fn select_note(app: AppHandle, path: String) -> Answer<Opened> {
    with_vault(app, move |vault| vault.select(&path, Moment::now()).map(|()| view::opened(vault))).await
}

#[tauri::command]
pub async fn close_tab(app: AppHandle, path: String) -> Answer<Opened> {
    with_vault(app, move |vault| {
        vault.close_tab(&path);
        Ok(view::opened(vault))
    })
    .await
}

#[tauri::command]
pub async fn save_note(app: AppHandle, path: String, base: String, body: String) -> Answer<Saved> {
    with_vault(app, move |vault| {
        let path = session::save_note(vault, &path, &base, &body)?;
        let note = vault.note(&path).ok_or(Error::NoNote(path))?;
        let error = vault.save_error().as_ref().map(Problem::from);
        Ok(Saved { card: view::card(vault, &note), error, has_conflicts: vault.has_conflicts() })
    })
    .await
}

/// Tries again to write what could not be saved; tells whether that made
/// conflict copies, as [`Saved`] does.
#[tauri::command]
pub async fn flush(app: AppHandle) -> Answer<bool> {
    with_vault(app, |vault| vault.flush().map(|()| vault.has_conflicts())).await
}

#[tauri::command]
pub async fn search(app: AppHandle, query: String) -> Answer<Vec<Found>> {
    with_vault(app, move |vault| {
        let hits = search::search(&vault.notes(), &query, MAX_FOUND);
        Ok(hits.into_iter().map(|hit| view::found(vault, hit)).collect())
    })
    .await
}

#[tauri::command]
pub async fn create_note(app: AppHandle, title: String, folder: String, body: Option<String>) -> Answer<Screen> {
    change(app, move |vault| vault.create_note(&title, &folder, body.as_deref())).await
}

#[tauri::command]
pub async fn rename_note(app: AppHandle, path: String, title: String) -> Answer<Screen> {
    boards::relocate(app, move |vault| {
        let renamed = vault.rename_note(&path, &title)?;
        Ok(renamed.map(|note| (path, note.path.clone())))
    })
    .await
}

#[tauri::command]
pub async fn move_note(app: AppHandle, path: String, folder: String) -> Answer<Screen> {
    boards::relocate(app, move |vault| {
        let moved = vault.move_note(&path, &folder)?;
        Ok(Some((path, moved.path.clone())))
    })
    .await
}

/// Puts the note in the trash; its title there undoes that.
#[tauri::command]
pub async fn delete_note(app: AppHandle, path: String) -> Answer<(String, Screen)> {
    with_vault(app, move |vault| {
        let title = vault.put_away(&path, Shelf::Trash)?;
        Ok((title, view::screen(vault)))
    })
    .await
}

#[tauri::command]
pub async fn undo_delete(app: AppHandle, title: String) -> Answer<Screen> {
    change(app, move |vault| vault.undo_delete(&title, Moment::now())).await
}

#[tauri::command]
pub async fn toggle_pin(app: AppHandle, title: String) -> Answer<Screen> {
    change(app, move |vault| vault.files().pinned.toggle(&title)).await
}

#[tauri::command]
pub async fn create_folder(app: AppHandle, name: String) -> Answer<Screen> {
    change(app, move |vault| vault.create_folder(&name)).await
}

#[tauri::command]
pub async fn rename_folder(app: AppHandle, name: String, wanted: String) -> Answer<Screen> {
    boards::relocate(app, move |vault| {
        let is_renamed = vault.rename_folder(&name, &wanted)?;
        // As a folder can have it.
        Ok(is_renamed.then(|| (name, clean_title(&wanted))))
    })
    .await
}

#[tauri::command]
pub async fn delete_folder(app: AppHandle, name: String) -> Answer<Screen> {
    change(app, move |vault| vault.delete_folder(&name)).await
}
