use std::{io, path::Path};

#[derive(Clone, Debug, PartialEq, thiserror::Error)]
pub enum Error {
    /// A file or folder could not be read or written: locked by a sync client,
    /// no network, no permission.
    #[error("{path}: {cause}")]
    Io { path: String, cause: String },
    #[error("\"{0}\" already exists")]
    NameTaken(String),
    #[error("the vault folder is not reachable: {0}")]
    Unreachable(String),
    #[error("there is no note {0}")]
    NoNote(String),
    #[error("\"{0}\" cannot be a name in the vault")]
    BadName(String),
    /// Going on would throw away text that is not in its file yet.
    #[error("\"{0}\" is not saved yet")]
    NotSaved(String),
}

pub type Result<T> = std::result::Result<T, Error>;

/// Says which file an [`io::Error`] is about.
pub(crate) trait At<T> {
    fn at(self, path: &Path) -> Result<T>;
}

impl<T> At<T> for io::Result<T> {
    fn at(self, path: &Path) -> Result<T> {
        self.map_err(|e| Error::Io { path: path.display().to_string(), cause: e.to_string() })
    }
}
