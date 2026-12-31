//! The open vault, and the lock in front of it.
use std::{
    fs,
    path::{Path, PathBuf},
    sync::{Arc, Mutex, MutexGuard, PoisonError},
};

#[cfg(desktop)]
use blobnot_core::disk::Disk;
use blobnot_core::{
    attachments::Attachments,
    backup::back_up,
    error::{Error, Result},
    home::{Home, Tabs},
    note::title_of,
    vault::Vault,
};
use chrono::Local;

/// Which vault there is to open, and how.
pub trait Place: Send + Sync {
    fn has_vault(&self, home: &Home) -> Result<bool>;
    fn open(&self, home: &Home) -> Result<Vault>;
}

/// On a PC: a folder the user chose.
#[cfg(desktop)]
struct Folder;

#[cfg(desktop)]
impl Place for Folder {
    fn has_vault(&self, home: &Home) -> Result<bool> {
        Ok(home.vault()?.is_some())
    }

    fn open(&self, home: &Home) -> Result<Vault> {
        let root = PathBuf::from(home.vault()?.unwrap_or_default());
        // A cloud drive that is not there yet must not look like an empty vault.
        if !root.is_dir() {
            return Err(Error::Unreachable(root.display().to_string()));
        }
        Vault::open(Box::new(Disk::new(&root)), &root, None)
    }
}

/// The files attached to the notes of `vault`.
pub fn attachments(vault: &Vault) -> Attachments {
    Attachments::new(Path::new(vault.id()))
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
        Self::with(home, Box::new(Folder))
    }

    pub fn with(home: PathBuf, place: Box<dyn Place>) -> Self {
        Self { home: Home::new(home), place, state: Mutex::default() }
    }

    fn state(&self) -> MutexGuard<'_, State> {
        self.state.lock().unwrap_or_else(PoisonError::into_inner)
    }

    /// The vault to open.
    pub fn vault_id(&self) -> Result<Option<String>> {
        self.home.vault()
    }

    /// How 2.x on a phone showed the list of notes.
    pub fn looks_of_2x(&self) -> Option<serde_json::Value> {
        self.home.looks_of_2x()
    }

    /// Whether there is anything in the vault and version 3 did not open it
    /// yet: a backup comes first then. An error when that cannot be seen, or a
    /// drive that comes back a moment later would be opened without one.
    pub fn needs_backup(&self) -> Result<bool> {
        let Some(id) = self.home.vault()? else { return Ok(false) };
        if self.home.was_opened(&id)? {
            return Ok(false);
        }
        let mut items = fs::read_dir(&id).map_err(|_| Error::Unreachable(id))?;
        Ok(items.next().is_some())
    }

    /// Packs the vault into a new archive in `to`. It need not be open.
    pub fn back_up(&self, to: &Path, progress: impl FnMut(f64)) -> Result<PathBuf> {
        let open = self.state().vault.clone();
        if let Some(vault) = open {
            vault.flush()?;
        }
        let id = self.home.vault()?.unwrap_or_default();
        back_up(Path::new(&id), to, Local::now().naive_local(), progress)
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
        if !self.home.was_opened(vault.id())? {
            // When that is lost, a backup is only offered once more.
            let _ = self.home.set_opened(vault.id());
        }
        vault.restore_tabs(self.home.tabs(vault.id()));
        state.saved_tabs = vault.tabs();
        state.vault = Some(vault.clone());
        Ok(Some(vault))
    }

    /// Goes on with the vault `id` and closes the one open until now.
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
        fs::create_dir_all(dir.path().join("vault/Work")).unwrap();
        fs::write(dir.path().join("vault/A.md"), "a").unwrap();
        fs::write(dir.path().join("vault/Work/B.md"), "b").unwrap();
        let session = Session::new(dir.path().join("home"));
        (dir, session)
    }

    fn choose(session: &Session, folder: PathBuf) {
        session.use_vault(folder.to_str().unwrap()).unwrap();
    }

    #[test]
    fn a_vault_is_backed_up_before_it_is_opened_for_the_first_time() {
        let (dir, session) = session();
        assert!(!session.has_vault().unwrap() && !session.needs_backup().unwrap() && session.vault().is_err());
        choose(&session, dir.path().join("vault"));
        assert!(session.has_vault().unwrap() && session.needs_backup().unwrap());
        let archive = session.back_up(dir.path(), |_| ()).unwrap();
        assert!(archive.is_file() && session.needs_backup().unwrap(), "not opened yet");
        assert_eq!(fs::read_dir(dir.path().join("vault")).unwrap().count(), 2, "nothing is added to the vault");
        session.vault().unwrap().unwrap();
        assert!(!session.needs_backup().unwrap());
        assert!(!Session::new(dir.path().join("home")).needs_backup().unwrap());
    }

    #[test]
    fn a_new_folder_needs_no_backup_later_either() {
        let (dir, session) = session();
        fs::create_dir(dir.path().join("new")).unwrap();
        choose(&session, dir.path().join("new"));
        assert!(!session.needs_backup().unwrap());
        let vault = session.vault().unwrap().unwrap();
        vault.create_note("First", "", Some("text")).unwrap();
        assert!(dir.path().join("new/First.md").is_file() && !session.needs_backup().unwrap());
    }

    #[test]
    fn a_vault_that_is_away_is_not_taken_for_an_empty_one() {
        let (dir, session) = session();
        let away = dir.path().join("away");
        choose(&session, away.clone());
        assert!(session.needs_backup().is_err());
        assert!(session.vault().is_err() && session.back_up(dir.path(), |_| ()).is_err());
        assert!(!away.exists());
    }

    #[test]
    fn nothing_is_given_before_the_password() {
        let (dir, session) = session();
        choose(&session, dir.path().join("vault"));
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
        choose(&session, dir.path().join("vault"));
        let vault = session.vault().unwrap().unwrap();
        vault.select("Work/B.md", blobnot_core::moment::Moment::now()).unwrap();
        session.save_tabs(&vault);
        let next = Session::new(dir.path().join("home"));
        assert_eq!(next.vault().unwrap().unwrap().tabs(), vault.tabs());
    }

    #[test]
    fn text_typed_in_a_note_that_went_away_is_kept() {
        let (dir, session) = session();
        choose(&session, dir.path().join("vault"));
        let vault = session.vault().unwrap().unwrap();
        let file = dir.path().join("vault/Work/B.md");
        fs::remove_file(&file).unwrap();
        vault.reload().unwrap();
        assert_eq!(save_note(&vault, "Work/B.md", "b", "b, typed").unwrap(), "Work/B.md");
        assert_eq!(fs::read_to_string(file).unwrap(), "b, typed");
    }
}
