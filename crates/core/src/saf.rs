//! A vault in a folder picked on Android, usually Google Drive's. The system
//! gives access to it through a few slow calls ([`SafFiles`]) that know
//! neither a move nor the time of a file just written.
use std::sync::Arc;

use chrono::Utc;
use serde::Deserialize;

use crate::{
    backend::{ARCHIVE_FOLDER, Backend, Loaded, by_name, first_text, join, read_all},
    error::{Error, Result},
    note::Note,
};

/// A `.md` file as a listing describes it.
#[derive(Clone, Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SafEntry {
    /// From the listed folder on.
    pub rel_path: String,
    /// 0 when the provider does not say.
    #[serde(default)]
    pub modified: i64,
    /// The file's own address, which opens it without looking it up.
    #[serde(default)]
    pub uri: Option<String>,
}

/// What the Android side can do in the picked folder.
pub trait SafFiles: Send + Sync {
    fn has_permission(&self) -> bool;
    /// Every note, reserved folders left out.
    fn list_notes(&self) -> Result<Vec<SafEntry>>;
    /// The notes directly in `folder`; none when there is no such folder.
    fn list_folder(&self, folder: &str) -> Result<Vec<SafEntry>>;
    fn list_dirs(&self) -> Result<Vec<String>>;
    /// '' when the file is not there.
    fn read(&self, path: &str, uri: Option<&str>) -> Result<String>;
    /// Whether the file is there and, as far as the provider tells, not empty.
    fn has_text(&self, path: &str) -> Result<bool>;
    fn last_modified(&self, path: &str) -> Result<i64>;
    fn write(&self, path: &str, text: &str) -> Result<()>;
    /// Never a folder that still has something in it: that is an error.
    fn delete(&self, path: &str) -> Result<()>;
    fn rename(&self, path: &str, new_path: &str) -> Result<()>;
    fn create_dir(&self, path: &str) -> Result<()>;
}

/// Whether a vault's `id` is the address of a picked folder, not a path.
pub fn is_address(id: &str) -> bool {
    id.starts_with("content://")
}

pub struct Saf<F> {
    id: String,
    files: F,
}

impl<F: SafFiles> Saf<F> {
    /// `id` is the folder's `content://` address.
    pub fn new(id: impl Into<String>, files: F) -> Self {
        Self { id: id.into(), files }
    }

    fn read_entries(&self, entries: &[SafEntry], known: &[Arc<Note>]) -> Loaded {
        read_all(
            entries,
            known,
            |e| &e.rel_path,
            |e, have| {
                if let Some(note) = have
                    && e.modified > 0
                    && note.modified == e.modified
                {
                    return Ok(note.clone());
                }
                let body = self.files.read(&e.rel_path, e.uri.as_deref())?;
                Ok(Arc::new(Note::new(e.rel_path.clone(), body, e.modified)))
            },
        )
    }

    /// A free path for `title` in `folder`; Drive takes "Plan" and "plan" for
    /// two files, a PC does not.
    fn free_path(&self, folder: &str, title: &str) -> Result<String> {
        let taken: Vec<String> = self.files.list_folder(folder)?.iter().map(|e| e.rel_path.to_lowercase()).collect();
        let mut name = format!("{title}.md");
        let mut number = 1;
        while taken.contains(&name.to_lowercase()) {
            name = format!("{title} ({number}).md");
            number += 1;
        }
        Ok(join(folder, &name))
    }

    /// The path of a file `title` in `folder` that already holds `body`.
    fn find_copy(&self, folder: &str, title: &str, body: &str) -> Result<Option<String>> {
        let wanted = format!("{title}.md").to_lowercase();
        let found = self.files.list_folder(folder)?.into_iter().find(|e| e.rel_path.to_lowercase() == wanted);
        let Some(entry) = found else { return Ok(None) };
        let path = join(folder, &entry.rel_path);
        Ok((self.files.read(&path, None)? == body).then_some(path))
    }
}

impl<F: SafFiles> Backend for Saf<F> {
    fn id(&self) -> &str {
        &self.id
    }

    fn is_available(&self) -> bool {
        self.files.has_permission()
    }

    fn load_notes(&self, known: &[Arc<Note>]) -> Result<Loaded> {
        Ok(self.read_entries(&self.files.list_notes()?, known))
    }

    fn write(&self, note: &Note) -> Result<Note> {
        self.files.write(&note.path, &note.body)?;
        Ok(note.with_modified(Utc::now().timestamp_millis()))
    }

    /// A write does not tell the file's time, so the text itself is compared.
    ///
    /// A file that is gone, or that the cloud has not fetched yet, reads as
    /// empty: that is never taken for someone's edit.
    fn read_if_changed(&self, note: &Note) -> Result<Option<Note>> {
        let body = self.files.read(&note.path, None)?;
        if body.is_empty() || body == note.body {
            return Ok(None);
        }
        let time = self.files.last_modified(&note.path)?;
        let modified = if time > 0 { time } else { note.modified };
        Ok(Some(Note::new(note.path.clone(), body, modified)))
    }

    fn create(&self, title: &str, folder: &str, body: Option<&str>) -> Result<Note> {
        let mut note = Note::new(self.free_path(folder, title)?, "", 0);
        note.body = body.map_or_else(|| first_text(&note.title), str::to_string);
        self.write(&note)
    }

    fn rename(&self, note: &Note, new_title: &str) -> Result<Note> {
        let folder = note.path.rsplit_once('/').map_or("", |(folder, _)| folder);
        let path = join(folder, &format!("{new_title}.md"));
        self.files.rename(&note.path, &path)?;
        Ok(note.at_path(path))
    }

    fn delete(&self, note: &Note) -> Result<()> {
        self.files.delete(&note.path)
    }

    /// Android cannot move, only copy and delete. If an earlier try made the
    /// copy and then failed to delete, only the delete is left to do.
    fn move_note(&self, note: &Note, folder: &str) -> Result<Note> {
        let in_file = self.files.read(&note.path, None)?;
        // Read as empty: put away the text the program still holds.
        let body = if in_file.is_empty() { &note.body } else { &in_file };
        let path = match self.find_copy(folder, &note.title, body)? {
            Some(copy) if copy != note.path => copy,
            _ => {
                let path = self.free_path(folder, &note.title)?;
                self.files.write(&path, body)?;
                path
            }
        };
        self.files.delete(&note.path)?;
        Ok(Note::new(path, body.clone(), note.modified))
    }

    fn load_shelf(&self, folder: &str) -> Result<Vec<Arc<Note>>> {
        let mut entries = self.files.list_folder(folder)?;
        for entry in &mut entries {
            entry.rel_path = join(folder, &entry.rel_path);
        }
        Ok(self.read_entries(&entries, &[]).notes)
    }

    fn list_folders(&self) -> Result<Vec<String>> {
        Ok(by_name(self.files.list_dirs()?))
    }

    fn create_folder(&self, name: &str) -> Result<()> {
        self.files.create_dir(name)
    }

    fn rename_folder(&self, name: &str, new_name: &str) -> Result<()> {
        self.files.rename(name, new_name)
    }

    fn delete_folder(&self, name: &str) -> Result<Vec<String>> {
        let inside = format!("{name}/");
        let mut shelved = Vec::new();
        for entry in self.files.list_notes()?.iter().filter(|e| e.rel_path.starts_with(&inside)) {
            let body = self.files.read(&entry.rel_path, None)?;
            if body.is_empty() {
                // Maybe only not fetched yet: moving it would lose the text.
                return Err(Error::Io { path: entry.rel_path.clone(), cause: "the file reads as empty".into() });
            }
            let moved = self.move_note(&Note::new(entry.rel_path.clone(), body, 0), ARCHIVE_FOLDER)?;
            shelved.push(format!("{}.md", moved.title));
        }
        self.files.delete(name)?;
        Ok(shelved)
    }

    fn read_text(&self, path: &str) -> Result<String> {
        let text = self.files.read(path, None)?;
        if text.is_empty() && self.files.has_text(path)? {
            // Not fetched yet: taken for empty, it would be written over.
            return Err(Error::Io { path: path.to_string(), cause: "the file reads as empty".into() });
        }
        Ok(text)
    }

    fn write_text(&self, path: &str, text: &str) -> Result<()> {
        self.files.write(path, text)
    }
}
