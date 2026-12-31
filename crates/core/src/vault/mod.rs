//! The open vault: its notes, what is typed but not saved yet, and every
//! change made to its files.
//!
//! Methods that touch files wait for them, so a program with a window calls
//! them from other threads; reading the state and [`Vault::edit`] never wait.
//! Locks are taken in the order `reloads`, `writes`, `state`, and `state` is
//! never held while a file is read or written.
mod changes;
mod copy;
mod hot;
mod reload;
mod reminders;
mod shelf;
mod state;

use std::{
    path::{Path, PathBuf},
    sync::{Arc, Mutex, MutexGuard},
    thread,
};

use chrono::Local;

use self::{copy::NoteCopy, state::State};
pub use self::{reminders::Due, shelf::Shelf, state::Conflict};
use crate::{
    backend::Backend,
    error::{Error, Result},
    home::Tabs,
    index::apply_order,
    line_reminders,
    moment::Moment,
    note::Note,
    properties::set_property,
    small_files::{SmallFiles, lock},
};

/// How many opened notes are remembered.
const MAX_RECENT: usize = 12;

pub struct Vault {
    backend: Box<dyn Backend>,
    files: SmallFiles,
    copy_path: Option<PathBuf>,
    state: Mutex<State>,
    /// Held through every write, move and delete of a note's file: an older
    /// text can never land on a newer one, nor a deleted note come back.
    writes: Mutex<()>,
    /// Held through a refresh and by what must not run beside one.
    reloads: Mutex<()>,
    hot_file: Mutex<()>,
    copy_file: Mutex<()>,
}

/// Proof that the `writes` lock is held.
type Writes<'a> = MutexGuard<'a, ()>;

impl Vault {
    /// Opens a vault whose small files are in `files_dir`.
    ///
    /// With a `copy_path` the notes come from the copy kept there, if there is
    /// one: see [`Self::is_from_copy`].
    pub fn open(backend: Box<dyn Backend>, files_dir: &Path, copy_path: Option<PathBuf>) -> Result<Self> {
        let copy = copy_path.as_deref().and_then(|path| NoteCopy::load(path, backend.id()));
        let (files, (folders, loaded)) = thread::scope(|scope| {
            let files = scope.spawn(|| SmallFiles::open(files_dir));
            let folders = scope.spawn(|| if copy.is_none() { backend.list_folders() } else { Ok(Vec::new()) });
            let notes = if copy.is_none() { backend.load_notes(&[]) } else { Ok(Default::default()) };
            const READ: &str = "a reading thread does not panic";
            Ok::<_, Error>((files.join().expect(READ)?, (folders.join().expect(READ)?, notes?)))
        })?;
        let is_from_copy = copy.is_some();
        let (folders, notes) = match copy {
            // One may have been marked secret since the copy was made.
            Some(copy) => copy.into_parts(|title| !files.secret.has(title)),
            None => (folders, loaded.notes),
        };
        let first = notes.first().map(|n| n.path.clone());
        let state = State {
            skipped: loaded.skipped,
            open: first.iter().cloned().collect(),
            current: first,
            folders,
            order: files.read_order()?,
            recent: files.read_recent()?,
            notes,
            is_from_copy,
            is_copy_outdated: true,
            ..State::default()
        };
        let vault = Self {
            backend,
            files,
            copy_path,
            state: Mutex::new(state),
            writes: Mutex::default(),
            reloads: Mutex::default(),
            hot_file: Mutex::default(),
            copy_file: Mutex::default(),
        };
        if !is_from_copy {
            vault.load_hot();
            // Without the copy the next start is only slower.
            let _ = vault.save_copy();
        }
        Ok(vault)
    }

    /// True until the first refresh of a vault shown from its copy: call
    /// [`Self::reload`] at once, as the files have the last word.
    pub fn is_from_copy(&self) -> bool {
        self.state().is_from_copy
    }

    fn state(&self) -> MutexGuard<'_, State> {
        lock(&self.state)
    }

    pub fn id(&self) -> &str {
        self.backend.id()
    }

    /// Pins, colours, settings and the like.
    pub fn files(&self) -> &SmallFiles {
        &self.files
    }

    /// All notes by title.
    pub fn notes(&self) -> Vec<Arc<Note>> {
        self.state().notes.clone()
    }

    pub fn note(&self, path: &str) -> Option<Arc<Note>> {
        self.state().find(path)
    }

    /// The note shown now.
    pub fn current(&self) -> Option<Arc<Note>> {
        let state = self.state();
        state.find(state.current.as_deref()?)
    }

    /// The note made last, until another one is opened: it is shown for
    /// writing rather than reading.
    pub fn created(&self) -> Option<Arc<Note>> {
        let state = self.state();
        state.find(state.created.as_deref()?)
    }

    /// Folders in the user's order.
    pub fn folders(&self) -> Vec<String> {
        let state = self.state();
        apply_order(&state.folders, &state.order)
    }

    /// Notes the last load could not read.
    pub fn skipped(&self) -> Vec<String> {
        self.state().skipped.clone()
    }

    pub fn open_tabs(&self) -> Vec<Arc<Note>> {
        let state = self.state();
        state.open.iter().filter_map(|path| state.find(path)).collect()
    }

    /// The tabs to remember for the next start.
    pub fn tabs(&self) -> Tabs {
        let state = self.state();
        Tabs { open: state.open.clone(), current: state.current.clone() }
    }

    /// Opens the tabs of the last session, those whose notes are still there.
    pub fn restore_tabs(&self, tabs: Tabs) {
        let mut state = self.state();
        let open: Vec<String> = tabs.open.into_iter().filter(|path| state.find(path).is_some()).collect();
        if let Some(last) = open.last().cloned() {
            state.current = tabs.current.filter(|path| open.contains(path)).or(Some(last));
            state.open = open;
        }
    }

    pub fn close_tab(&self, path: &str) {
        let mut state = self.state();
        state.open.retain(|p| p != path);
        if state.current.as_deref() == Some(path) {
            let next = state.open.iter().rev().find(|p| state.find(p).is_some()).cloned();
            state.current = next.or_else(|| state.first_path());
        }
    }

    /// Notes opened last, newest first.
    pub fn recent(&self) -> Vec<Arc<Note>> {
        let state = self.state();
        let titled = |title: &String| state.notes.iter().rev().find(|n| n.title == *title).cloned();
        state.recent.iter().filter_map(titled).collect()
    }

    /// The note's own glyph, else that of its first tag that has one.
    pub fn glyph_of(&self, note: &Note) -> Option<String> {
        let own = self.files.note_glyphs.get(&note.title);
        own.or_else(|| note.tags().iter().find_map(|tag| self.files.tag_glyphs.get(tag)))
    }

    /// True while an edit is not in its file.
    pub fn is_dirty(&self) -> bool {
        let state = self.state();
        !state.pending.is_empty() || state.writing.is_some()
    }

    /// Why the last save failed. The edit is kept: call [`Self::flush`] again.
    pub fn save_error(&self) -> Option<Error> {
        self.state().save_error.clone()
    }

    /// Whether there is something for [`Self::take_conflicts`].
    pub fn has_conflicts(&self) -> bool {
        !self.state().conflicts.is_empty()
    }

    /// Notes that also changed elsewhere since this was last asked.
    pub fn take_conflicts(&self) -> Vec<Conflict> {
        std::mem::take(&mut self.state().conflicts)
    }

    /// Goes up when a note may have been replaced under an open editor.
    pub fn reload_count(&self) -> u64 {
        self.state().reload_count
    }

    /// Takes in typed text. It is in memory until [`Self::flush`], to be
    /// called once the typing pauses.
    pub fn edit(&self, path: &str, body: impl Into<String>) -> Result<()> {
        let is_known = self.state().edit(path, body.into());
        if is_known { Ok(()) } else { Err(Error::NoNote(path.to_string())) }
    }

    /// [`Self::edit`] by an editor that was given `base`. When the note got
    /// another text since, that one is kept as a conflict copy.
    pub fn edit_from(&self, path: &str, base: &str, body: impl Into<String>) -> Result<()> {
        self.state().rebase(path, base);
        self.edit(path, body)
    }

    /// An edit made by the program itself, maybe to the note in the editor.
    fn edit_and_flush(&self, path: &str, body: String) -> Result<()> {
        self.edit(path, body)?;
        self.state().reload_count += 1;
        self.flush()
    }

    /// Writes every edit to its file, after any write already running.
    pub fn flush(&self) -> Result<()> {
        self.write_pending(&lock(&self.writes))
    }

    fn write_pending(&self, _held: &Writes) -> Result<()> {
        let paths: Vec<String> = self.state().pending.iter().cloned().collect();
        let mut failure = None;
        for path in paths {
            // The newest text, not the one from when the write was asked for.
            let Some(note) = self.state().start_write(&path) else { continue };
            let result = self.keep_outside_edit(&note).and_then(|()| self.backend.write(&note));
            let mut state = self.state();
            state.writing = None;
            match result {
                Ok(saved) => state.finish_write(saved),
                Err(error) => {
                    state.pending.insert(path);
                    failure = Some(error);
                }
            }
        }
        self.state().save_error = failure.clone();
        failure.map_or(Ok(()), Err)
    }

    /// Before `note` overwrites its file: a text someone else put there since
    /// it was last read or written here is kept as a note of its own.
    fn keep_outside_edit(&self, note: &Note) -> Result<()> {
        let Some(outside) = self.backend.read_if_changed(note)? else { return Ok(()) };
        let folder = note.folder();
        let title = {
            let state = self.state();
            let is_ours = state.synced.get(&note.path) == Some(&outside.body);
            if is_ours || outside.body == note.body {
                return Ok(());
            }
            let stamp = Local::now().format("%Y-%m-%d %H-%M");
            state.free_title(&format!("{} (conflict {stamp})", note.title), folder)
        };
        let copy = Arc::new(self.backend.create(&title, folder, Some(&outside.body))?);
        let mut state = self.state();
        // That text is safe now: trying a failed save again makes no more copies.
        state.synced.insert(note.path.clone(), outside.body);
        state.conflicts.push(Conflict { title: note.title.clone(), copy: copy.title.clone() });
        state.put(copy);
        Ok(())
    }

    /// The note with what others wrote to its file since it was read, unless
    /// it has unsaved text here.
    fn refresh(&self, path: &str) -> Option<Arc<Note>> {
        let note = self.note(path)?;
        if self.state().is_unsaved(path) {
            return Some(note);
        }
        // If the file cannot be read, the text in memory is still good.
        let outside = self.backend.read_if_changed(&note).ok().flatten();
        let mut state = self.state();
        let is_same = state.find(path).is_some_and(|now| Arc::ptr_eq(&now, &note));
        if let Some(outside) = outside
            && is_same
            && !state.is_unsaved(path)
        {
            state.reload_count += u64::from(outside.body != note.body);
            state.synced.remove(path);
            state.put(Arc::new(outside));
        }
        state.find(path)
    }

    /// Shows a note as it was read last, without a look at its file.
    pub fn show(&self, path: &str) -> Result<()> {
        let mut state = self.state();
        let note = state.find(path).ok_or_else(|| Error::NoNote(path.to_string()))?;
        state.show(&note);
        state.created = state.created.take().filter(|created| created == path);
        Ok(())
    }

    /// Shows a note as its file has it now.
    pub fn select(&self, path: &str, now: Moment) -> Result<()> {
        self.show(path)?;
        self.catch_up(path, now)
    }

    /// Reads the note at `path` again, which a cloud folder may take long for.
    /// Its reminders that have passed by `now` are done with.
    pub fn catch_up(&self, path: &str, now: Moment) -> Result<()> {
        let title = self.note(path).ok_or_else(|| Error::NoNote(path.to_string()))?.title.clone();
        let is_due = self.files.reminders.get(&title).is_some_and(|when| when.is_before(now));
        if is_due {
            self.files.reminders.set(&title, None);
        }
        // A failure stays in `save_error`; the note is shown all the same.
        let _ = self.flush();
        if let Some(body) = self.refresh(path).and_then(|note| line_reminders::strip_due(&note.body, now)) {
            let _ = self.edit_and_flush(path, body);
        }
        self.save_records(is_due);
        Ok(())
    }

    /// Writes the recent list and, if they changed, the records kept by title.
    /// A failure is not worth a word: the next change or refresh saves again.
    fn save_records(&self, with_titles: bool) {
        let _ = self.files.write_recent(|| self.state().recent.clone());
        if with_titles {
            let _ = self.files.sync();
        }
    }

    /// Changes one field of a note; an empty value removes it.
    pub fn set_property(&self, path: &str, key: &str, value: &str) -> Result<()> {
        if self.state().is_unsaved(path) {
            self.flush()?;
        }
        let note = self.refresh(path).ok_or_else(|| Error::NoNote(path.to_string()))?;
        let body = set_property(&note.body, key, value);
        if body == note.body { Ok(()) } else { self.edit_and_flush(path, body) }
    }
}
