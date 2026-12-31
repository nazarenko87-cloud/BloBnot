//! What the page is told about the vault.
use blobnot_core::{
    home::Tabs, hot_tasks::HotTask, moment::Moment, note::Note, search::Hit, settings::Settings, snippet::card_text,
    vault::Vault,
};
use chrono::NaiveDateTime;
use indexmap::IndexMap;
use serde::Serialize;

use crate::words::Problem;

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
    pub glyph: Option<String>,
    pub words: usize,
    /// Ticked and all boxes of its checklists.
    pub checklist: Option<(usize, usize)>,
    pub tags: Vec<String>,
    /// Titles in `[[links]]`, in lower case.
    pub links: Vec<String>,
    /// Empty for a secret note.
    pub fields: IndexMap<String, String>,
    /// Times of the reminders on its lines.
    pub line_reminders: Vec<i64>,
}

/// A hot task; times as `2026-12-30T09:05:00`.
#[derive(Debug, Serialize)]
pub struct Task {
    pub id: u64,
    pub text: String,
    pub done: Option<NaiveDateTime>,
    pub created: Option<NaiveDateTime>,
}

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Hot {
    pub open: Vec<Task>,
    pub done: Vec<Task>,
    pub last_done: Option<u64>,
    pub error: Option<Problem>,
}

/// A reminder of its own, or one of the note called `title`.
#[derive(Debug, Serialize)]
pub struct Reminder {
    pub id: Option<String>,
    pub title: String,
    pub when: i64,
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

/// The tabs, and the notes opened last.
#[derive(Debug, Serialize)]
pub struct Opened {
    #[serde(flatten)]
    pub tabs: Tabs,
    /// Their paths, newest first.
    pub recent: Vec<String>,
}

/// Everything the window shows, except the text of the open note.
#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Screen {
    pub notes: Vec<Card>,
    pub folders: Vec<Folder>,
    pub tabs: Opened,
    pub settings: Settings,
    /// Files that could not be read.
    pub skipped: Vec<String>,
    /// Texts changed elsewhere at the same time, each kept as a note.
    pub conflicts: Vec<Conflict>,
    pub save_error: Option<Problem>,
    /// Why cards of a note that moved could not be pointed to its new place.
    pub board_error: Option<Problem>,
    pub hot: Hot,
    pub reminders: Vec<Reminder>,
    /// The notes are as they were seen last: their files are still to be read.
    pub is_from_copy: bool,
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
        glyph: vault.glyph_of(note),
        words: note.word_count(),
        checklist: note.checklist().filter(|_| !is_secret),
        tags: note.tags().to_vec(),
        links: note.links().iter().map(|link| link.to_lowercase()).collect(),
        fields: if is_secret { IndexMap::new() } else { note.properties().clone() },
        line_reminders: note.line_reminders().iter().map(millis).collect(),
    }
}

fn millis(when: &Moment) -> i64 {
    when.instant().timestamp_millis()
}

pub fn task(task: HotTask) -> Task {
    Task { id: task.id, text: task.text, done: task.done, created: task.created }
}

pub fn hot(vault: &Vault) -> Hot {
    Hot {
        open: vault.hot_open().into_iter().map(task).collect(),
        done: vault.hot_done().into_iter().map(task).collect(),
        last_done: vault.hot_last_done(),
        error: vault.hot_error().as_ref().map(Problem::from),
    }
}

fn reminders(vault: &Vault) -> Vec<Reminder> {
    let of_notes = vault.files().reminders.all().into_iter();
    let of_notes = of_notes.map(|(title, when)| Reminder { id: None, title, when: millis(&when) });
    let events = vault.files().events.all().into_values();
    let events = events.map(|e| Reminder { when: millis(&e.when), id: Some(e.id), title: e.title });
    of_notes.chain(events).collect()
}

pub fn opened(vault: &Vault) -> Opened {
    Opened { tabs: vault.tabs(), recent: vault.recent().iter().map(|note| note.path.clone()).collect() }
}

pub fn screen(vault: &Vault) -> Screen {
    let colours = vault.files().folder_colours.all();
    let folder = |name: String| Folder { colour: colours.get(&name).copied(), name };
    let conflict = |c: blobnot_core::vault::Conflict| Conflict { title: c.title, copy: c.copy };
    Screen {
        notes: vault.notes().iter().map(|note| card(vault, note)).collect(),
        folders: vault.folders().into_iter().map(folder).collect(),
        tabs: opened(vault),
        settings: vault.files().settings(),
        skipped: vault.skipped(),
        conflicts: vault.take_conflicts().into_iter().map(conflict).collect(),
        save_error: vault.save_error().as_ref().map(Problem::from),
        board_error: None,
        hot: hot(vault),
        reminders: reminders(vault),
        is_from_copy: vault.is_from_copy(),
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
