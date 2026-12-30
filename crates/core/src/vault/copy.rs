//! What the phone last saw in its vault, so that the notes show before the
//! cloud folder has answered. Only ever a picture: nothing is written to the
//! vault from it, and without it the vault opens the slow way.
use std::{path::Path, sync::Arc};

use serde::{Deserialize, Serialize};

use super::Vault;
use crate::{
    backend::by_title,
    error::Result,
    note::Note,
    safe_file::{read_text, replace_file},
    small_files::lock,
};

/// 1 was the copy of 2.x.
const VERSION: u32 = 2;

#[derive(Serialize, Deserialize)]
pub(super) struct NoteCopy {
    version: u32,
    vault: String,
    folders: Vec<String>,
    notes: Vec<CopiedNote>,
}

#[derive(Serialize, Deserialize)]
struct CopiedNote {
    path: String,
    modified: i64,
    body: String,
}

impl NoteCopy {
    /// The copy of `vault`; `None` when there is none that can be used.
    pub fn load(path: &Path, vault: &str) -> Option<Self> {
        let copy: Self = serde_json::from_str(&read_text(path).ok()??).ok()?;
        (copy.version == VERSION && copy.vault == vault).then_some(copy)
    }

    /// Folders, and the notes whose title is `wanted`.
    pub fn into_parts(self, wanted: impl Fn(&str) -> bool) -> (Vec<String>, Vec<Arc<Note>>) {
        let notes = self.notes.into_iter().map(|n| Arc::new(Note::new(n.path, n.body, n.modified)));
        (self.folders, by_title(notes.filter(|n| wanted(&n.title)).collect()))
    }
}

impl Vault {
    /// Hides or shows the text of a note.
    pub fn toggle_secret(&self, title: &str) -> Result<()> {
        self.files.secret.toggle(title)?;
        self.state().is_copy_outdated = true;
        self.save_copy()
    }

    /// Brings the copy up to date, if this vault keeps one.
    pub fn save_copy(&self) -> Result<()> {
        let Some(path) = &self.copy_path else { return Ok(()) };
        let _file = lock(&self.copy_file);
        let copy = {
            let mut state = self.state();
            if !std::mem::take(&mut state.is_copy_outdated) {
                return Ok(());
            }
            let notes = state.notes.iter().filter_map(|n| self.as_in_file(&state, n)).collect();
            NoteCopy { version: VERSION, vault: self.id().to_string(), folders: state.folders.clone(), notes }
        };
        let text = serde_json::to_string(&copy).expect("a copy is plain data");
        let written = replace_file(path, &text);
        if written.is_err() {
            self.state().is_copy_outdated = true;
        }
        written
    }

    /// The note as its file holds it; `None` when it is not to be copied.
    fn as_in_file(&self, state: &super::State, note: &Note) -> Option<CopiedNote> {
        let (body, modified) = if state.is_unsaved(&note.path) {
            // No file has this time: the text is read again on the next start.
            (state.synced.get(&note.path)?, 0)
        } else {
            (&note.body, note.modified)
        };
        // A file the cloud has not fetched yet reads as empty; remembered, the
        // note would keep showing empty.
        let is_wanted = !body.is_empty() && !self.files.secret.has(&note.title);
        is_wanted.then(|| CopiedNote { path: note.path.clone(), modified, body: body.clone() })
    }
}
