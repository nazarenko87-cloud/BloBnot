//! Where a vault is kept: a folder on a PC ([`crate::disk`]) or one the user
//! picked on Android ([`crate::saf`]).
use std::{
    collections::HashMap,
    sync::{
        Arc, Mutex,
        atomic::{AtomicUsize, Ordering},
    },
};

use crate::{
    error::Result,
    note::{Note, title_of},
    small_files::lock,
    text::compare,
};

/// Notes put away on purpose.
pub const ARCHIVE_FOLDER: &str = "_archive";
/// Deleted notes.
pub const TRASH_FOLDER: &str = ".trash";
pub const TEMPLATES_FOLDER: &str = "_templates";
/// Top folders that hold no notes to list.
pub const RESERVED_FOLDERS: [&str; 5] = [ARCHIVE_FOLDER, TEMPLATES_FOLDER, "_hot", "attachments", ".history"];

/// Files read at the same time: a cloud folder answers slowly, not busily.
const READERS: usize = 16;

#[derive(Debug, Default)]
pub struct Loaded {
    /// By title.
    pub notes: Vec<Arc<Note>>,
    /// Titles of the notes that could not be read.
    pub skipped: Vec<String>,
}

/// Paths are '/'-separated and start at the vault's folder.
pub trait Backend: Send + Sync {
    /// The folder's own name: a path, or a `content://` address.
    fn id(&self) -> &str;

    /// Whether the folder is there and may be used.
    fn is_available(&self) -> bool;

    /// Every note. One in `known` whose file has not changed since is given
    /// back as it is, without reading the file.
    fn load_notes(&self, known: &[Arc<Note>]) -> Result<Loaded>;

    /// Writes the note's file; gives the note with the file's new time.
    fn write(&self, note: &Note) -> Result<Note>;

    /// The note as its file has it now, when that differs from `note`; `None`
    /// when it does not or the file is gone.
    fn read_if_changed(&self, note: &Note) -> Result<Option<Note>>;

    /// Makes a note in `folder` ('' is the vault's root), empty but for its
    /// heading without a `body`. Never replaces a file: with the name taken it
    /// becomes " (1)", " (2)"…
    fn create(&self, title: &str, folder: &str, body: Option<&str>) -> Result<Note>;

    fn rename(&self, note: &Note, new_title: &str) -> Result<Note>;
    fn delete(&self, note: &Note) -> Result<()>;

    /// Moves a note into any folder, the archive and the trash included, under
    /// the first free name there.
    fn move_note(&self, note: &Note, folder: &str) -> Result<Note>;

    /// Notes lying directly in one of the folders [`Self::load_notes`] skips.
    fn load_shelf(&self, folder: &str) -> Result<Vec<Arc<Note>>>;

    fn list_folders(&self) -> Result<Vec<String>>;
    fn create_folder(&self, name: &str) -> Result<()>;
    fn rename_folder(&self, name: &str, new_name: &str) -> Result<()>;

    /// Deletes a folder after putting its notes in the archive; gives the file
    /// names they got there.
    fn delete_folder(&self, name: &str) -> Result<Vec<String>>;

    /// A vault file; '' when there is none.
    fn read_text(&self, path: &str) -> Result<String>;
    fn write_text(&self, path: &str, text: &str) -> Result<()>;
}

/// `path` of `name` inside `folder`.
pub(crate) fn join(folder: &str, name: &str) -> String {
    if folder.is_empty() { name.to_string() } else { format!("{folder}/{name}") }
}

pub(crate) fn by_title(mut notes: Vec<Arc<Note>>) -> Vec<Arc<Note>> {
    notes.sort_by(|a, b| compare(a.title_lower(), b.title_lower()));
    notes
}

pub(crate) fn by_name(mut names: Vec<String>) -> Vec<String> {
    names.sort_by(|a, b| compare(&a.to_lowercase(), &b.to_lowercase()));
    names
}

/// The heading a new note starts with.
pub(crate) fn first_text(title: &str) -> String {
    format!("# {title}\n\n")
}

/// Reads many files at once. One that cannot be read keeps the copy in
/// `known`, if there is one, and is named in [`Loaded::skipped`]: it must not
/// stop the whole vault from opening.
pub(crate) fn read_all<E: Sync>(
    files: &[E],
    known: &[Arc<Note>],
    path_of: impl Fn(&E) -> &str + Sync,
    read: impl Fn(&E, Option<&Arc<Note>>) -> Result<Arc<Note>> + Sync,
) -> Loaded {
    let known: HashMap<&str, &Arc<Note>> = known.iter().map(|n| (n.path.as_str(), n)).collect();
    let next = AtomicUsize::new(0);
    let loaded = Mutex::new(Loaded::default());
    std::thread::scope(|scope| {
        for _ in 0..READERS.min(files.len()) {
            scope.spawn(|| {
                while let Some(file) = files.get(next.fetch_add(1, Ordering::Relaxed)) {
                    let path = path_of(file);
                    let have = known.get(path).copied();
                    let result = read(file, have);
                    let mut loaded = lock(&loaded);
                    if result.is_err() {
                        loaded.skipped.push(title_of(path).to_string());
                    }
                    loaded.notes.extend(result.ok().or_else(|| have.cloned()));
                }
            });
        }
    });
    let mut loaded = loaded.into_inner().unwrap_or_default();
    // Of notes with one title, always the same one comes first.
    loaded.notes.sort_by(|a, b| compare(&a.path, &b.path));
    loaded.notes = by_title(loaded.notes);
    loaded.skipped.sort_by(|a, b| compare(a, b));
    loaded
}
