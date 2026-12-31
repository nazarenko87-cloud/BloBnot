//! Making, renaming and moving notes and folders.
use std::sync::Arc;

use regex::{Captures, Regex, escape};

use super::{State, Vault};
use crate::{
    backend::RESERVED_FOLDERS,
    error::{Error, Result},
    note::Note,
    small_files::lock,
    text::{clean_title, cut, trim},
};

/// Longest title made of a text's first line, in UTF-16 units.
const MAX_DERIVED: usize = 60;

/// A name for a folder of notes; `None` when nothing is left of `wanted`.
fn folder_name(wanted: &str) -> Result<Option<String>> {
    let name = clean_title(wanted);
    let is_kept = name.starts_with('.') || RESERVED_FOLDERS.contains(&name.to_lowercase().as_str());
    if is_kept { Err(Error::BadName(name)) } else { Ok(Some(name).filter(|n| !n.is_empty())) }
}

impl Vault {
    /// Makes a note of a text written in one go. Without a title it is called
    /// after its first line. `None` when nothing was written.
    pub fn quick_note(&self, title: &str, text: &str, folder: &str) -> Result<Option<Arc<Note>>> {
        let text = text.trim_end();
        let first = text.trim_start().lines().next().unwrap_or_default();
        let wanted =
            Some(title.trim()).filter(|t| !t.is_empty()).unwrap_or_else(|| cut(first, MAX_DERIVED).unwrap_or(first));
        if wanted.trim().is_empty() {
            return Ok(None);
        }
        // Settled first, so that the heading is the name of the file.
        let title = self.state().free_title(wanted, folder);
        let body = (!text.is_empty()).then(|| format!("# {title}\n\n{text}\n"));
        self.create_note(&title, folder, body.as_deref()).map(Some)
    }

    /// Makes a note in `folder` ('' is the root) and shows it. It gets another
    /// title rather than replace a note that is there.
    pub fn create_note(&self, title: &str, folder: &str, body: Option<&str>) -> Result<Arc<Note>> {
        let _writes = lock(&self.writes);
        let title = self.state().free_title(title, folder);
        let note = Arc::new(self.backend.create(&title, folder, body)?);
        {
            let mut state = self.state();
            state.put(note.clone());
            state.show(&note);
            state.created = Some(note.path.clone());
        }
        self.save_records(false);
        Ok(note)
    }

    /// Makes a note of a template; its heading becomes the title of the note.
    pub fn create_from(&self, template: &Note, title: &str, folder: &str) -> Result<Arc<Note>> {
        // Settled first, so that the heading is the name of the file.
        let title = self.state().free_title(title, folder);
        let heading = format!("# {}", template.title);
        let mut is_named = false;
        let named = |line: &str| {
            if is_named || trim(line) != heading {
                return line.to_string();
            }
            is_named = true;
            line.replacen(&heading, &format!("# {title}"), 1)
        };
        let body: String = template.body.split_inclusive('\n').map(named).collect();
        self.create_note(&title, folder, Some(&body))
    }

    /// Renames a note's file, its `# Title` line and the `[[links]]` to it.
    /// `None` when `wanted` is empty or already its title.
    pub fn rename_note(&self, path: &str, wanted: &str) -> Result<Option<Arc<Note>>> {
        // The list may be an old one: a name can be taken without it knowing.
        let _reloads = lock(&self.reloads);
        let wanted = clean_title(wanted);
        let (from, to) = {
            let writes = lock(&self.writes);
            let _ = self.write_pending(&writes);
            let note = self.note(path).ok_or_else(|| Error::NoNote(path.to_string()))?;
            if wanted.is_empty() || wanted == note.title {
                return Ok(None);
            }
            let is_case_only = wanted.to_lowercase() == note.title_lower();
            let title = if is_case_only { wanted } else { self.state().free_title(&wanted, note.folder()) };
            let renamed = self.backend.rename(&note, &title)?;
            // From here on the old path must not be written to, whatever fails.
            let to = (renamed.path.clone(), renamed.title.clone());
            self.state().move_note(path, renamed);
            self.files.copy_note(&note.title, &to.1);
            self.forget_title(&note.title);
            (note.title.clone(), to)
        };
        let (path, title) = to;
        self.rename_heading(&path, &from, &title);
        self.relink(&from, &title, &path);
        // A failed write is kept for the next try, as any other edit.
        let _ = self.flush();
        self.save_records(true);
        Ok(self.note(&path))
    }

    /// Drops the records of a title once no note has it: they are kept by title,
    /// and one in another folder may still need them.
    pub(super) fn forget_title(&self, title: &str) {
        let is_used = self.state().notes.iter().any(|n| n.title == title);
        if !is_used {
            self.files.forget_note(title);
        }
    }

    fn rename_heading(&self, path: &str, from: &str, to: &str) {
        let Some(note) = self.note(path) else { return };
        let (first, rest) = note.body.split_once('\n').map_or((&note.body[..], None), |(f, r)| (f, Some(r)));
        if trim(first) == format!("# {from}") {
            let end = rest.map_or(String::new(), |r| format!("\n{r}"));
            self.state().edit(path, format!("# {to}{end}"));
        }
    }

    /// Points `[[from]]`, `[[from|alias]]` and `[[from#heading]]` at `to` in
    /// all notes but the one at `skip`.
    fn relink(&self, from: &str, to: &str, skip: &str) {
        let pattern = format!(r"(?i)\[\[\s*{}\s*([\]|#])", escape(from));
        let link = Regex::new(&pattern).expect("an escaped title is a valid pattern");
        let target = from.to_lowercase();
        let linking = self.notes().into_iter().filter(|n| n.path != skip && n.link_keys().contains(&target));
        for note in linking {
            let Some(note) = self.refresh(&note.path) else { continue };
            let body = link.replace_all(&note.body, |m: &Captures| format!("[[{to}{}", &m[1]));
            let mut state = self.state();
            state.edit(&note.path, body.into_owned());
            // The open note may be one of them.
            state.reload_count += 1;
        }
    }

    /// Moves a note into `folder` ('' is the root). With its name taken there
    /// it becomes "Title (1)".
    pub fn move_note(&self, path: &str, folder: &str) -> Result<Arc<Note>> {
        let _reloads = lock(&self.reloads);
        let writes = lock(&self.writes);
        // The last words typed go along; unsaved ones follow in memory.
        let _ = self.write_pending(&writes);
        let note = self.note(path).ok_or_else(|| Error::NoNote(path.to_string()))?;
        if note.folder() == folder {
            return Ok(note);
        }
        let moved = self.backend.move_note(&note, folder)?;
        let to = moved.path.clone();
        self.files.copy_note(&note.title, &moved.title);
        self.state().move_note(path, moved);
        self.forget_title(&note.title);
        drop(writes);
        self.save_records(true);
        self.note(&to).ok_or(Error::NoNote(to))
    }

    /// Makes a folder; gives its name, which is that of the folder already
    /// there when they differ in letter case only.
    pub fn create_folder(&self, wanted: &str) -> Result<String> {
        let name = folder_name(wanted)?.ok_or_else(|| Error::BadName(wanted.to_string()))?;
        self.backend.create_folder(&name)?;
        let folders = self.backend.list_folders()?;
        let made = folders.iter().find(|f| f.to_lowercase() == name.to_lowercase()).cloned();
        self.state().folders = folders;
        made.ok_or(Error::BadName(name))
    }

    /// False when `wanted` is empty or already the folder's name.
    pub fn rename_folder(&self, name: &str, wanted: &str) -> Result<bool> {
        let Some(new_name) = folder_name(wanted)?.filter(|n| n != name) else { return Ok(false) };
        let _reloads = lock(&self.reloads);
        let writes = lock(&self.writes);
        let _ = self.write_pending(&writes);
        let is_same = |f: &String| f != name && f.to_lowercase() == new_name.to_lowercase();
        if self.state().folders.iter().any(is_same) {
            return Err(Error::NameTaken(new_name));
        }
        self.backend.rename_folder(name, &new_name)?;
        {
            let mut state = self.state();
            let inside: Vec<Arc<Note>> = state.notes.iter().filter(|n| n.folder() == name).cloned().collect();
            for note in inside {
                let path = format!("{new_name}{}", &note.path[name.len()..]);
                state.move_note(&note.path, note.at_path(path));
            }
            let State { order, folders, .. } = &mut *state;
            for folder in order.iter_mut().chain(folders).filter(|f| *f == name) {
                folder.clone_from(&new_name);
            }
        }
        self.files.folder_colours.rename(name, &new_name);
        drop(writes);
        // The folder has its new name whatever becomes of these: the next
        // change or refresh saves and reads them again.
        let _ = self.save_order();
        let _ = self.files.folder_colours.sync();
        let _ = self.reload_now();
        Ok(true)
    }

    fn save_order(&self) -> Result<()> {
        self.files.write_order(|| self.state().order.clone())
    }

    /// Puts the folder at place `from` in the list to place `to`.
    pub fn reorder_folders(&self, from: usize, to: usize) -> Result<()> {
        let mut folders = self.folders();
        if from >= folders.len() || to >= folders.len() {
            return Ok(());
        }
        let moved = folders.remove(from);
        folders.insert(to, moved);
        self.state().order = folders;
        self.save_order()
    }

    /// Deletes a folder; its notes go to the archive.
    pub fn delete_folder(&self, name: &str) -> Result<()> {
        let _reloads = lock(&self.reloads);
        let writes = lock(&self.writes);
        self.write_pending(&writes)?;
        let shelved = self.backend.delete_folder(name);
        drop(writes);
        if let Ok(names) = &shelved {
            self.remember_origins(super::Shelf::Archive, names, name);
            self.files.folder_colours.set(name, None);
            self.state().order.retain(|f| f != name);
            // A refresh takes the order from the file; one that cannot be
            // written now only keeps a name that is not shown.
            let _ = self.save_order();
        }
        // After a failure too: some notes may be in the archive already, and
        // the list must show what is really left.
        let reloaded = self.reload_now();
        shelved.and(reloaded)
    }
}
