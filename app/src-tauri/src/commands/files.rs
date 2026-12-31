//! Files beside the notes: attachments, exports and the backup.
use std::{
    env,
    path::{Path, PathBuf},
    sync::mpsc,
};

use blobnot_core::{
    attachments::{decode_name, is_named_in},
    error::Error,
    text::clean_title,
    vault::{Shelf, Vault},
};
use serde::Serialize;
use tauri::{
    AppHandle, Manager, WebviewWindow,
    async_runtime::spawn_blocking,
    ipc::{Channel, InvokeBody, Request},
};
use tauri_plugin_opener::OpenerExt;

use super::{Answer, once_unlocked, with_vault};
use crate::{export, session::attachments, words::Problem};

/// Where exports and backups go; the checks have a place of their own.
fn downloads(app: &AppHandle) -> Answer<PathBuf> {
    if let Some(dir) = env::var_os("BLOBNOT_DOWNLOADS") {
        return Ok(dir.into());
    }
    app.path().download_dir().map_err(Problem::other)
}

#[derive(Serialize)]
pub struct Attached {
    /// The names given to the files that were taken in.
    names: Vec<String>,
    /// Why the rest was not.
    error: Option<Problem>,
}

#[tauri::command]
pub async fn attach_files(app: AppHandle, paths: Vec<PathBuf>) -> Answer<Attached> {
    with_vault(app, move |vault| {
        let files = attachments(vault);
        let mut names = Vec::new();
        for path in &paths {
            match files.add(path) {
                Ok(name) => names.push(name),
                Err(error) => return Ok(Attached { names, error: Some(error.into()) }),
            }
        }
        Ok(Attached { names, error: None })
    })
    .await
}

/// Keeps a picture from the clipboard; the request is its bytes.
#[tauri::command]
pub async fn attach_picture(app: AppHandle, request: Request<'_>) -> Answer<String> {
    let InvokeBody::Raw(bytes) = request.body() else {
        return Err(Problem::other("no picture"));
    };
    let bytes = bytes.clone();
    let kind = request.headers().get("x-kind").and_then(|v| v.to_str().ok()).unwrap_or_default();
    let end = match kind {
        "image/jpeg" => "jpg",
        "image/gif" => "gif",
        "image/webp" => "webp",
        _ => "png",
    };
    let name = format!("screenshot-{}.{end}", chrono::Local::now().timestamp_millis());
    with_vault(app, move |vault| attachments(vault).add_bytes(&name, &bytes)).await
}

/// Sizes of attachments, null for those whose file is not there.
#[tauri::command]
pub async fn attachment_sizes(app: AppHandle, names: Vec<String>) -> Answer<Vec<Option<u64>>> {
    with_vault(app, move |vault| {
        let files = attachments(vault);
        Ok(names.iter().map(|name| files.size(name)).collect())
    })
    .await
}

/// Opens an attachment in the program the system has for it.
#[tauri::command]
pub async fn open_attachment(app: AppHandle, name: String) -> Answer<()> {
    let path = with_vault(app.clone(), move |vault| {
        let files = attachments(vault);
        let path = files.path(&name)?;
        if files.size(&name).is_some() { Ok(path) } else { Err(Error::Unreachable(name)) }
    })
    .await?;
    app.opener().open_path(path.to_string_lossy(), None::<&str>).map_err(Problem::other)
}

/// Copies an attachment to the place chosen in the system's dialog.
#[tauri::command]
pub async fn save_attachment(app: AppHandle, name: String, to: PathBuf) -> Answer<()> {
    with_vault(app, move |vault| attachments(vault).copy_out(&name, &to)).await
}

fn is_used(vault: &Vault, name: &str) -> Result<bool, Error> {
    let shelves = [vault.notes(), vault.load_shelf(Shelf::Archive)?, vault.load_shelf(Shelf::Trash)?];
    Ok(shelves.iter().flatten().any(|note| is_named_in(&note.body, name)))
}

/// Deletes the file of an attachment, unless some note still names it, one in
/// the archive or the trash too. Gives whether it was deleted.
#[tauri::command]
pub async fn delete_attachment(app: AppHandle, name: String) -> Answer<bool> {
    with_vault(app, move |vault| {
        let is_free = !is_used(vault, &name)?;
        if is_free {
            attachments(vault).delete(&name)?;
        }
        Ok(is_free)
    })
    .await
}

/// Packs the vault into the downloads folder. The window goes on meanwhile and
/// is told how much is done, in percent.
#[tauri::command]
pub async fn back_up(app: AppHandle, on_progress: Channel<u8>) -> Answer<PathBuf> {
    let to = downloads(&app)?;
    once_unlocked(app, move |session| {
        let mut told = None;
        session.back_up(&to, |done| {
            let percent = (done * 100.0) as u8;
            if told != Some(percent) {
                told = Some(percent);
                // The archive is made all the same if no one listens.
                let _ = on_progress.send(percent);
            }
        })
    })
    .await
}

async fn title_of(app: AppHandle, path: String) -> Answer<String> {
    with_vault(app, move |vault| vault.note(&path).map(|note| note.title.clone()).ok_or(Error::NoNote(path))).await
}

/// Writes the note at `path`, drawn by the page as `body`, as one web page.
#[tauri::command]
pub async fn export_html(app: AppHandle, path: String, body: String) -> Answer<PathBuf> {
    let to = downloads(&app)?;
    let title = title_of(app.clone(), path).await?;
    let work = move || {
        let page = export::html_page(&title, &body, |address| picture(&app, address));
        export::write(&to, &format!("{title}.html"), page.as_bytes())
    };
    Ok(spawn_blocking(work).await.map_err(Problem::other)??)
}

/// Puts the pictures of `body`, drawn by the page, into it.
#[tauri::command]
pub async fn with_pictures(app: AppHandle, body: String) -> Answer<String> {
    let work = move || export::with_pictures(&body, |address| picture(&app, address));
    spawn_blocking(work).await.map_err(Problem::other)
}

/// Writes what the page has made to the downloads; the request is its bytes.
#[tauri::command]
pub async fn save_export(app: AppHandle, request: Request<'_>) -> Answer<PathBuf> {
    let (InvokeBody::Raw(bytes), Some(name)) = (request.body(), request.headers().get("x-name")) else {
        return Err(Problem::other("no file"));
    };
    let (bytes, name) = (bytes.clone(), clean_title(&decode_name(name.to_str().unwrap_or_default())));
    let to = downloads(&app)?;
    with_vault(app, move |_| export::write(&to, &name, &bytes)).await
}

/// The bytes behind the address of a picture in a note.
fn picture(app: &AppHandle, address: &str) -> Option<(&'static str, Vec<u8>)> {
    if address.starts_with('/') {
        return export::sticker(app, address);
    }
    export::attached_picture(app, address.rsplit('/').next()?)
}

/// Prints what the page has laid out for paper into a PDF file.
#[tauri::command]
pub async fn export_pdf(app: AppHandle, window: WebviewWindow, path: String) -> Answer<PathBuf> {
    let to = downloads(&app)?;
    let title = title_of(app, path).await?;
    let (part, _) = blobnot_core::safe_file::create_free(&to, &format!("{title}.pdf.part"))?;
    let (done, printed) = mpsc::channel();
    let target = part.clone();
    window.with_webview(move |webview| export::print(&webview, &target, done)).map_err(Problem::other)?;
    let wait = move || printed.recv().unwrap_or_else(|_| Err("the window went away".to_string()));
    let result = spawn_blocking(wait).await.map_err(Problem::other)?;
    let finished = result.map_err(Problem::other).and_then(|()| finish(&part, &to, &format!("{title}.pdf")));
    if finished.is_err() {
        let _ = std::fs::remove_file(&part);
    }
    finished
}

fn finish(part: &Path, to: &Path, name: &str) -> Answer<PathBuf> {
    let path = blobnot_core::safe_file::free_path(to, name);
    std::fs::rename(part, &path).map_err(Problem::other)?;
    Ok(path)
}

/// The note and those it links to as one text, to paste into a chat with an
/// AI. Secret notes stay out.
#[tauri::command]
pub async fn note_context(app: AppHandle, path: String) -> Answer<String> {
    with_vault(app, move |vault| {
        let note = vault.note(&path).ok_or(Error::NoNote(path))?;
        let notes = vault.notes();
        let mut text = format!("# {}\n\n{}\n", note.title, note.body);
        for key in note.links().iter().map(|link| link.to_lowercase()) {
            let linked = notes.iter().find(|n| n.title_lower() == key && n.path != note.path);
            if let Some(n) = linked.filter(|n| !vault.files().secret.has(&n.title)) {
                text += &format!("\n---\n# {} (linked)\n\n{}\n", n.title, n.body);
            }
        }
        Ok(text)
    })
    .await
}
