//! The program's own folder on this PC: the launch password and the open
//! tabs. None of it travels with the vault.
use std::path::{Path, PathBuf};
use std::sync::Mutex;

use base64::{Engine, engine::general_purpose::STANDARD};
use serde::{Deserialize, Serialize};
use serde_json::{Map, Value, json};
use sha1::Sha1;
use sha2::{Digest, Sha256};

use crate::error::{Error, Result};
use crate::safe_file::{read_json, read_object_leniently, replace_file};
use crate::small_files::lock;

const SALT: &str = "pwSalt";
const HASH: &str = "pwHash";
const VAULT: &str = "vault";
const OPENED: &str = "openedBy3";
/// So much of a vault's hash names the folder of its small files.
const KEY_LENGTH: usize = 16;
const SALT_BYTES: usize = 16;

/// Notes open as tabs, by path.
#[derive(Clone, Debug, Default, PartialEq, Serialize, Deserialize)]
pub struct Tabs {
    pub open: Vec<String>,
    pub current: Option<String>,
}

pub struct Home {
    dir: PathBuf,
    /// Held while one of the files is read and written back.
    files: Mutex<()>,
}

fn hex(digest: &[u8]) -> String {
    digest.iter().map(|byte| format!("{byte:02x}")).collect()
}

/// As 2.x keeps it: SHA-256 of the salt's text and the password.
fn hash_of(password: &str, salt: &str) -> String {
    hex(&Sha256::new().chain_update(salt).chain_update(password).finalize())
}

fn new_salt() -> Result<String> {
    let mut bytes = [0; SALT_BYTES];
    getrandom::fill(&mut bytes).map_err(|e| Error::Io { path: "random numbers".into(), cause: e.to_string() })?;
    Ok(STANDARD.encode(bytes))
}

impl Home {
    pub fn new(dir: impl Into<PathBuf>) -> Self {
        Self { dir: dir.into(), files: Mutex::default() }
    }

    pub fn dir(&self) -> &Path {
        &self.dir
    }

    fn settings_path(&self) -> PathBuf {
        self.dir.join("settings.json")
    }

    fn tabs_path(&self) -> PathBuf {
        self.dir.join("tabs.json")
    }

    /// The vault opened last.
    pub fn vault(&self) -> Result<Option<String>> {
        let settings = read_object_leniently(&self.settings_path())?;
        Ok(settings.get(VAULT).and_then(Value::as_str).map(str::to_string))
    }

    pub fn set_vault(&self, id: &str) -> Result<()> {
        let _files = lock(&self.files);
        let mut settings = read_object_leniently(&self.settings_path())?;
        settings.insert(VAULT.into(), id.into());
        replace_file(&self.settings_path(), &Value::Object(settings).to_string())
    }

    /// Whether version 3 has opened the vault `id` before.
    pub fn was_opened(&self, id: &str) -> Result<bool> {
        let settings = read_object_leniently(&self.settings_path())?;
        let opened = settings.get(OPENED).and_then(Value::as_array);
        Ok(opened.is_some_and(|ids| ids.iter().any(|known| known == id)))
    }

    pub fn set_opened(&self, id: &str) -> Result<()> {
        let _files = lock(&self.files);
        let mut settings = read_object_leniently(&self.settings_path())?;
        let mut opened = settings.get(OPENED).and_then(Value::as_array).cloned().unwrap_or_default();
        opened.push(id.into());
        settings.insert(OPENED.into(), opened.into());
        replace_file(&self.settings_path(), &Value::Object(settings).to_string())
    }

    /// Where a phone keeps the small files of the vault `id`: Android gives no
    /// plain files in the vault's own folder. The place is the one of 2.x.
    pub fn small_files_of(&self, id: &str) -> PathBuf {
        let key = hex(&Sha1::digest(id.as_bytes()));
        self.dir.join("vaults").join(&key[..KEY_LENGTH])
    }

    /// Salt and hash. A settings file that is there but cannot be read is an
    /// error: it must never look like "no password".
    fn password(&self) -> Result<Option<(String, String)>> {
        let settings = read_object_leniently(&self.settings_path())?;
        let text = |key: &str| settings.get(key)?.as_str().map(str::to_string);
        Ok(text(SALT).zip(text(HASH)).filter(|(_, hash)| !hash.is_empty()))
    }

    pub fn has_password(&self) -> Result<bool> {
        Ok(self.password()?.is_some())
    }

    /// Whether `password` opens the program; any does when none is set.
    pub fn is_password(&self, password: &str) -> Result<bool> {
        Ok(self.password()?.is_none_or(|(salt, hash)| hash_of(password, &salt) == hash))
    }

    /// Sets the launch password; an empty one takes it off.
    pub fn set_password(&self, password: &str) -> Result<()> {
        let _files = lock(&self.files);
        let mut settings = read_object_leniently(&self.settings_path())?;
        settings.shift_remove(SALT);
        settings.shift_remove(HASH);
        if !password.is_empty() {
            let salt = new_salt()?;
            settings.insert(HASH.into(), hash_of(password, &salt).into());
            settings.insert(SALT.into(), salt.into());
        }
        replace_file(&self.settings_path(), &Value::Object(settings).to_string())
    }

    /// The tabs left open in `vault`.
    pub fn tabs(&self, vault: &str) -> Tabs {
        // Not worth a word when lost: the vault opens at its first note.
        let all = read_json(&self.tabs_path()).ok().flatten();
        let tabs = all.and_then(|all| serde_json::from_value::<Tabs>(all.get(vault)?.clone()).ok()).unwrap_or_default();
        // 2.x wrote whole paths.
        let inside = |path: String| match Path::new(&path).strip_prefix(vault) {
            Ok(rest) => rest.iter().map(|part| part.to_string_lossy()).collect::<Vec<_>>().join("/"),
            Err(_) => path,
        };
        Tabs { open: tabs.open.into_iter().map(inside).collect(), current: tabs.current.map(inside) }
    }

    /// How 2.x on a phone showed the list of notes, if it was ever changed.
    pub fn looks_of_2x(&self) -> Option<Value> {
        read_json(&self.dir.join("phone_home.json")).ok().flatten()
    }

    pub fn save_tabs(&self, vault: &str, tabs: &Tabs) -> Result<()> {
        let _files = lock(&self.files);
        // Unreadable now: leave it, rather than drop the tabs of other vaults.
        let all = read_json(&self.tabs_path())?;
        let mut all = all.and_then(|all| all.as_object().cloned()).unwrap_or_else(Map::new);
        all.insert(vault.to_string(), json!(tabs));
        replace_file(&self.tabs_path(), &Value::Object(all).to_string())
    }
}

#[cfg(test)]
mod tests {
    use std::fs;

    use super::*;

    #[test]
    fn a_password_is_kept_as_2x_keeps_it() {
        // SHA-256 of "c2FsdA==secret", worked out by another program.
        let expected = "8abb247373fbd216e4b6ed6e975cda4bb2d6496439a56541a142403fb8b7310b";
        assert_eq!(hash_of("secret", "c2FsdA=="), expected);
        let dir = tempfile::tempdir().unwrap();
        let home = Home::new(dir.path());
        assert!(!home.has_password().unwrap() && home.is_password("").unwrap());
        home.set_password("пароль").unwrap();
        assert!(home.has_password().unwrap());
        assert!(home.is_password("пароль").unwrap() && !home.is_password("Пароль").unwrap());
        assert!(!fs::read_to_string(home.settings_path()).unwrap().contains("пароль"));
        home.set_password("").unwrap();
        assert!(!home.has_password().unwrap());
    }

    #[test]
    fn a_damaged_or_locked_settings_file_does_not_let_anyone_in() {
        let dir = tempfile::tempdir().unwrap();
        let home = Home::new(dir.path());
        home.set_password("secret").unwrap();
        let text = fs::read_to_string(home.settings_path()).unwrap();
        fs::write(home.settings_path(), &text[..text.len() - 1]).unwrap();
        assert!(home.is_password("secret").unwrap() && !home.is_password("wrong").unwrap());

        fs::remove_file(home.settings_path()).unwrap();
        fs::create_dir(home.settings_path()).unwrap();
        assert!(home.has_password().is_err() && home.is_password("secret").is_err());
        assert!(home.set_password("new").is_err());
    }

    #[test]
    fn the_vault_of_2x_is_gone_on_with() {
        let dir = tempfile::tempdir().unwrap();
        let home = Home::new(dir.path());
        assert_eq!(home.vault().unwrap(), None);
        fs::write(home.settings_path(), r#"{"vault":"content://a/tree/b","pwSalt":"s","pwHash":"h"}"#).unwrap();
        assert_eq!(home.vault().unwrap().unwrap(), "content://a/tree/b");
        // SHA-1 of the address, worked out by another program.
        assert!(home.small_files_of("content://a/tree/b").ends_with("vaults/5ed1d13e7291d1a0"));
        home.set_vault("content://other").unwrap();
        assert_eq!(home.vault().unwrap().unwrap(), "content://other");
        assert!(!home.was_opened("content://other").unwrap());
        home.set_opened("content://other").unwrap();
        assert!(home.was_opened("content://other").unwrap() && !home.was_opened("content://a/tree/b").unwrap());
        assert_eq!(home.vault().unwrap().unwrap(), "content://other");
        assert!(home.has_password().unwrap(), "the password stays");
    }

    #[test]
    fn the_tabs_of_2x_are_opened_too() {
        let dir = tempfile::tempdir().unwrap();
        let home = Home::new(dir.path());
        let vault = dir.path().join("vault");
        let full = |path: &str| vault.join(path).display().to_string();
        let old = json!({ "open": [full("A.md"), Path::new(&full("Work")).join("B.md")], "current": full("A.md") });
        fs::write(home.tabs_path(), json!({ vault.display().to_string(): old }).to_string()).unwrap();
        let tabs = Tabs { open: vec!["A.md".into(), "Work/B.md".into()], current: Some("A.md".into()) };
        assert_eq!(home.tabs(&vault.display().to_string()), tabs);
    }

    #[test]
    fn tabs_are_remembered_for_each_vault() {
        let dir = tempfile::tempdir().unwrap();
        let home = Home::new(dir.path());
        let tabs = Tabs { open: vec!["A.md".into(), "Work/B.md".into()], current: Some("A.md".into()) };
        home.save_tabs("one", &tabs).unwrap();
        home.save_tabs("two", &Tabs::default()).unwrap();
        assert_eq!((home.tabs("one"), home.tabs("three")), (tabs, Tabs::default()));
        fs::write(home.tabs_path(), "{").unwrap();
        assert_eq!(home.tabs("one"), Tabs::default());
    }
}
