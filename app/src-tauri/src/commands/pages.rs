//! What the pages of a phone ask for beside the rest. A cloud folder answers
//! slowly: the page shows what is known and has the files looked at meanwhile.
use blobnot_core::{error::Error, moment::Moment};
use tauri::AppHandle;

use super::{Answer, change, with_session, with_vault};
use crate::{
    session,
    view::{self, Card, Opened, Screen},
};

/// Shows a note as it was read last; [`catch_up`] then looks into its file.
#[tauri::command]
pub async fn show_note(app: AppHandle, path: String) -> Answer<Opened> {
    with_vault(app, move |vault| vault.show(&path).map(|()| view::opened(vault))).await
}

#[tauri::command]
pub async fn catch_up(app: AppHandle, path: String) -> Answer<()> {
    with_vault(app, move |vault| vault.catch_up(&path, Moment::now())).await
}

/// Takes in a typed text without waiting for its file: `flush` writes it.
#[tauri::command]
pub async fn take_text(app: AppHandle, path: String, base: String, body: String) -> Answer<Card> {
    with_vault(app, move |vault| {
        let path = session::take_text(vault, &path, &base, &body)?;
        let note = vault.note(&path).ok_or(Error::NoNote(path))?;
        Ok(view::card(vault, &note))
    })
    .await
}

/// Reads the vault again. The page asks for the notes afterwards.
#[tauri::command]
pub async fn refresh(app: AppHandle) -> Answer<()> {
    with_vault(app, |vault| vault.reload()).await
}

/// The program goes out of sight and may never come back.
#[tauri::command]
pub async fn rest(app: AppHandle) -> Answer<()> {
    with_vault(app, |vault| vault.flush().and(vault.save_copy())).await
}

/// Nothing is made of an empty page.
#[tauri::command]
pub async fn quick_note(app: AppHandle, title: String, text: String, folder: String) -> Answer<Screen> {
    change(app, move |vault| vault.quick_note(&title, &text, &folder)).await
}

/// How the list of notes looked in 2.x; the page goes on with that.
#[tauri::command]
pub async fn looks_of_2x(app: AppHandle) -> Answer<Option<serde_json::Value>> {
    with_session(app, |session| Ok(session.looks_of_2x())).await
}

/// Paths of the notes with `query` in the title or the text.
#[tauri::command]
pub async fn matching(app: AppHandle, query: String) -> Answer<Vec<String>> {
    with_vault(app, move |vault| {
        let wanted = query.trim().to_lowercase();
        let notes = vault.notes().into_iter();
        let found = notes.filter(|n| n.title_lower().contains(&wanted) || n.body.to_lowercase().contains(&wanted));
        Ok(found.map(|n| n.path.clone()).collect())
    })
    .await
}
