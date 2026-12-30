//! What the page can ask for. Everything touches files, so nothing here runs
//! on the window's thread.
use std::{env, path::Path};

use blobnot_core::{
    error::Error,
    home::Tabs,
    moment::Moment,
    search,
    vault::{Shelf, Vault},
};
use serde::Serialize;
use tauri::{AppHandle, Manager, async_runtime::spawn_blocking};

use crate::{
    session::{self, Session},
    view::{self, Card, Found, Screen},
    words,
};

const MAX_FOUND: usize = 60;

type Answer<T> = Result<T, String>;

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Start {
    is_locked: bool,
    has_password: bool,
    has_copy: bool,
    /// The vault to offer for the copy.
    suggested: Option<String>,
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Text {
    is_secret: bool,
    body: String,
}

/// The typed text is in the vault; with an `error` it is not in its file yet.
#[derive(Serialize)]
pub struct Saved {
    card: Card,
    error: Option<String>,
}

async fn with_session<T: Send + 'static>(
    app: AppHandle,
    work: impl FnOnce(&Session) -> Result<T, Error> + Send + 'static,
) -> Answer<T> {
    let work = move || work(&app.state::<Session>()).map_err(|e| words::error(&e));
    spawn_blocking(work).await.map_err(|e| e.to_string())?
}

/// Refused until the password was given.
async fn with_vault<T: Send + 'static>(
    app: AppHandle,
    work: impl FnOnce(&Vault) -> Result<T, Error> + Send + 'static,
) -> Answer<T> {
    let work = move |session: &Session| {
        let Some(vault) = session.vault()? else { return Ok(None) };
        let result = work(&vault);
        session.save_tabs(&vault);
        result.map(Some)
    };
    with_session(app, work).await?.ok_or_else(|| "Сначала введите пароль".to_string())
}

/// Does `work` and gives the window as it is afterwards.
async fn change<T>(app: AppHandle, work: impl FnOnce(&Vault) -> Result<T, Error> + Send + 'static) -> Answer<Screen> {
    with_vault(app, |vault| work(vault).map(|_| view::screen(vault))).await
}

#[tauri::command]
pub async fn start(app: AppHandle) -> Answer<Start> {
    with_session(app, |session| {
        Ok(Start {
            is_locked: session.is_locked()?,
            has_password: session.has_password()?,
            has_copy: session.has_copy(),
            suggested: env::home_dir().and_then(|dir| Session::last_vault_of_2x(&dir)),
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

#[tauri::command]
pub async fn copy_vault(app: AppHandle, from: String) -> Answer<Option<usize>> {
    with_session(
        app,
        move |session| {
            if session.is_locked()? { Ok(None) } else { session.copy_vault(Path::new(&from)).map(Some) }
        },
    )
    .await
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
pub async fn select_note(app: AppHandle, path: String) -> Answer<Tabs> {
    with_vault(app, move |vault| vault.select(&path, Moment::now()).map(|()| vault.tabs())).await
}

#[tauri::command]
pub async fn close_tab(app: AppHandle, path: String) -> Answer<Tabs> {
    with_vault(app, move |vault| {
        vault.close_tab(&path);
        Ok(vault.tabs())
    })
    .await
}

#[tauri::command]
pub async fn save_note(app: AppHandle, path: String, base: String, body: String) -> Answer<Saved> {
    with_vault(app, move |vault| {
        let path = session::save_note(vault, &path, &base, &body)?;
        let note = vault.note(&path).ok_or(Error::NoNote(path))?;
        Ok(Saved { card: view::card(vault, &note), error: vault.save_error().as_ref().map(words::error) })
    })
    .await
}

/// Tries again to write what could not be saved.
#[tauri::command]
pub async fn flush(app: AppHandle) -> Answer<()> {
    with_vault(app, |vault| vault.flush()).await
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
pub async fn create_note(app: AppHandle, title: String, folder: String) -> Answer<Screen> {
    change(app, move |vault| vault.create_note(&title, &folder, None)).await
}

#[tauri::command]
pub async fn rename_note(app: AppHandle, path: String, title: String) -> Answer<Screen> {
    change(app, move |vault| vault.rename_note(&path, &title)).await
}

#[tauri::command]
pub async fn move_note(app: AppHandle, path: String, folder: String) -> Answer<Screen> {
    change(app, move |vault| vault.move_note(&path, &folder)).await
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
    change(app, move |vault| vault.rename_folder(&name, &wanted)).await
}

#[tauri::command]
pub async fn delete_folder(app: AppHandle, name: String) -> Answer<Screen> {
    change(app, move |vault| vault.delete_folder(&name)).await
}
