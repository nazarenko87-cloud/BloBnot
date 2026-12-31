//! Reading and writing that a crash, a second PC or a sync client cannot turn
//! into lost text.
use std::{
    fs,
    io::{self, Write},
    path::{Path, PathBuf},
    thread,
    time::Duration,
};

use serde_json::{Map, Value};

use crate::error::{At, Result};
use crate::text::pattern;

const READ_ATTEMPTS: usize = 4;
const READ_PAUSE: Duration = Duration::from_millis(150);

/// Text of `path`, or `None` when there is no such file. A read that fails is
/// tried again, as cloud drives lock files briefly, and then reported: a
/// locked file must never be taken for a missing one.
pub fn read_text(path: &Path) -> Result<Option<String>> {
    let mut attempt = 1;
    loop {
        match fs::read(path) {
            Ok(bytes) => return Ok(Some(decode(&bytes))),
            Err(e) if e.kind() == io::ErrorKind::NotFound => return Ok(None),
            Err(e) if attempt == READ_ATTEMPTS => return Err(e).at(path),
            Err(_) => thread::sleep(READ_PAUSE),
        }
        attempt += 1;
    }
}

/// UTF-8 without its mark; a stray invalid byte does not refuse the file.
fn decode(bytes: &[u8]) -> String {
    let bytes = bytes.strip_prefix(b"\xef\xbb\xbf").unwrap_or(bytes);
    String::from_utf8_lossy(bytes).into_owned()
}

/// JSON in `path`; `None` when the file is missing, empty or damaged. A
/// damaged one is first copied to `<name>.corrupt`, so that what was in it can
/// still be recovered.
pub fn read_json(path: &Path) -> Result<Option<Value>> {
    let Some(text) = read_text(path)?.filter(|t| !t.trim().is_empty()) else {
        return Ok(None);
    };
    let value = serde_json::from_str(&text).ok();
    if value.is_none() {
        // Best effort: the program goes on without the copy.
        let _ = fs::write(beside(path, "", ".corrupt"), text);
    }
    Ok(value)
}

/// The JSON object in `path`. Of a damaged file the `"key": "text"` pairs that
/// can still be read are given: half a settings file must not turn into "no
/// password set".
pub fn read_object_leniently(path: &Path) -> Result<Map<String, Value>> {
    pattern!(PAIR, r#""((?:[^"\\]|\\.)*)"\s*:\s*("(?:[^"\\]|\\.)*")"#);
    if let Some(value) = read_json(path)? {
        return Ok(value.as_object().cloned().unwrap_or_default());
    }
    let text = read_text(path)?.unwrap_or_default();
    let pair = |m: regex::Captures| Some((m[1].to_string(), serde_json::from_str(&m[2]).ok()?));
    Ok(PAIR.captures_iter(&text).filter_map(pair).collect())
}

fn beside(path: &Path, before: &str, after: &str) -> PathBuf {
    let name = path.file_name().unwrap_or_default().to_string_lossy();
    path.with_file_name(format!("{before}{name}{after}"))
}

/// Puts `text` into `path` by way of a temporary file, so that anyone reading
/// meanwhile sees the old file or the new one, never half of it.
///
/// Two of these for one path must not run at the same time.
pub fn replace_file(path: &Path, text: &str) -> Result<()> {
    if let Some(parent) = path.parent() {
        fs::create_dir_all(parent).at(parent)?;
    }
    // A dot-file: other programs with this vault open do not list it.
    let tmp = beside(path, ".", ".tmp");
    write_through(&tmp, text).at(&tmp)?;
    if fs::rename(&tmp, path).is_ok() {
        return Ok(());
    }
    // Some folders refuse to replace a file by renaming: write in place.
    let written = write_through(path, text).at(path);
    let _ = fs::remove_file(&tmp);
    written
}

/// `name`, then `name (1)` and so on, the number before the extension.
fn numbered(name: &str) -> impl Iterator<Item = String> {
    let path = Path::new(name);
    let part = |part: Option<&std::ffi::OsStr>| part.unwrap_or_default().to_string_lossy().into_owned();
    let (stem, end) = (part(path.file_stem()), path.extension().map(|end| format!(".{}", end.to_string_lossy())));
    let end = end.unwrap_or_default();
    std::iter::once(name.to_string()).chain((1..).map(move |i| format!("{stem} ({i}){end}")))
}

/// A path in `dir` that is not taken: `name`, or `name` with a number.
pub fn free_path(dir: &Path, name: &str) -> PathBuf {
    let mut paths = numbered(name).map(|name| dir.join(name));
    paths.find(|path| !path.exists()).expect("the numbers do not end")
}

/// Whether renaming `from` would go over another file. Names that differ in
/// letter case only are one file on Windows and two on Linux; what is really
/// there is seen in the listing.
pub fn is_taken(from: &Path, to: &Path) -> bool {
    if !to.exists() {
        return false;
    }
    let lower = |path: &Path| path.to_string_lossy().to_lowercase();
    let is_listed = |dir: &Path| {
        fs::read_dir(dir).map_or(true, |items| items.flatten().any(|item| Some(&*item.file_name()) == to.file_name()))
    };
    lower(from) != lower(to) || (from != to && to.parent().is_none_or(is_listed))
}

/// Makes a new file in `dir` called `name`, or `name` with a number when that
/// is taken. No file already there is ever touched.
pub fn create_free(dir: &Path, name: &str) -> Result<(PathBuf, fs::File)> {
    for path in numbered(name).map(|name| dir.join(name)) {
        match fs::File::create_new(&path) {
            Err(_) if path.exists() => {}
            file => return Ok((path.clone(), file.at(&path)?)),
        }
    }
    unreachable!("the numbers do not end")
}

fn write_through(path: &Path, text: &str) -> io::Result<()> {
    let mut file = fs::File::create(path)?;
    file.write_all(text.as_bytes())?;
    file.sync_all()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_missing_file_is_none_and_an_unreadable_one_an_error() {
        let dir = tempfile::tempdir().unwrap();
        assert_eq!(read_json(&dir.path().join("none.json")), Ok(None));
        // A folder in the file's place cannot be read, much like a locked file.
        fs::create_dir(dir.path().join("x.json")).unwrap();
        assert!(read_json(&dir.path().join("x.json")).is_err());
    }

    #[test]
    fn a_damaged_file_is_kept_aside() {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("reminders.json");
        fs::write(&path, "{\"a\": ").unwrap();
        assert_eq!(read_json(&path), Ok(None));
        assert_eq!(fs::read_to_string(dir.path().join("reminders.json.corrupt")).unwrap(), "{\"a\": ");
    }

    #[test]
    fn a_file_is_replaced_whole_without_leftovers() {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("deep/note.md");
        replace_file(&path, &"x".repeat(10_000)).unwrap();
        replace_file(&path, "short").unwrap();
        assert_eq!(fs::read_to_string(&path).unwrap(), "short");
        assert_eq!(fs::read_dir(path.parent().unwrap()).unwrap().count(), 1);
    }

    #[test]
    fn a_byte_order_mark_and_bad_bytes_do_not_get_in_the_way() {
        assert_eq!(decode("\u{feff}Привет".as_bytes()), "Привет");
        assert_eq!(decode(b"a\xffb"), "a\u{fffd}b");
    }
}
