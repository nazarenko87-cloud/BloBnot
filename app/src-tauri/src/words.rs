//! What went wrong, as the page tells it. The page has the translations: it
//! gets the English text, which is their key, and what to fill in.
use std::{collections::BTreeMap, fmt};

use blobnot_core::error::Error;
use serde::Serialize;

#[derive(Debug, Serialize)]
pub struct Problem {
    text: &'static str,
    values: BTreeMap<&'static str, String>,
}

impl Problem {
    pub fn new(text: &'static str) -> Self {
        Self { text, values: BTreeMap::new() }
    }

    pub fn with(mut self, name: &'static str, value: impl fmt::Display) -> Self {
        self.values.insert(name, value.to_string());
        self
    }

    /// Something no one planned for, in the words of the system.
    pub fn other(cause: impl fmt::Display) -> Self {
        Self::new("Something went wrong: {error}").with("error", cause)
    }
}

impl From<&Error> for Problem {
    fn from(error: &Error) -> Self {
        match error {
            Error::Io { path, cause } => {
                Self::new("The file is not available: {path} ({cause})").with("path", path).with("cause", cause)
            }
            Error::NameTaken(name) => Self::new("\"{name}\" already exists").with("name", name),
            Error::Unreachable(path) => Self::new("The vault folder is not available: {path}").with("path", path),
            Error::NoNote(path) => Self::new("The note is not on the disk: {path}").with("path", path),
            Error::BadName(name) => Self::new("This name cannot be used: {name}").with("name", name),
            Error::NotSaved(title) => Self::new("The text of \"{title}\" is not saved yet").with("title", title),
        }
    }
}

impl From<Error> for Problem {
    fn from(error: Error) -> Self {
        Self::from(&error)
    }
}
