use std::{sync::Arc, thread};

use super::Vault;
use crate::{
    backend::{Loaded, by_title},
    error::Result,
    note::Note,
    small_files::lock,
};

impl Vault {
    /// Reads the vault again, to pick up what others changed. What is typed is
    /// saved first. On an error the notes stay as they were.
    pub fn reload(&self) -> Result<()> {
        let _reloads = lock(&self.reloads);
        self.reload_now()
    }

    /// [`Self::reload`] for one who holds `reloads`.
    pub(super) fn reload_now(&self) -> Result<()> {
        thread::scope(|scope| {
            // Shown as soon as they are there, before the notes.
            scope.spawn(|| self.load_hot());
            // A failure stays in `save_error`, and the text in memory.
            let _ = self.flush();
            self.reload_notes()
        })?;
        // A file that is locked now is taken in the next time.
        let _ = self.files.sync();
        if let Ok(order) = self.files.read_order() {
            self.state().order = order;
        }
        let _ = self.save_copy();
        Ok(())
    }

    fn reload_notes(&self) -> Result<()> {
        let known: Vec<Arc<Note>> = {
            let mut state = self.state();
            state.touched.clear();
            state.removed.clear();
            // Unsaved text has the time of the old file: it must not pass for
            // what the file holds.
            state.notes.iter().filter(|n| !state.is_unsaved(&n.path)).cloned().collect()
        };
        let folders = self.backend.list_folders()?;
        let loaded = self.backend.load_notes(&known)?;
        let mut state = self.state();
        state.folders = folders;
        state.take_loaded(loaded);
        Ok(())
    }
}

impl super::State {
    /// Reading a cloud folder takes a while: what was typed, made or deleted
    /// here meanwhile is newer than what was read.
    fn take_loaded(&mut self, loaded: Loaded) {
        let is_ours = |path: &str| self.touched.contains(path) || self.is_unsaved(path);
        let ours: Vec<Arc<Note>> = self.notes.iter().filter(|n| is_ours(&n.path)).cloned().collect();
        let is_wanted = |n: &Arc<Note>| !self.removed.contains(&n.path) && !ours.iter().any(|o| o.path == n.path);
        let read: Vec<Arc<Note>> = loaded.notes.into_iter().filter(is_wanted).collect();
        let current = self.current.take().and_then(|path| self.find(&path));

        self.notes = by_title(read.into_iter().chain(ours).collect());
        self.skipped = loaded.skipped;
        let unsaved: Vec<String> = self.pending.iter().chain(&self.writing).cloned().collect();
        self.synced.retain(|path, _| unsaved.contains(path));
        self.current = match current {
            Some(note) if self.find(&note.path).is_some() => Some(note.path.clone()),
            // Moved to another folder elsewhere: go along with it.
            Some(note) => self.notes.iter().find(|n| n.title == note.title).map(|n| n.path.clone()),
            None => None,
        }
        .or_else(|| self.first_path());
        self.is_from_copy = false;
        self.is_copy_outdated = true;
        self.reload_count += 1;
    }
}
