//! The open vault, and the lock in front of it.
use std::{
    fs,
    path::{Path, PathBuf},
    sync::{Arc, Mutex, MutexGuard, PoisonError},
};

#[cfg(desktop)]
use blobnot_core::disk::Disk;
use blobnot_core::{
    attachments::{self, Attachments},
    backup::back_up,
    error::{Error, Result},
    home::{Home, Tabs},
    note::title_of,
    vault::Vault,
    vault_copy::{copy_attachments, copy_vault},
};
use chrono::Local;

/// The folder of the copy. No other vault can be opened by this version on a PC.
const COPY_FOLDER: &str = "vault-copy";

/// Which vault there is to open, and how.
pub trait Place: Send + Sync {
    fn has_vault(&self, home: &Home) -> Result<bool>;
    fn open(&self, home: &Home) -> Result<Vault>;
}

/// On a PC: the copy in the program's own folder.
#[cfg(desktop)]
struct Copy;

#[cfg(desktop)]
impl Place for Copy {
    fn has_vault(&self, home: &Home) -> Result<bool> {
        Ok(home.dir().join(COPY_FOLDER).is_dir())
    }

    fn open(&self, home: &Home) -> Result<Vault> {
        let root = home.dir().join(COPY_FOLDER);
        if !root.is_dir() {
            return Err(Error::Unreachable(root.display().to_string()));
        }
        Vault::open(Box::new(Disk::new(&root)), &root, None)
    }
}

pub struct Session {
    home: Home,
    place: Box<dyn Place>,
    state: Mutex<State>,
}

#[derive(Default)]
struct State {
    is_unlocked: bool,
    vault: Option<Arc<Vault>>,
    saved_tabs: Tabs,
}

impl Session {
    #[cfg(desktop)]
    pub fn new(home: PathBuf) -> Self {
        Self::with(home, Box::new(Copy))
    }

    pub fn with(home: PathBuf, place: Box<dyn Place>) -> Self {
        Self { home: Home::new(home), place, state: Mutex::default() }
    }

    fn state(&self) -> MutexGuard<'_, State> {
        self.state.lock().unwrap_or_else(PoisonError::into_inner)
    }

    fn copy_path(&self) -> PathBuf {
        self.home.dir().join(COPY_FOLDER)
    }

    /// The files attached to the notes of the copy.
    pub fn attachments(&self) -> Attachments {
        Attachments::new(&self.copy_path())
    }

    /// Whether the copy was made without the attachments of the vault in
    /// `from`, as the first copies were.
    pub fn lacks_attachments(&self, from: &Path) -> bool {
        let has = |vault: &Path| vault.join(attachments::FOLDER).is_dir();
        self.copy_path().is_dir() && has(from) && !has(&self.copy_path())
    }

    /// Brings the attachments of the vault in `from`, which is only read.
    pub fn copy_attachments(&self, from: &Path) -> Result<usize> {
        copy_attachments(from, &self.copy_path())
    }

    /// Packs the copy into a new archive in `to`.
    pub fn back_up(&self, to: &Path, progress: impl FnMut(f64)) -> Result<PathBuf> {
        back_up(&self.copy_path(), to, Local::now().naive_local(), progress)
    }

    pub fn has_vault(&self) -> Result<bool> {
        self.place.has_vault(&self.home)
    }

    pub fn has_password(&self) -> Result<bool> {
        self.home.has_password()
    }

    /// Whether the password is still to be asked for.
    pub fn is_locked(&self) -> Result<bool> {
        Ok(!self.state().is_unlocked && self.home.has_password()?)
    }

    pub fn unlock(&self, password: &str) -> Result<bool> {
        let is_right = self.home.is_password(password)?;
        if is_right {
            self.state().is_unlocked = true;
        }
        Ok(is_right)
    }

    /// False when `current` is not the password now.
    pub fn set_password(&self, current: &str, new: &str) -> Result<bool> {
        let is_right = self.home.is_password(current)?;
        if is_right {
            self.home.set_password(new)?;
            self.state().is_unlocked = true;
        }
        Ok(is_right)
    }

    /// The vault, opened with the tabs of the last session when it is not yet.
    /// `None` while the password was not given.
    pub fn vault(&self) -> Result<Option<Arc<Vault>>> {
        if self.is_locked()? {
            return Ok(None);
        }
        let mut state = self.state();
        if let Some(vault) = &state.vault {
            return Ok(Some(vault.clone()));
        }
        let vault = Arc::new(self.place.open(&self.home)?);
        vault.restore_tabs(self.home.tabs(vault.id()));
        state.saved_tabs = vault.tabs();
        state.vault = Some(vault.clone());
        Ok(Some(vault))
    }

    /// Makes the copy from the vault in `from`, which is only read, and closes
    /// the one open until now.
    pub fn copy_vault(&self, from: &Path) -> Result<usize> {
        let mut state = self.state();
        if let Some(vault) = &state.vault {
            vault.flush()?;
        }
        let count = copy_vault(from, &self.copy_path())?;
        state.vault = None;
        Ok(count)
    }

    /// Goes on with the vault `id` and closes the one open until now.
    #[cfg_attr(not(target_os = "android"), allow(dead_code))]
    pub fn use_vault(&self, id: &str) -> Result<()> {
        let mut state = self.state();
        if let Some(vault) = &state.vault {
            vault.flush()?;
        }
        self.home.set_vault(id)?;
        state.vault = None;
        Ok(())
    }

    /// Remembers the open tabs when they changed.
    pub fn save_tabs(&self, vault: &Vault) {
        let mut state = self.state();
        let tabs = vault.tabs();
        // Lost tabs are not worth a message; the next change tries again.
        if tabs != state.saved_tabs && self.home.save_tabs(vault.id(), &tabs).is_ok() {
            state.saved_tabs = tabs;
        }
    }

    /// The vault 2.x opened last, to offer it for the copy.
    pub fn last_vault_of_2x(user_dir: &Path) -> Option<String> {
        let text = fs::read_to_string(user_dir.join(".bloknot/settings.json")).ok()?;
        let settings: serde_json::Value = serde_json::from_str(&text).ok()?;
        let vault = settings.get("vault")?.as_str()?;
        Path::new(vault).is_dir().then(|| vault.to_string())
    }
}

/// Takes in what was typed over `base` in the note at `path`; gives the path it
/// has now. A note that went away meanwhile is made again.
pub fn take_text(vault: &Vault, path: &str, base: &str, body: &str) -> Result<String> {
    match vault.edit_from(path, base, body) {
        Err(Error::NoNote(_)) => {
            let folder = path.rsplit_once('/').map_or("", |(folder, _)| folder);
            Ok(vault.create_note(title_of(path), folder, Some(body))?.path.clone())
        }
        result => result.map(|()| path.to_string()),
    }
}

/// [`take_text`], and writes it. When only the write fails, the text is safe in
/// the vault: see its `save_error`.
pub fn save_note(vault: &Vault, path: &str, base: &str, body: &str) -> Result<String> {
    let path = take_text(vault, path, base, body)?;
    let _ = vault.flush();
    Ok(path)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn session() -> (tempfile::TempDir, Session) {
        let dir = tempfile::tempdir().unwrap();
        fs::create_dir_all(dir.path().join("real/Work")).unwrap();
        fs::write(dir.path().join("real/A.md"), "a").unwrap();
        fs::write(dir.path().join("real/Work/B.md"), "b").unwrap();
        let session = Session::new(dir.path().join("home"));
        (dir, session)
    }

    #[test]
    fn only_the_copy_is_opened_and_written() {
        let (dir, session) = session();
        assert!(session.vault().is_err() && !session.has_vault().unwrap());
        assert_eq!(session.copy_vault(&dir.path().join("real")), Ok(2));
        let vault = session.vault().unwrap().unwrap();
        save_note(&vault, "A.md", "a", "a, typed").unwrap();
        assert_eq!(fs::read_to_string(dir.path().join("real/A.md")).unwrap(), "a");
        assert_eq!(fs::read_to_string(dir.path().join("home/vault-copy/A.md")).unwrap(), "a, typed");
    }

    #[test]
    fn nothing_is_given_before_the_password() {
        let (dir, session) = session();
        session.copy_vault(&dir.path().join("real")).unwrap();
        assert!(session.set_password("", "secret").unwrap());
        let next = Session::new(dir.path().join("home"));
        assert!(next.vault().unwrap().is_none());
        assert!(!next.unlock("wrong").unwrap() && next.vault().unwrap().is_none());
        assert!(!next.set_password("wrong", "").unwrap() && next.is_locked().unwrap());
        assert!(next.unlock("secret").unwrap() && next.vault().unwrap().is_some());
    }

    #[test]
    fn tabs_come_back_at_the_next_start() {
        let (dir, session) = session();
        session.copy_vault(&dir.path().join("real")).unwrap();
        let vault = session.vault().unwrap().unwrap();
        vault.select("Work/B.md", blobnot_core::moment::Moment::now()).unwrap();
        session.save_tabs(&vault);
        let next = Session::new(dir.path().join("home"));
        assert_eq!(next.vault().unwrap().unwrap().tabs(), vault.tabs());
    }

    #[test]
    fn text_typed_in_a_note_that_went_away_is_kept() {
        let (dir, session) = session();
        session.copy_vault(&dir.path().join("real")).unwrap();
        let vault = session.vault().unwrap().unwrap();
        let file = dir.path().join("home/vault-copy/Work/B.md");
        fs::remove_file(&file).unwrap();
        vault.reload().unwrap();
        assert_eq!(save_note(&vault, "Work/B.md", "b", "b, typed").unwrap(), "Work/B.md");
        assert_eq!(fs::read_to_string(file).unwrap(), "b, typed");
    }
}
