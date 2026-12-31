//! Boards of cards.
use std::path::Path;

use blobnot_core::{boards::Boards, error::Error, saf, vault::Vault};
use chrono::Local;
use tauri::AppHandle;

use super::{Answer, with_vault};
use crate::{
    view::{self, Screen},
    words::Problem,
};

async fn with_boards<T: Send + 'static>(
    app: AppHandle,
    work: impl FnOnce(&Boards) -> Result<T, Error> + Send + 'static,
) -> Answer<T> {
    with_vault(app, |vault| work(&Boards::new(Path::new(vault.id())))).await
}

/// `change` for work that gives a note or folder another path: it tells the
/// one before and the one now, and the cards on the boards follow.
pub(super) async fn relocate(
    app: AppHandle,
    work: impl FnOnce(&Vault) -> Result<Option<(String, String)>, Error> + Send + 'static,
) -> Answer<Screen> {
    with_vault(app, |vault| {
        let moved = work(vault)?;
        // On a phone there are no boards yet.
        let moved = moved.filter(|_| !saf::is_address(vault.id()));
        let boards = Boards::new(Path::new(vault.id()));
        let followed = moved.map_or(Ok(()), |(from, to)| boards.follow(&from, &to));
        // The note itself has moved: the window must show that whatever became of the boards.
        Ok(Screen { board_error: followed.as_ref().err().map(Problem::from), ..view::screen(vault) })
    })
    .await
}

#[tauri::command]
pub async fn list_boards(app: AppHandle) -> Answer<Vec<String>> {
    with_boards(app, Boards::list).await
}

#[tauri::command]
pub async fn read_board(app: AppHandle, name: String) -> Answer<String> {
    with_boards(app, move |boards| boards.read(&name)).await
}

/// Gives the name of the board that a text from elsewhere was kept in, if any.
#[tauri::command]
pub async fn save_board(app: AppHandle, name: String, base: String, text: String) -> Answer<Option<String>> {
    with_boards(app, move |boards| boards.save(&name, &base, &text, Local::now().naive_local())).await
}

#[tauri::command]
pub async fn create_board(app: AppHandle, name: String) -> Answer<String> {
    with_boards(app, move |boards| boards.create(&name)).await
}

#[tauri::command]
pub async fn rename_board(app: AppHandle, name: String, wanted: String) -> Answer<String> {
    with_boards(app, move |boards| boards.rename(&name, &wanted)).await
}

/// Puts the board in the trash; its name there undoes that.
#[tauri::command]
pub async fn trash_board(app: AppHandle, name: String) -> Answer<String> {
    with_boards(app, move |boards| boards.trash(&name)).await
}

#[tauri::command]
pub async fn restore_board(app: AppHandle, name: String) -> Answer<String> {
    with_boards(app, move |boards| boards.restore(&name)).await
}
