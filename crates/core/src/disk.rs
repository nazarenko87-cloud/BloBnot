//! A vault in an ordinary folder.
use std::{
    fs,
    path::{Path, PathBuf},
    sync::Arc,
    time::UNIX_EPOCH,
};

use crate::{
    backend::{ARCHIVE_FOLDER, Backend, Loaded, RESERVED_FOLDERS, TRASH_FOLDER, by_name, first_text, join, read_all},
    error::{At, Error, Result},
    note::{Note, is_note_name},
    safe_file::{free_path, read_text, replace_file},
};

pub struct Disk {
    root: PathBuf,
    id: String,
}

/// Time and size of a file, to tell whether it changed.
fn stamp(path: &Path) -> Result<(i64, u64)> {
    let meta = fs::metadata(path).at(path)?;
    let modified = meta.modified().at(path)?;
    let millis = modified.duration_since(UNIX_EPOCH).map_or(0, |d| d.as_millis() as i64);
    Ok((millis, meta.len()))
}

/// Whether there is anything but folders in `dir`, however deep.
fn has_files(dir: &Path) -> Result<bool> {
    for item in fs::read_dir(dir).at(dir)? {
        let item = item.at(dir)?;
        let path = item.path();
        if !item.file_type().at(&path)?.is_dir() || has_files(&path)? {
            return Ok(true);
        }
    }
    Ok(false)
}

fn is_hidden(name: &str) -> bool {
    name.starts_with('.')
}

impl Disk {
    pub fn new(root: impl Into<PathBuf>) -> Self {
        let root = root.into();
        Self { id: root.display().to_string(), root }
    }

    /// Place of a vault path on the disk; one that leads out is refused.
    fn at(&self, path: &str) -> Result<PathBuf> {
        let mut place = self.root.clone();
        for part in path.split('/') {
            let is_bad =
                part.is_empty() || part == "." || part == ".." || (cfg!(windows) && part.contains(['\\', ':']));
            if is_bad {
                return Err(Error::BadName(path.to_string()));
            }
            place.push(part);
        }
        Ok(place)
    }

    fn folder_at(&self, folder: &str) -> Result<PathBuf> {
        if folder.is_empty() { Ok(self.root.clone()) } else { self.at(folder) }
    }

    /// Names in a folder and whether each is a folder itself; links are left out.
    fn list(&self, folder: &str) -> Result<Vec<(String, bool)>> {
        let dir = self.folder_at(folder)?;
        let mut names = Vec::new();
        for item in fs::read_dir(&dir).at(&dir)? {
            let item = item.at(&dir)?;
            let kind = item.file_type().at(&dir)?;
            if kind.is_dir() || kind.is_file() {
                names.push((item.file_name().to_string_lossy().into_owned(), kind.is_dir()));
            }
        }
        Ok(names)
    }

    /// Paths of the notes in `folder` and below. Folders `enter` refuses are
    /// not even listed: attachments and the archive may be large.
    fn note_paths(&self, folder: &str, enter: &dyn Fn(&str) -> bool, out: &mut Vec<String>) -> Result<()> {
        for (name, is_dir) in self.list(folder)? {
            let path = join(folder, &name);
            if is_dir && enter(&name) {
                self.note_paths(&path, enter, out)?;
            } else if !is_dir && !is_hidden(&name) && is_note_name(&name) {
                out.push(path);
            }
        }
        Ok(())
    }

    fn read(&self, path: &str, known: Option<&Arc<Note>>) -> Result<Arc<Note>> {
        let place = self.at(path)?;
        let (modified, size) = stamp(&place)?;
        if let Some(note) = known
            && note.modified == modified
            && note.body.len() as u64 == size
        {
            return Ok(note.clone());
        }
        Ok(Arc::new(Note::new(path, read_text(&place)?.unwrap_or_default(), modified)))
    }

    fn read_paths(&self, paths: &[String], known: &[Arc<Note>]) -> Loaded {
        read_all(paths, known, |p| p, |p, have| self.read(p, have))
    }

    /// The first of "Title.md", "Title (1).md"… that is free in `folder`.
    fn free_path(&self, folder: &str, title: &str) -> Result<String> {
        let mut path = join(folder, &format!("{title}.md"));
        let mut number = 1;
        while self.at(&path)?.exists() {
            path = join(folder, &format!("{title} ({number}).md"));
            number += 1;
        }
        Ok(path)
    }
}

impl Backend for Disk {
    fn id(&self) -> &str {
        &self.id
    }

    fn is_available(&self) -> bool {
        self.root.is_dir()
    }

    fn load_notes(&self, known: &[Arc<Note>]) -> Result<Loaded> {
        if !self.is_available() {
            // A drive that went away is not an empty vault.
            return Err(Error::Unreachable(self.id.clone()));
        }
        let mut paths = Vec::new();
        let enter = |name: &str| !is_hidden(name) && !RESERVED_FOLDERS.contains(&name);
        self.note_paths("", &enter, &mut paths)?;
        Ok(self.read_paths(&paths, known))
    }

    fn write(&self, note: &Note) -> Result<Note> {
        let place = self.at(&note.path)?;
        replace_file(&place, &note.body)?;
        Ok(note.with_modified(stamp(&place)?.0))
    }

    fn read_if_changed(&self, note: &Note) -> Result<Option<Note>> {
        let place = self.at(&note.path)?;
        if !place.exists() {
            return Ok(None);
        }
        let (modified, _) = stamp(&place)?;
        // Any difference counts, not only "newer": a sync client may keep the
        // other device's earlier time on the file.
        if modified == note.modified {
            return Ok(None);
        }
        Ok(read_text(&place)?.map(|body| Note::new(note.path.clone(), body, modified)))
    }

    fn create(&self, title: &str, folder: &str, body: Option<&str>) -> Result<Note> {
        // The list in memory may not know a file another device just synced.
        let mut note = Note::new(self.free_path(folder, title)?, "", 0);
        note.body = body.map_or_else(|| first_text(&note.title), str::to_string);
        self.write(&note)
    }

    fn rename(&self, note: &Note, new_title: &str) -> Result<Note> {
        let folder = note.path.rsplit_once('/').map_or("", |(folder, _)| folder);
        let path = join(folder, &format!("{new_title}.md"));
        let (from, to) = (self.at(&note.path)?, self.at(&path)?);
        // A change of letter case only is the same file on Windows.
        if path.to_lowercase() != note.path.to_lowercase() && to.exists() {
            return Err(Error::NameTaken(new_title.to_string()));
        }
        fs::rename(&from, &to).at(&from)?;
        Ok(note.at_path(path))
    }

    fn delete(&self, note: &Note) -> Result<()> {
        let place = self.at(&note.path)?;
        if place.exists() { fs::remove_file(&place).at(&place) } else { Ok(()) }
    }

    fn move_note(&self, note: &Note, folder: &str) -> Result<Note> {
        let dir = self.folder_at(folder)?;
        fs::create_dir_all(&dir).at(&dir)?;
        let path = self.free_path(folder, &note.title)?;
        let (from, to) = (self.at(&note.path)?, self.at(&path)?);
        if from.exists() {
            fs::rename(&from, &to).at(&from)?;
        } else {
            // Gone from its place, by another device: keep the text we have.
            replace_file(&to, &note.body)?;
        }
        Ok(note.at_path(path))
    }

    fn load_shelf(&self, folder: &str) -> Result<Vec<Arc<Note>>> {
        if !self.folder_at(folder)?.is_dir() {
            return Ok(Vec::new());
        }
        let mut paths = Vec::new();
        self.note_paths(folder, &|_| false, &mut paths)?;
        Ok(self.read_paths(&paths, &[]).notes)
    }

    fn list_folders(&self) -> Result<Vec<String>> {
        let is_shown = |name: &str| !is_hidden(name) && !RESERVED_FOLDERS.contains(&name);
        let names = self.list("")?.into_iter().filter(|(name, is_dir)| *is_dir && is_shown(name));
        Ok(by_name(names.map(|(name, _)| name).collect()))
    }

    fn create_folder(&self, name: &str) -> Result<()> {
        let dir = self.at(name)?;
        fs::create_dir_all(&dir).at(&dir)
    }

    fn rename_folder(&self, name: &str, new_name: &str) -> Result<()> {
        let (from, to) = (self.at(name)?, self.at(new_name)?);
        if name.to_lowercase() != new_name.to_lowercase() && to.exists() {
            return Err(Error::NameTaken(new_name.to_string()));
        }
        fs::rename(&from, &to).at(&from)
    }

    fn delete_folder(&self, name: &str) -> Result<Vec<String>> {
        let dir = self.at(name)?;
        if !dir.is_dir() {
            return Ok(Vec::new());
        }
        // Listed first, then moved: a listing may skip files that go away.
        let mut paths = Vec::new();
        self.note_paths(name, &|_| true, &mut paths)?;
        let mut shelved = Vec::new();
        for path in &paths {
            let moved = self.move_note(&*self.read(path, None)?, ARCHIVE_FOLDER)?;
            shelved.push(format!("{}.md", moved.title));
        }
        // Reached only with every note safely in the archive. Pictures and other
        // files kept in the folder are not ours to destroy.
        if has_files(&dir)? {
            let trash = self.root.join(TRASH_FOLDER);
            fs::create_dir_all(&trash).at(&trash)?;
            fs::rename(&dir, free_path(&trash, name)).at(&dir)?;
        } else {
            fs::remove_dir_all(&dir).at(&dir)?;
        }
        Ok(shelved)
    }

    fn read_text(&self, path: &str) -> Result<String> {
        Ok(read_text(&self.at(path)?)?.unwrap_or_default())
    }

    fn write_text(&self, path: &str, text: &str) -> Result<()> {
        replace_file(&self.at(path)?, text)
    }
}
