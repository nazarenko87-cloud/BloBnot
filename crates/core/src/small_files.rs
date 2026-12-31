//! The vault's small JSON files: pins, reminders, colours… A second PC may
//! have the same vault open, so a save folds in what the file says now
//! instead of writing this program's whole copy over it.
use std::{
    path::{Path, PathBuf},
    sync::{Mutex, MutexGuard, PoisonError},
};

use indexmap::IndexMap;
use serde_json::{Map, Value, json};

use crate::{
    error::Result,
    moment::Moment,
    safe_file::{read_json, read_text, replace_file},
    settings::Settings,
    text::compare,
};

/// A failed thread must not take the rest of the program with it.
pub(crate) fn lock<T>(mutex: &Mutex<T>) -> MutexGuard<'_, T> {
    mutex.lock().unwrap_or_else(PoisonError::into_inner)
}

/// `mine` and `theirs` both started from `base`: takes every change either
/// side made. Where both changed the same key, `mine` wins.
pub fn merge_changes<V: Clone + PartialEq>(
    base: &IndexMap<String, V>,
    mine: &IndexMap<String, V>,
    theirs: &IndexMap<String, V>,
) -> IndexMap<String, V> {
    let mut merged = theirs.clone();
    for key in base.keys().chain(mine.keys()) {
        match mine.get(key) {
            value if value == base.get(key) => {}
            Some(value) => {
                merged.insert(key.clone(), value.clone());
            }
            None => {
                merged.shift_remove(key);
            }
        }
    }
    merged
}

struct Copies<V> {
    /// What the file held when this program last read or wrote it.
    base: IndexMap<String, V>,
    mine: IndexMap<String, V>,
}

/// One small file and the program's copy of it.
pub struct SharedMap<V> {
    path: PathBuf,
    decode: fn(&Value) -> IndexMap<String, V>,
    encode: fn(&IndexMap<String, V>) -> Value,
    copies: Mutex<Copies<V>>,
    /// Held while the file is read and written.
    file: Mutex<()>,
}

impl<V: Clone + PartialEq> SharedMap<V> {
    /// Reads the file. One that is there but cannot be read is an error:
    /// going on without it would wipe it with the next save.
    fn open(
        path: PathBuf,
        decode: fn(&Value) -> IndexMap<String, V>,
        encode: fn(&IndexMap<String, V>) -> Value,
    ) -> Result<Self> {
        let base = read_json(&path)?.map_or_else(IndexMap::new, |json| decode(&json));
        let copies = Mutex::new(Copies { mine: base.clone(), base });
        Ok(Self { path, decode, encode, copies, file: Mutex::new(()) })
    }

    pub fn get(&self, key: &str) -> Option<V> {
        lock(&self.copies).mine.get(key).cloned()
    }

    pub fn has(&self, key: &str) -> bool {
        lock(&self.copies).mine.contains_key(key)
    }

    pub fn all(&self) -> IndexMap<String, V> {
        lock(&self.copies).mine.clone()
    }

    /// Changes the program's copy; [`Self::sync`] takes it to the file.
    pub fn set(&self, key: &str, value: Option<V>) {
        let mut copies = lock(&self.copies);
        match value {
            Some(value) => copies.mine.insert(key.to_string(), value),
            None => copies.mine.shift_remove(key),
        };
    }

    /// Gives the value of `from` to `to`.
    pub fn rename(&self, from: &str, to: &str) {
        let mut copies = lock(&self.copies);
        if from != to
            && let Some(value) = copies.mine.shift_remove(from)
        {
            copies.mine.insert(to.to_string(), value);
        }
    }

    /// Gives `to` the value of `from` as well.
    fn copy(&self, from: &str, to: &str) {
        if let Some(value) = self.get(from) {
            self.set(to, Some(value));
        }
    }

    /// Takes in changes from the file and writes the result, if the file does
    /// not hold it yet.
    pub fn sync(&self) -> Result<()> {
        let _file = lock(&self.file);
        // A missing or half-synced file is no sign that everything was removed.
        let theirs =
            read_text(&self.path)?.and_then(|text| serde_json::from_str(&text).ok()).map(|json| (self.decode)(&json));
        let (merged, is_written) = {
            let mut copies = lock(&self.copies);
            let in_file = theirs.as_ref().unwrap_or(&copies.base);
            let merged = merge_changes(&copies.base, &copies.mine, in_file);
            let is_written = merged == *in_file;
            copies.mine = merged.clone();
            (merged, is_written)
        };
        if !is_written {
            replace_file(&self.path, &(self.encode)(&merged).to_string())?;
        }
        lock(&self.copies).base = merged;
        Ok(())
    }
}

impl SharedMap<()> {
    /// Adds `key`, or takes it out when it is there.
    pub fn toggle(&self, key: &str) -> Result<()> {
        self.set(key, (!self.has(key)).then_some(()));
        self.sync()
    }
}

/// A reminder of its own, not tied to a note.
#[derive(Clone, Debug, PartialEq)]
pub struct CalendarEvent {
    pub id: String,
    pub title: String,
    pub when: Moment,
}

/// Longest glyph kept, in UTF-16 units: older builds wrote icon names here.
const GLYPH_UNITS: usize = 4;

fn entries(json: &Value) -> impl Iterator<Item = (&String, &Value)> {
    json.as_object().into_iter().flatten()
}

fn titles(json: &Value) -> IndexMap<String, ()> {
    json.as_array().into_iter().flatten().filter_map(|t| Some((t.as_str()?.to_string(), ()))).collect()
}

fn titles_json(titles: &IndexMap<String, ()>) -> Value {
    let mut sorted: Vec<&String> = titles.keys().collect();
    sorted.sort_by(|a, b| compare(a, b));
    json!(sorted)
}

fn moments(json: &Value) -> IndexMap<String, Moment> {
    entries(json).filter_map(|(title, when)| Some((title.clone(), Moment::parse(when.as_str()?)?))).collect()
}

fn moments_json(moments: &IndexMap<String, Moment>) -> Value {
    moments.iter().map(|(title, when)| (title.clone(), Value::from(when.to_string()))).collect()
}

fn numbers(json: &Value) -> IndexMap<String, i64> {
    entries(json).filter_map(|(name, index)| Some((name.clone(), index.as_i64()?))).collect()
}

fn glyphs(json: &Value) -> IndexMap<String, String> {
    entries(json)
        .filter_map(|(name, glyph)| Some((name.clone(), glyph.as_str()?.to_string())))
        .filter(|(_, glyph)| !glyph.is_empty() && glyph.encode_utf16().count() <= GLYPH_UNITS)
        .collect()
}

fn tag_glyphs(json: &Value) -> IndexMap<String, String> {
    glyphs(json).into_iter().map(|(tag, glyph)| (tag.to_lowercase(), glyph)).collect()
}

fn events(json: &Value) -> IndexMap<String, CalendarEvent> {
    let event = |item: &Value| {
        let text = |key: &str| item.get(key)?.as_str().map(str::to_string);
        Some(CalendarEvent { id: text("id")?, title: text("title")?, when: Moment::parse(&text("when")?)? })
    };
    json.as_array().into_iter().flatten().filter_map(event).map(|e| (e.id.clone(), e)).collect()
}

fn events_json(events: &IndexMap<String, CalendarEvent>) -> Value {
    let event = |e: &CalendarEvent| json!({"id": e.id, "title": e.title, "when": e.when.to_string()});
    events.values().map(event).collect()
}

fn settings_map(json: &Value) -> IndexMap<String, Value> {
    match serde_json::to_value(Settings::from_json(json)) {
        Ok(Value::Object(map)) => map.into_iter().collect(),
        _ => IndexMap::new(),
    }
}

fn settings_json(settings: &IndexMap<String, Value>) -> Value {
    Value::Object(settings.clone().into_iter().collect::<Map<_, _>>())
}

/// All of the vault's small files.
pub struct SmallFiles {
    pub reminders: SharedMap<Moment>,
    pub pinned: SharedMap<()>,
    /// Notes whose text stays hidden until asked for.
    pub secret: SharedMap<()>,
    pub folder_colours: SharedMap<i64>,
    pub tag_glyphs: SharedMap<String>,
    pub note_glyphs: SharedMap<String>,
    pub events: SharedMap<CalendarEvent>,
    settings: SharedMap<Value>,
    order_path: PathBuf,
    recent_path: PathBuf,
    /// Held while one of the two plain lists is written.
    lists: Mutex<()>,
}

impl SmallFiles {
    /// Opens the files kept in `dir`, all at once: in a cloud folder each one
    /// is a separate wait.
    pub fn open(dir: &Path) -> Result<Self> {
        let at = |name: &str| dir.join(name);
        std::thread::scope(|s| {
            let reminders = s.spawn(|| SharedMap::open(at("reminders.json"), moments, moments_json));
            let pinned = s.spawn(|| SharedMap::open(at("pinned.json"), titles, titles_json));
            let secret = s.spawn(|| SharedMap::open(at("secret.json"), titles, titles_json));
            let colours = s.spawn(|| SharedMap::open(at("project_colors.json"), numbers, |c| json!(c)));
            let tags = s.spawn(|| SharedMap::open(at("glyphs.json"), tag_glyphs, |g| json!(g)));
            let notes = s.spawn(|| SharedMap::open(at("glyph_overrides.json"), glyphs, |g| json!(g)));
            let events = s.spawn(|| SharedMap::open(at("calendar_events.json"), events, events_json));
            let settings = SharedMap::open(at("settings.json"), settings_map, settings_json)?;
            const READ: &str = "a reading thread does not panic";
            Ok(Self {
                reminders: reminders.join().expect(READ)?,
                pinned: pinned.join().expect(READ)?,
                secret: secret.join().expect(READ)?,
                folder_colours: colours.join().expect(READ)?,
                tag_glyphs: tags.join().expect(READ)?,
                note_glyphs: notes.join().expect(READ)?,
                events: events.join().expect(READ)?,
                settings,
                order_path: at("projectorder.json"),
                recent_path: at("recent.json"),
                lists: Mutex::new(()),
            })
        })
    }

    pub fn settings(&self) -> Settings {
        Settings::from_json(&settings_json(&self.settings.all()))
    }

    pub fn change_settings(&self, change: impl FnOnce(&mut Settings)) -> Result<()> {
        let mut settings = self.settings();
        change(&mut settings);
        if let Ok(Value::Object(map)) = serde_json::to_value(settings) {
            for (key, value) in map {
                self.settings.set(&key, Some(value));
            }
        }
        self.settings.sync()
    }

    /// Gives a note the records of another one, found by their titles.
    pub fn copy_note(&self, from: &str, to: &str) {
        self.pinned.copy(from, to);
        self.secret.copy(from, to);
        self.reminders.copy(from, to);
        self.note_glyphs.copy(from, to);
    }

    /// Without this a note made later under the same title would inherit them.
    pub fn forget_note(&self, title: &str) {
        self.pinned.set(title, None);
        self.secret.set(title, None);
        self.reminders.set(title, None);
        self.note_glyphs.set(title, None);
    }

    /// Takes every small file up to date both ways. One that is locked right
    /// now keeps its changes for the next time; gives the first such error.
    pub fn sync(&self) -> Result<()> {
        [
            self.settings.sync(),
            self.reminders.sync(),
            self.pinned.sync(),
            self.secret.sync(),
            self.folder_colours.sync(),
            self.tag_glyphs.sync(),
            self.note_glyphs.sync(),
            self.events.sync(),
        ]
        .into_iter()
        .collect()
    }

    fn read_list(path: &Path) -> Result<Vec<String>> {
        Ok(read_json(path)?.map_or_else(Vec::new, |json| titles(&json).into_keys().collect()))
    }

    /// `list` is asked for when its turn comes, so that the newest one is
    /// always written last.
    fn write_list(&self, path: &Path, list: impl FnOnce() -> Vec<String>) -> Result<()> {
        let _lists = lock(&self.lists);
        replace_file(path, &json!(list()).to_string())
    }

    /// The order the user gave the folders.
    pub fn read_order(&self) -> Result<Vec<String>> {
        Self::read_list(&self.order_path)
    }

    pub fn write_order(&self, order: impl FnOnce() -> Vec<String>) -> Result<()> {
        self.write_list(&self.order_path, order)
    }

    /// Titles of the notes opened last, newest first.
    pub fn read_recent(&self) -> Result<Vec<String>> {
        Self::read_list(&self.recent_path)
    }

    pub fn write_recent(&self, recent: impl FnOnce() -> Vec<String>) -> Result<()> {
        self.write_list(&self.recent_path, recent)
    }
}

#[cfg(test)]
mod tests {
    use std::fs;

    use super::*;

    fn map(pairs: &[(&str, i64)]) -> IndexMap<String, i64> {
        pairs.iter().map(|(k, v)| (k.to_string(), *v)).collect()
    }

    #[test]
    fn a_merge_takes_both_sides_and_prefers_its_own() {
        let merged = merge_changes(
            &map(&[("a", 1), ("b", 1), ("c", 1)]),
            &map(&[("a", 2), ("c", 1), ("x", 9)]),
            &map(&[("a", 3), ("b", 1), ("y", 8)]),
        );
        assert_eq!(merged, map(&[("a", 2), ("x", 9), ("y", 8)]));
    }

    #[test]
    fn two_programs_with_one_vault_keep_each_others_changes() {
        let dir = tempfile::tempdir().unwrap();
        let (home, work) = (SmallFiles::open(dir.path()).unwrap(), SmallFiles::open(dir.path()).unwrap());
        let year = |y: i32| Moment::parse(&format!("{y}-01-01")).unwrap();
        home.pinned.set("A", Some(()));
        home.reminders.set("A", Some(year(2040)));
        home.sync().unwrap();
        home.change_settings(|s| s.theme_style = "sage".into()).unwrap();
        work.pinned.set("B", Some(()));
        work.reminders.set("B", Some(year(2041)));
        work.sync().unwrap();
        work.change_settings(|s| s.editor_scale = 1.2).unwrap();
        home.pinned.set("A", None);
        home.sync().unwrap();

        let fresh = SmallFiles::open(dir.path()).unwrap();
        assert!(!fresh.pinned.has("A") && fresh.pinned.has("B"));
        assert_eq!(fresh.reminders.all().len(), 2);
        assert_eq!((fresh.settings().theme_style.as_str(), fresh.settings().editor_scale), ("sage", 1.2));
    }

    #[test]
    fn a_damaged_file_does_not_wipe_what_the_program_holds() {
        let dir = tempfile::tempdir().unwrap();
        let files = SmallFiles::open(dir.path()).unwrap();
        files.pinned.set("A", Some(()));
        files.sync().unwrap();
        fs::write(dir.path().join("pinned.json"), "[\"A\"").unwrap();
        files.sync().unwrap();
        assert!(files.pinned.has("A"));
        files.pinned.set("B", Some(()));
        files.sync().unwrap();
        assert_eq!(fs::read_to_string(dir.path().join("pinned.json")).unwrap(), "[\"A\",\"B\"]");
    }

    #[test]
    fn a_file_that_cannot_be_read_is_not_taken_for_an_empty_one() {
        let dir = tempfile::tempdir().unwrap();
        fs::create_dir(dir.path().join("reminders.json")).unwrap();
        assert!(SmallFiles::open(dir.path()).is_err());
    }

    #[test]
    fn the_wrong_shape_reads_as_empty() {
        let dir = tempfile::tempdir().unwrap();
        fs::write(dir.path().join("pinned.json"), "{\"not\": \"a list\"}").unwrap();
        fs::write(dir.path().join("reminders.json"), "[1, 2]").unwrap();
        fs::write(
            dir.path().join("calendar_events.json"),
            "[{\"id\": 1}, {\"id\": \"e\", \"title\": \"Call\", \"when\": \"2040-01-01\"}]",
        )
        .unwrap();
        let files = SmallFiles::open(dir.path()).unwrap();
        assert!(files.pinned.all().is_empty() && files.reminders.all().is_empty());
        assert_eq!(files.events.all().len(), 1);
    }

    #[test]
    fn icon_names_of_old_builds_are_not_glyphs() {
        let dir = tempfile::tempdir().unwrap();
        fs::write(dir.path().join("glyphs.json"), "{\"Работа\":\"💼\",\"old\":\"briefcaseIconName\"}").unwrap();
        let files = SmallFiles::open(dir.path()).unwrap();
        assert_eq!(files.tag_glyphs.all().into_iter().collect::<Vec<_>>(), [("работа".to_string(), "💼".to_string())]);
    }

    #[test]
    fn opening_leaves_the_files_as_they_are() {
        let dir = tempfile::tempdir().unwrap();
        let text = "{\"N\": \"2030-01-01T10:00:00.000\"}";
        fs::write(dir.path().join("reminders.json"), text).unwrap();
        SmallFiles::open(dir.path()).unwrap().sync().unwrap();
        assert_eq!(fs::read_to_string(dir.path().join("reminders.json")).unwrap(), text);
        assert_eq!(fs::read_dir(dir.path()).unwrap().count(), 1);
    }
}
