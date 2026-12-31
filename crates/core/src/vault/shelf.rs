//! Notes put away: the archive and the trash.
use std::sync::Arc;

use serde_json::{Map, Value};

use super::Vault;
use crate::{
    backend::{ARCHIVE_FOLDER, TEMPLATES_FOLDER, TRASH_FOLDER},
    error::{Error, Result},
    moment::Moment,
    note::Note,
    small_files::lock,
    text::clean_title,
};

#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Shelf {
    Archive,
    Trash,
}

impl Shelf {
    fn folder(self) -> &'static str {
        match self {
            Shelf::Archive => ARCHIVE_FOLDER,
            Shelf::Trash => TRASH_FOLDER,
        }
    }

    /// Remembers which folder each note here came from.
    fn origins_path(self) -> String {
        format!("{}/.origins.json", self.folder())
    }
}

impl Vault {
    /// Takes a note out of the vault and puts it on a shelf, with the last
    /// words typed; gives its title there.
    pub fn put_away(&self, path: &str, shelf: Shelf) -> Result<String> {
        let writes = lock(&self.writes);
        let _ = self.write_pending(&writes);
        let note = self.note(path).ok_or_else(|| Error::NoNote(path.to_string()))?;
        if self.state().is_unsaved(path) {
            return Err(self.save_error().unwrap_or_else(|| Error::NotSaved(note.title.clone())));
        }
        let shelved = self.backend.move_note(&note, shelf.folder())?;
        self.state().drop_note(&note);
        self.forget_title(&note.title);
        self.remember_origins(shelf, &[format!("{}.md", shelved.title)], note.folder());
        drop(writes);
        self.save_records(true);
        Ok(shelved.title)
    }

    pub fn load_shelf(&self, shelf: Shelf) -> Result<Vec<Arc<Note>>> {
        self.backend.load_shelf(shelf.folder())
    }

    pub fn load_templates(&self) -> Result<Vec<Arc<Note>>> {
        self.backend.load_shelf(TEMPLATES_FOLDER)
    }

    /// Puts a shelved note back into the folder it came from; gives its path.
    pub fn restore(&self, note: &Note, shelf: Shelf) -> Result<String> {
        let origins = self.read_origins(shelf);
        let folder = origins.get(&format!("{}.md", note.title)).and_then(Value::as_str);
        // The file may be damaged: a folder it could not name is the root.
        let folder = folder.filter(|f| clean_title(f) == **f).unwrap_or_default();
        let restored = {
            let _writes = lock(&self.writes);
            self.backend.move_note(note, folder)?
        };
        self.reload()?;
        Ok(restored.path)
    }

    /// Takes the note just deleted, known by its title in the trash, back and
    /// shows it.
    pub fn undo_delete(&self, title: &str, now: Moment) -> Result<()> {
        let trash = self.load_shelf(Shelf::Trash)?;
        let note = trash.iter().find(|n| n.title == title).ok_or_else(|| Error::NoNote(title.to_string()))?;
        let path = self.restore(note, Shelf::Trash)?;
        self.select(&path, now)
    }

    /// Deletes a shelved note for good.
    pub fn delete_forever(&self, note: &Note) -> Result<()> {
        let _writes = lock(&self.writes);
        self.backend.delete(note)
    }

    fn read_origins(&self, shelf: Shelf) -> Map<String, Value> {
        // Missing or damaged, it only makes notes come back to the root.
        let text = self.backend.read_text(&shelf.origins_path()).unwrap_or_default();
        serde_json::from_str(&text).unwrap_or_default()
    }

    /// `names` are the files' names on the shelf.
    pub(super) fn remember_origins(&self, shelf: Shelf, names: &[String], folder: &str) {
        // Locked now: what it tells of other notes is worth more than this.
        if self.backend.read_text(&shelf.origins_path()).is_err() {
            return;
        }
        let mut origins = self.read_origins(shelf);
        origins.extend(names.iter().map(|name| (name.clone(), Value::from(folder))));
        if !names.is_empty() {
            let text = Value::Object(origins).to_string();
            // Only the folder to go back to is lost with it, never a note.
            let _ = self.backend.write_text(&shelf.origins_path(), &text);
        }
    }
}
