//! What the page is told about the vault.
use blobnot_core::{home::Tabs, note::Note, search::Hit, settings::Settings, snippet::card_text, vault::Vault};
use serde::Serialize;

use crate::words;

/// A note in the list. The text of a secret one is left out.
#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Card {
    pub path: String,
    pub title: String,
    pub folder: String,
    pub modified: i64,
    pub size: usize,
    pub text: String,
    pub is_secret: bool,
    pub is_pinned: bool,
}

#[derive(Debug, Serialize)]
pub struct Folder {
    pub name: String,
    pub colour: Option<i64>,
}

#[derive(Debug, Serialize)]
pub struct Conflict {
    pub title: String,
    pub copy: String,
}

/// Everything the window shows, except the text of the open note.
#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Screen {
    pub notes: Vec<Card>,
    pub folders: Vec<Folder>,
    pub tabs: Tabs,
    pub settings: Settings,
    /// Files that could not be read.
    pub skipped: Vec<String>,
    /// Texts changed elsewhere at the same time, each kept as a note.
    pub conflicts: Vec<Conflict>,
    pub save_error: Option<String>,
}

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Found {
    pub path: String,
    pub title: String,
    pub folder: String,
    pub modified: i64,
    pub is_secret: bool,
    /// The line around what was found: before, the words, after.
    pub excerpt: Option<[String; 3]>,
}

pub fn card(vault: &Vault, note: &Note) -> Card {
    let is_secret = vault.files().secret.has(&note.title);
    Card {
        path: note.path.clone(),
        title: note.title.clone(),
        folder: note.folder().to_string(),
        modified: note.modified,
        size: note.body.len(),
        text: if is_secret { String::new() } else { card_text(note) },
        is_secret,
        is_pinned: vault.files().pinned.has(&note.title),
    }
}

pub fn screen(vault: &Vault) -> Screen {
    let colours = vault.files().folder_colours.all();
    let folder = |name: String| Folder { colour: colours.get(&name).copied(), name };
    let conflict = |c: blobnot_core::vault::Conflict| Conflict { title: c.title, copy: c.copy };
    Screen {
        notes: vault.notes().iter().map(|note| card(vault, note)).collect(),
        folders: vault.folders().into_iter().map(folder).collect(),
        tabs: vault.tabs(),
        settings: vault.files().settings(),
        skipped: vault.skipped(),
        conflicts: vault.take_conflicts().into_iter().map(conflict).collect(),
        save_error: vault.save_error().as_ref().map(words::error),
    }
}

pub fn found(vault: &Vault, hit: Hit) -> Found {
    let is_secret = vault.files().secret.has(&hit.note.title);
    let excerpt = hit.excerpt.filter(|_| !is_secret);
    Found {
        path: hit.note.path.clone(),
        title: hit.note.title.clone(),
        folder: hit.note.folder().to_string(),
        modified: hit.note.modified,
        is_secret,
        excerpt: excerpt.map(|e| [e.before, e.found, e.after]),
    }
}
