//! Boards: notes and short texts laid out as cards with arrows between them.
//! Each is a `.canvas` file in the vault's folder, in the open JSON Canvas
//! format (jsoncanvas.org), and 2.x takes no notice of it.
use std::{
    fs, io,
    path::{Path, PathBuf},
};

use chrono::NaiveDateTime;
use serde::Serialize;
use serde_json::{Value, ser::PrettyFormatter};

use crate::{
    backend::{TRASH_FOLDER, by_name},
    error::{At, Error, Result},
    safe_file::{create_free, free_path, read_text, replace_file},
    text::clean_title,
};

const END: &str = ".canvas";

/// Whether a file of this name is a board.
pub fn is_board_name(name: &str) -> bool {
    !name.starts_with('.') && name.to_lowercase().ends_with(END)
}

fn stem(path: &Path) -> String {
    path.file_stem().unwrap_or_default().to_string_lossy().into_owned()
}

fn no_board(name: &str) -> Error {
    Error::BadName(name.to_string())
}

/// The board in `text`, or `None` when it is something else.
fn board_in(text: &str) -> Option<Value> {
    let board: Value = serde_json::from_str(text).ok()?;
    board.get("nodes")?.is_array().then_some(board)
}

/// Points the cards of the note or folder at `from` to `to`; false when there are none.
fn point_to(board: &mut Value, from: &str, to: &str) -> bool {
    let inside = format!("{from}/");
    let mut is_changed = false;
    for card in board["nodes"].as_array_mut().into_iter().flatten() {
        let Some(file) = card.get("file").and_then(Value::as_str) else { continue };
        let moved = if file == from {
            Some(to.to_string())
        } else {
            file.strip_prefix(&inside).map(|rest| format!("{to}/{rest}"))
        };
        if let Some(moved) = moved {
            card["file"] = moved.into();
            is_changed = true;
        }
    }
    is_changed
}

/// Indented by tabs, as the page and other programs write it.
fn written(board: &Value) -> String {
    let mut bytes = Vec::new();
    let mut to = serde_json::Serializer::with_formatter(&mut bytes, PrettyFormatter::with_indent(b"\t"));
    board.serialize(&mut to).expect("JSON is written to memory");
    String::from_utf8(bytes).expect("JSON is UTF-8")
}

/// The boards of a vault on this computer.
pub struct Boards {
    dir: PathBuf,
}

impl Boards {
    pub fn new(vault: &Path) -> Self {
        Self { dir: vault.to_path_buf() }
    }

    /// Where the board `name` lies; a name that leads out is refused.
    fn path(&self, name: &str) -> Result<PathBuf> {
        let is_bad = name.is_empty() || name.starts_with('.') || name.contains(['/', '\\', ':', '\0']);
        if is_bad { Err(no_board(name)) } else { Ok(self.dir.join(format!("{name}{END}"))) }
    }

    pub fn list(&self) -> Result<Vec<String>> {
        let mut names = Vec::new();
        for item in fs::read_dir(&self.dir).at(&self.dir)? {
            let path = item.at(&self.dir)?.path();
            if is_board_name(&path.file_name().unwrap_or_default().to_string_lossy()) {
                names.push(stem(&path));
            }
        }
        Ok(by_name(names))
    }

    pub fn read(&self, name: &str) -> Result<String> {
        read_text(&self.path(name)?)?.ok_or_else(|| no_board(name))
    }

    /// Writes the board made from the text `base`. When its file holds another
    /// text by now, that one is kept as a board of its own, whose name is given.
    pub fn save(&self, name: &str, base: &str, text: &str, now: NaiveDateTime) -> Result<Option<String>> {
        let path = self.path(name)?;
        board_in(text).ok_or_else(|| no_board(name))?;
        let there = read_text(&path)?;
        if there.as_deref() == Some(text) {
            return Ok(None);
        }
        let copy = match there.filter(|there| there != base) {
            Some(other) => Some(self.keep_beside(name, &other, now)?),
            None => None,
        };
        replace_file(&path, text)?;
        Ok(copy)
    }

    /// Keeps `text`, which someone else put in the board `name`; gives the name it has now.
    fn keep_beside(&self, name: &str, text: &str, now: NaiveDateTime) -> Result<String> {
        let start = format!("{name} (conflict ");
        // Trying a failed save again must not make more copies.
        for copy in self.list()?.into_iter().filter(|copy| copy.starts_with(&start)) {
            if self.read(&copy)? == text {
                return Ok(copy);
            }
        }
        let (copy, _) = create_free(&self.dir, &format!("{start}{}){END}", now.format("%Y-%m-%d %H-%M")))?;
        replace_file(&copy, text)?;
        Ok(stem(&copy))
    }

    /// A name for a board, as a file can have it.
    fn clean(wanted: &str) -> Result<String> {
        let name = clean_title(wanted);
        if name.is_empty() || name.starts_with('.') { Err(no_board(wanted)) } else { Ok(name) }
    }

    /// Makes an empty board; gives its name, with a number when it was taken.
    pub fn create(&self, wanted: &str) -> Result<String> {
        let (path, _) = create_free(&self.dir, &format!("{}{END}", Self::clean(wanted)?))?;
        replace_file(&path, "{\n\t\"nodes\": [],\n\t\"edges\": []\n}")?;
        Ok(stem(&path))
    }

    /// Gives the new name.
    pub fn rename(&self, name: &str, wanted: &str) -> Result<String> {
        let (from, new_name) = (self.path(name)?, Self::clean(wanted)?);
        let to = self.path(&new_name)?;
        // Letter case does not make another name: the vault is shared with Windows.
        let is_same = |other: &String| other != name && other.to_lowercase() == new_name.to_lowercase();
        if self.list()?.iter().any(is_same) {
            return Err(Error::NameTaken(new_name));
        }
        fs::rename(&from, &to).at(&from)?;
        Ok(new_name)
    }

    /// Puts the board in the trash; gives its name there.
    pub fn trash(&self, name: &str) -> Result<String> {
        self.shift(&self.path(name)?, &self.dir.join(TRASH_FOLDER))
    }

    /// Takes the board `name` out of the trash; gives the name it gets.
    pub fn restore(&self, name: &str) -> Result<String> {
        let trash = Self::new(&self.dir.join(TRASH_FOLDER));
        self.shift(&trash.path(name)?, &self.dir)
    }

    fn shift(&self, from: &Path, dir: &Path) -> Result<String> {
        if !from.is_file() {
            return Err(Error::Io { path: from.display().to_string(), cause: io::ErrorKind::NotFound.to_string() });
        }
        fs::create_dir_all(dir).at(dir)?;
        let to = free_path(dir, &from.file_name().unwrap_or_default().to_string_lossy());
        fs::rename(from, &to).at(from)?;
        Ok(stem(&to))
    }

    /// The note or folder at `from` is at `to` now: its cards go with it. Boards
    /// that cannot be understood are left as they are.
    pub fn follow(&self, from: &str, to: &str) -> Result<()> {
        if from == to {
            return Ok(());
        }
        for name in self.list()? {
            let path = self.path(&name)?;
            let Some(mut board) = read_text(&path)?.and_then(|text| board_in(&text)) else { continue };
            if point_to(&mut board, from, to) {
                replace_file(&path, &written(&board))?;
            }
        }
        Ok(())
    }
}
