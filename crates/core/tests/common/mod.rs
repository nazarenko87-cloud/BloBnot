//! Stand-ins for the places a vault can be in.
#![allow(dead_code)] // each test file uses its own part of this
use std::{
    collections::BTreeMap,
    fs,
    path::PathBuf,
    sync::{
        Arc, Condvar, Mutex,
        atomic::{AtomicBool, AtomicI64, Ordering::SeqCst},
    },
    time::{Duration, SystemTime},
};

use blobnot_core::{
    disk::Disk,
    error::{Error, Result},
    moment::Moment,
    note::Note,
    saf::{Saf, SafEntry, SafFiles},
    vault::Vault,
};
use tempfile::TempDir;

pub fn at(text: &str) -> Moment {
    Moment::parse(text).unwrap()
}

pub fn titles(notes: &[Arc<Note>]) -> Vec<&str> {
    notes.iter().map(|n| n.title.as_str()).collect()
}

/// A vault in a folder of its own.
pub struct Pc {
    pub dir: TempDir,
}

impl Pc {
    pub fn with(files: &[(&str, &str)]) -> Self {
        let pc = Self { dir: tempfile::tempdir().unwrap() };
        for (path, text) in files {
            pc.put(path, text);
        }
        pc
    }

    pub fn open(&self) -> Vault {
        Vault::open(Box::new(Disk::new(self.dir.path())), self.dir.path(), None).unwrap()
    }

    pub fn at(&self, path: &str) -> PathBuf {
        self.dir.path().join(path)
    }

    pub fn put(&self, path: &str, text: &str) {
        fs::create_dir_all(self.at(path).parent().unwrap()).unwrap();
        fs::write(self.at(path), text).unwrap();
    }

    /// An edit from another PC: new text and another time.
    pub fn edit_elsewhere(&self, path: &str, text: &str) {
        self.put(path, text);
        let file = fs::File::options().write(true).open(self.at(path)).unwrap();
        file.set_modified(SystemTime::now() + Duration::from_secs(300)).unwrap();
    }

    pub fn read(&self, path: &str) -> String {
        fs::read_to_string(self.at(path)).unwrap()
    }

    pub fn has(&self, path: &str) -> bool {
        self.at(path).exists()
    }

    /// Texts of the conflict copies in the vault's root.
    pub fn conflict_copies(&self) -> Vec<String> {
        let files = fs::read_dir(self.dir.path()).unwrap().map(|f| f.unwrap().path());
        files.filter(|p| p.to_string_lossy().contains("(conflict ")).map(|p| fs::read_to_string(p).unwrap()).collect()
    }
}

/// Holds up those who come through while it is shut.
#[derive(Default)]
pub struct Gate {
    state: Mutex<(bool, usize)>,
    changed: Condvar,
}

impl Gate {
    fn pass(&self) {
        let mut state = self.state.lock().unwrap();
        state.1 += 1;
        self.changed.notify_all();
        drop(self.changed.wait_while(state, |s| s.0).unwrap());
    }

    pub fn shut(&self) {
        *self.state.lock().unwrap() = (true, 0);
    }

    pub fn open(&self) {
        self.state.lock().unwrap().0 = false;
        self.changed.notify_all();
    }

    /// Waits until someone has come to the gate since it was shut.
    pub fn wait_for_someone(&self) {
        drop(self.changed.wait_while(self.state.lock().unwrap(), |s| s.1 == 0).unwrap());
    }
}

/// The cloud folder behind a phone's vault.
#[derive(Default)]
pub struct Cloud {
    files: Mutex<BTreeMap<String, (String, i64)>>,
    clock: AtomicI64,
    /// Files read, and files written or deleted.
    pub read: Mutex<Vec<String>>,
    pub changed: Mutex<Vec<String>>,
    /// Files that are there but read as empty, as they were not fetched yet.
    pub unfetched: Mutex<Vec<String>>,
    pub reads_fail: AtomicBool,
    pub writes_fail: AtomicBool,
    pub deletes_fail: AtomicBool,
    pub listing: Gate,
    pub writing: Gate,
}

impl Cloud {
    pub fn with(files: &[(&str, &str)]) -> Arc<Self> {
        let cloud = Self { clock: AtomicI64::new(1000), ..Self::default() };
        for (path, text) in files {
            cloud.put(path, text);
        }
        Arc::new(cloud)
    }

    pub fn put(&self, path: &str, text: &str) {
        let time = self.clock.fetch_add(1000, SeqCst);
        self.put_at(path, text, time);
    }

    pub fn put_at(&self, path: &str, text: &str, time: i64) {
        self.files.lock().unwrap().insert(path.into(), (text.into(), time));
    }

    pub fn remove(&self, path: &str) {
        self.files.lock().unwrap().remove(path);
    }

    pub fn text(&self, path: &str) -> Option<String> {
        self.files.lock().unwrap().get(path).map(|f| f.0.clone())
    }

    pub fn notes(&self) -> Vec<String> {
        self.files.lock().unwrap().keys().filter(|p| p.ends_with(".md")).cloned().collect()
    }

    pub fn conflict_copies(&self) -> Vec<String> {
        self.notes().into_iter().filter(|p| p.contains("(conflict ")).collect()
    }

    fn list(&self, cut: usize, wanted: impl Fn(&str) -> bool) -> Vec<SafEntry> {
        let files = self.files.lock().unwrap();
        let entry = |(path, (_, time)): (&String, &(String, i64))| SafEntry {
            rel_path: path[cut..].to_string(),
            modified: *time,
            uri: Some(format!("doc:{path}")),
        };
        files.iter().filter(|(path, _)| path.ends_with(".md") && wanted(path)).map(entry).collect()
    }
}

fn fail_if(flag: &AtomicBool, path: &str) -> Result<()> {
    if flag.load(SeqCst) { Err(Error::Io { path: path.into(), cause: "no answer".into() }) } else { Ok(()) }
}

pub struct Phone(pub Arc<Cloud>);

impl SafFiles for Phone {
    fn has_permission(&self) -> bool {
        true
    }

    fn list_notes(&self, told: &dyn Fn(usize, usize)) -> Result<Vec<SafEntry>> {
        // A slow answer tells how things were when it was asked for.
        let seen = self.0.list(0, |path| !path.starts_with(['_', '.']));
        self.0.listing.pass();
        fail_if(&self.0.reads_fail, "/")?;
        told(1, 1);
        Ok(seen)
    }

    fn list_folder(&self, folder: &str) -> Result<Vec<SafEntry>> {
        let inside = if folder.is_empty() { String::new() } else { format!("{folder}/") };
        Ok(self.0.list(inside.len(), |path| path.strip_prefix(&inside).is_some_and(|name| !name.contains('/'))))
    }

    fn list_dirs(&self) -> Result<Vec<String>> {
        Ok(vec!["Work".into()])
    }

    fn read(&self, path: &str, uri: Option<&str>) -> Result<String> {
        fail_if(&self.0.reads_fail, path)?;
        assert!(uri.is_none_or(|uri| uri == format!("doc:{path}")));
        self.0.read.lock().unwrap().push(path.into());
        if self.0.unfetched.lock().unwrap().iter().any(|p| p == path) {
            return Ok(String::new());
        }
        Ok(self.0.text(path).unwrap_or_default())
    }

    fn has_text(&self, path: &str) -> Result<bool> {
        Ok(self.0.text(path).is_some_and(|text| !text.is_empty()))
    }

    fn last_modified(&self, path: &str) -> Result<i64> {
        Ok(self.0.files.lock().unwrap().get(path).map_or(0, |f| f.1))
    }

    fn write(&self, path: &str, text: &str) -> Result<()> {
        self.0.writing.pass();
        fail_if(&self.0.writes_fail, path)?;
        self.0.changed.lock().unwrap().push(path.into());
        self.0.put(path, text);
        Ok(())
    }

    fn delete(&self, path: &str) -> Result<()> {
        fail_if(&self.0.deletes_fail, path)?;
        let inside = format!("{path}/");
        if self.0.files.lock().unwrap().keys().any(|file| file.starts_with(&inside)) {
            return Err(Error::Io { path: path.into(), cause: "not empty".into() });
        }
        self.0.changed.lock().unwrap().push(path.into());
        self.0.remove(path);
        Ok(())
    }

    fn rename(&self, path: &str, new_path: &str) -> Result<()> {
        let mut files = self.0.files.lock().unwrap();
        let file = files.remove(path).unwrap();
        files.insert(new_path.into(), file);
        Ok(())
    }

    fn create_dir(&self, _: &str) -> Result<()> {
        Ok(())
    }
}

/// A phone: its own folder and the cloud its vault is in.
pub struct PhoneHome {
    pub dir: TempDir,
    pub cloud: Arc<Cloud>,
}

impl PhoneHome {
    pub fn with(files: &[(&str, &str)]) -> Self {
        Self { dir: tempfile::tempdir().unwrap(), cloud: Cloud::with(files) }
    }

    /// Starts the program, which shows its copy of the notes if it has one.
    pub fn open(&self) -> Vault {
        self.cloud.read.lock().unwrap().clear();
        self.cloud.changed.lock().unwrap().clear();
        let backend = Saf::new("content://vault", Phone(self.cloud.clone()));
        Vault::open(Box::new(backend), self.dir.path(), Some(self.copy())).unwrap()
    }

    pub fn copy(&self) -> PathBuf {
        self.dir.path().join("cache/notes.json")
    }
}
