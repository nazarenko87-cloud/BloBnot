use std::{
    collections::{HashMap, HashSet},
    sync::Arc,
};

use indexmap::IndexSet;

use super::MAX_RECENT;
use crate::{backend::by_title, error::Error, hot_tasks::HotTask, note::Note, text::clean_title};

/// A note that had also been changed elsewhere; that text is now in `copy`.
#[derive(Clone, Debug, PartialEq)]
pub struct Conflict {
    pub title: String,
    pub copy: String,
}

/// What the vault holds in memory. Notes are known by their path.
#[derive(Default)]
pub(super) struct State {
    /// By title, with the text typed last.
    pub notes: Vec<Arc<Note>>,
    pub folders: Vec<String>,
    pub order: Vec<String>,
    pub skipped: Vec<String>,

    pub current: Option<String>,
    pub created: Option<String>,
    /// Notes open as tabs.
    pub open: Vec<String>,
    /// Titles, newest first.
    pub recent: Vec<String>,

    /// Notes with text that is not in their file.
    pub pending: IndexSet<String>,
    pub writing: Option<String>,
    /// For edited notes: what their file held when last read or written here.
    /// A file with another text was changed by someone else.
    pub synced: HashMap<String, String>,
    pub save_error: Option<Error>,
    pub conflicts: Vec<Conflict>,

    /// Notes changed, and notes that went away, since the last refresh began.
    pub touched: HashSet<String>,
    pub removed: HashSet<String>,
    pub reload_count: u64,

    pub is_from_copy: bool,
    pub is_copy_outdated: bool,

    pub hot: Vec<HotTask>,
    /// The lines of the hot tasks file as last read or written here.
    pub hot_baseline: HashSet<String>,
    /// Goes up with every change the user makes to the hot tasks.
    pub hot_changes: u64,
    /// So many of them are still on their way to the file.
    pub hot_unsaved: usize,
    pub hot_ids: u64,
    pub hot_last_done: Option<u64>,
    pub hot_error: Option<Error>,
}

impl State {
    fn position(&self, path: &str) -> Option<usize> {
        self.notes.iter().position(|n| n.path == path)
    }

    pub fn find(&self, path: &str) -> Option<Arc<Note>> {
        self.position(path).map(|at| self.notes[at].clone())
    }

    pub fn first_path(&self) -> Option<String> {
        self.notes.first().map(|n| n.path.clone())
    }

    pub fn is_unsaved(&self, path: &str) -> bool {
        self.pending.contains(path) || self.writing.as_deref() == Some(path)
    }

    /// Takes a note into the list, in place of the one with its path.
    pub fn put(&mut self, note: Arc<Note>) {
        self.touched.insert(note.path.clone());
        self.removed.remove(&note.path);
        self.is_copy_outdated = true;
        match self.position(&note.path) {
            Some(at) => self.notes[at] = note,
            None => {
                self.notes.push(note);
                self.notes = by_title(std::mem::take(&mut self.notes));
            }
        }
    }

    /// False when there is no such note.
    pub fn edit(&mut self, path: &str, body: String) -> bool {
        let Some(note) = self.find(path) else { return false };
        if note.body != body {
            // The text before the first edit is what the file held.
            self.synced.entry(path.to_string()).or_insert_with(|| note.body.clone());
            self.pending.insert(path.to_string());
            self.put(Arc::new(note.with_body(body)));
        }
        true
    }

    /// Before an edit of a text that started as `base`: anything else the note
    /// says by now came from outside and was not seen by the one who typed.
    pub fn rebase(&mut self, path: &str, base: &str) {
        let Some(note) = self.find(path) else { return };
        if note.body != base && !self.is_unsaved(path) {
            self.synced.insert(path.to_string(), base.to_string());
            // A time no file has: its text is compared before it is replaced.
            self.put(Arc::new(note.with_modified(0)));
        }
    }

    /// The note at `path` to be written now, if it still waits for that.
    pub fn start_write(&mut self, path: &str) -> Option<Arc<Note>> {
        if !self.pending.shift_remove(path) {
            return None;
        }
        let note = self.find(path)?;
        self.writing = Some(path.to_string());
        Some(note)
    }

    /// Text typed while the write was running stays; only the file's time is
    /// taken over then.
    pub fn finish_write(&mut self, saved: Note) {
        self.synced.insert(saved.path.clone(), saved.body.clone());
        if let Some(now) = self.find(&saved.path) {
            let is_same = now.body == saved.body;
            self.put(Arc::new(if is_same { saved } else { now.with_modified(saved.modified) }));
        }
    }

    /// Puts the note on screen and into the tabs and the recent list.
    pub fn show(&mut self, note: &Note) {
        self.current = Some(note.path.clone());
        if !self.open.contains(&note.path) {
            self.open.push(note.path.clone());
        }
        self.recent.retain(|title| *title != note.title);
        self.recent.insert(0, note.title.clone());
        self.recent.truncate(MAX_RECENT);
    }

    /// Follows a note whose file is now `to`, with all that is known of it.
    pub fn move_note(&mut self, from: &str, to: Note) {
        let Some(at) = self.position(from) else { return };
        let old = self.notes.remove(at);
        // The copy an earlier, interrupted move left there is this note now.
        self.notes.retain(|n| n.path != to.path);
        let known = self.synced.remove(from);
        let note = if self.pending.shift_remove(from) {
            // Typed while the file was being moved.
            self.pending.insert(to.path.clone());
            self.synced.extend(known.map(|text| (to.path.clone(), text)));
            old.at_path(to.path)
        } else {
            self.reload_count += u64::from(old.body != to.body);
            to
        };
        for path in self.open.iter_mut().chain(&mut self.current).chain(&mut self.created) {
            if path == from {
                path.clone_from(&note.path);
            }
        }
        for title in self.recent.iter_mut().filter(|title| **title == old.title) {
            title.clone_from(&note.title);
        }
        self.touched.remove(from);
        self.removed.insert(from.to_string());
        self.put(Arc::new(note));
    }

    /// Forgets a note that left the vault.
    pub fn drop_note(&mut self, note: &Note) {
        let path = &note.path;
        self.notes.retain(|n| n.path != *path);
        self.open.retain(|p| p != path);
        self.recent.retain(|title| *title != note.title);
        self.pending.shift_remove(path);
        self.synced.remove(path);
        self.touched.remove(path);
        self.removed.insert(path.clone());
        self.is_copy_outdated = true;
        if self.current.as_deref() == Some(path) {
            self.current = self.first_path();
        }
    }

    /// A title made from `wanted` that no note in `folder` has. Letter case
    /// does not count: for Windows "Plan.md" and "plan.md" are one file.
    pub fn free_title(&self, wanted: &str, folder: &str) -> String {
        let base = Some(clean_title(wanted)).filter(|t| !t.is_empty()).unwrap_or_else(|| "Untitled".into());
        let is_taken = |title: &str| {
            let title = title.to_lowercase();
            self.notes.iter().any(|n| n.folder() == folder && n.title_lower() == title)
        };
        let mut title = base.clone();
        let mut number = 1;
        while is_taken(&title) {
            title = format!("{base} ({number})");
            number += 1;
        }
        title
    }
}
