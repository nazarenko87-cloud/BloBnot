//! A copy of a vault to try this program on. The vault it is made from is
//! only read.
use std::{
    fs, io,
    path::{Path, PathBuf},
};

use crate::attachments::FOLDER as ATTACHMENTS;
use crate::boards::is_board_name;
use crate::error::{At, Error, Result};
use crate::note::is_note_name;

/// Not needed to try the program out.
const LEFT_OUT: &str = ".history";

fn is_copied(name: &str) -> bool {
    is_note_name(name) || is_board_name(name) || name.to_lowercase().ends_with(".json")
}

fn beside(path: &Path, end: &str) -> PathBuf {
    let name = path.file_name().unwrap_or_default().to_string_lossy();
    path.with_file_name(format!("{name}{end}"))
}

fn remove_dir(dir: &Path) -> Result<()> {
    match fs::remove_dir_all(dir) {
        Err(e) if e.kind() != io::ErrorKind::NotFound => Err(e).at(dir),
        _ => Ok(()),
    }
}

/// Copies the notes, small files and attachments of the vault `from` to `to`; gives the
/// number of notes. A copy already there is kept beside it as `<to>-previous`,
/// and stays in place if anything goes wrong.
pub fn copy_vault(from: &Path, to: &Path) -> Result<usize> {
    let source = fs::canonicalize(from).map_err(|_| Error::Unreachable(from.display().to_string()))?;
    let parent = to.parent().unwrap_or(to);
    fs::create_dir_all(parent).at(parent)?;
    let target = fs::canonicalize(parent).at(parent)?;
    if target.starts_with(&source) || source.starts_with(&target) {
        return Err(Error::BadName(from.display().to_string()));
    }
    let part = beside(to, "-part");
    remove_dir(&part)?;
    let notes = copy_folder(&source, &part)?;
    copy_attachments(&source, &part)?;
    if to.exists() {
        let previous = beside(to, "-previous");
        remove_dir(&previous)?;
        fs::rename(to, &previous).at(to)?;
    }
    fs::rename(&part, to).at(&part)?;
    Ok(notes)
}

fn copy_folder(from: &Path, to: &Path) -> Result<usize> {
    fs::create_dir_all(to).at(to)?;
    let mut notes = 0;
    for item in fs::read_dir(from).at(from)? {
        let item = item.at(from)?;
        let name = item.file_name().to_string_lossy().into_owned();
        let (source, target) = (item.path(), to.join(&name));
        let kind = item.file_type().at(&source)?;
        if kind.is_dir() && name != LEFT_OUT && name != ATTACHMENTS {
            notes += copy_folder(&source, &target)?;
        } else if kind.is_file() && is_copied(&name) {
            fs::copy(&source, &target).at(&source)?;
            notes += usize::from(is_note_name(&name));
        }
    }
    Ok(notes)
}

/// Copies the attachments of the vault `from` that the copy `to` does not have
/// yet; gives their number. None already in the copy is touched.
pub fn copy_attachments(from: &Path, to: &Path) -> Result<usize> {
    let (from, to) = (from.join(ATTACHMENTS), to.join(ATTACHMENTS));
    if !from.is_dir() {
        return Ok(0);
    }
    fs::create_dir_all(&to).at(&to)?;
    let mut count = 0;
    for item in fs::read_dir(&from).at(&from)? {
        let item = item.at(&from)?;
        let (source, target) = (item.path(), to.join(item.file_name()));
        if !item.file_type().at(&source)?.is_file() || target.exists() {
            continue;
        }
        // Under another name until it is whole, or it would not be tried again.
        let part = beside(&target, ".part");
        fs::copy(&source, &part).at(&source)?;
        fs::rename(&part, &target).at(&target)?;
        count += 1;
    }
    Ok(count)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn put(path: PathBuf, text: &str) {
        fs::create_dir_all(path.parent().unwrap()).unwrap();
        fs::write(path, text).unwrap();
    }

    #[test]
    fn notes_and_small_files_are_copied_and_the_vault_stays_as_it_is() {
        let dir = tempfile::tempdir().unwrap();
        let (vault, copy) = (dir.path().join("vault"), dir.path().join("app/copy"));
        put(vault.join("A.md"), "a");
        put(vault.join("Work/Deep/B.md"), "b");
        put(vault.join(".trash/.origins.json"), "{}");
        put(vault.join("attachments/x.md"), "big");
        put(vault.join("photo.png"), "big");
        assert_eq!(copy_vault(&vault, &copy), Ok(2));
        assert_eq!(fs::read_to_string(copy.join("Work/Deep/B.md")).unwrap(), "b");
        assert!(copy.join(".trash/.origins.json").exists());
        assert_eq!(fs::read_to_string(copy.join("attachments/x.md")).unwrap(), "big");
        assert!(!copy.join("photo.png").exists());
        let time = |dir: &Path| fs::metadata(dir.join("A.md")).unwrap().modified().unwrap();
        assert_eq!(time(&copy), time(&vault));

        // A new copy does not throw away what was written in the old one.
        put(copy.join("A.md"), "written in the copy");
        copy_vault(&vault, &copy).unwrap();
        assert_eq!(fs::read_to_string(copy.join("A.md")).unwrap(), "a");
        assert_eq!(fs::read_to_string(dir.path().join("app/copy-previous/A.md")).unwrap(), "written in the copy");
        assert_eq!(fs::read_to_string(vault.join("A.md")).unwrap(), "a");
    }

    #[test]
    fn only_missing_attachments_are_added_to_a_copy() {
        let dir = tempfile::tempdir().unwrap();
        let (vault, copy) = (dir.path().join("vault"), dir.path().join("copy"));
        put(vault.join("attachments/a.png"), "a");
        put(vault.join("attachments/b.png"), "b");
        put(copy.join("attachments/a.png"), "changed in the copy");
        assert_eq!(copy_attachments(&vault, &copy), Ok(1));
        assert_eq!(fs::read_to_string(copy.join("attachments/a.png")).unwrap(), "changed in the copy");
        assert_eq!(fs::read_dir(copy.join("attachments")).unwrap().count(), 2);
        assert_eq!(copy_attachments(&copy.join("none"), &copy), Ok(0));
    }

    #[test]
    fn a_copy_is_not_made_inside_the_vault_or_from_nothing() {
        let dir = tempfile::tempdir().unwrap();
        let vault = dir.path().join("vault");
        put(vault.join("A.md"), "a");
        assert!(copy_vault(&vault, &vault.join("copy")).is_err());
        assert!(copy_vault(&vault, &vault).is_err());
        assert!(copy_vault(&dir.path().join("none"), &dir.path().join("app/copy")).is_err());
        assert!(!dir.path().join("app/copy").exists());
    }
}
