//! The whole vault as one `.zip` file.
use std::{
    fs,
    io::{self, BufWriter},
    path::{Path, PathBuf},
    time::SystemTime,
};

use chrono::{DateTime, Datelike, Local, NaiveDateTime, Timelike};
use zip::{ZipArchive, ZipWriter, write::SimpleFileOptions};

use crate::{
    error::{At, Error, Result},
    safe_file::{create_free, free_path},
};

/// From this size on an archived file needs the 64-bit form.
const LARGE_FILE: u64 = u32::MAX as u64;

struct Item {
    path: PathBuf,
    name: String,
    size: u64,
}

/// Packs everything in `vault` into a new file in `to`, telling `progress`
/// how much is done, from 0 to 1. Gives the path of the archive.
pub fn back_up(vault: &Path, to: &Path, now: NaiveDateTime, progress: impl FnMut(f64)) -> Result<PathBuf> {
    let name = vault.file_name().unwrap_or_default().to_string_lossy();
    let name = format!("{name}-backup-{}.zip", now.format("%Y%m%d-%H%M"));
    // Under a working name until it is whole: half an archive must not be
    // taken for a backup.
    let (part, file) = create_free(to, &format!("{name}.part"))?;
    let finished = pack(vault, &part, file, progress).and_then(|()| {
        let path = free_path(to, &name);
        fs::rename(&part, &path).at(&path)?;
        Ok(path)
    });
    if finished.is_err() {
        let _ = fs::remove_file(&part);
    }
    finished
}

fn pack(vault: &Path, part: &Path, file: fs::File, mut progress: impl FnMut(f64)) -> Result<()> {
    let mut items = Vec::new();
    collect(vault, "", &mut items)?;
    let own = fs::canonicalize(part).at(part)?;
    items.retain(|item| fs::canonicalize(&item.path).map_or(true, |path| path != own));
    let total: u64 = items.iter().map(|item| item.size).sum();
    let mut zip = ZipWriter::new(BufWriter::new(file));
    let (mut done, mut packed) = (0, 0);
    for item in &items {
        packed += usize::from(add(&mut zip, item)?);
        done += item.size;
        progress(done as f64 / total.max(1) as f64);
    }
    let file = zip.finish().map_err(io::Error::from).and_then(|w| w.into_inner().map_err(|e| e.into_error()));
    file.and_then(|file| file.sync_all()).at(part)?;
    let count = fs::File::open(part).and_then(|file| Ok(ZipArchive::new(file)?.len())).at(part)?;
    if count == packed { Ok(()) } else { Err(Error::NotSaved(part.display().to_string())) }
}

fn collect(dir: &Path, inside: &str, items: &mut Vec<Item>) -> Result<()> {
    for entry in fs::read_dir(dir).at(dir)? {
        let entry = entry.at(dir)?;
        let path = entry.path();
        let name = format!("{inside}{}", entry.file_name().to_string_lossy());
        let kind = entry.file_type().at(&path)?;
        if kind.is_dir() {
            collect(&path, &format!("{name}/"), items)?;
        } else if kind.is_file() {
            let size = entry.metadata().map_or(0, |meta| meta.len());
            items.push(Item { path, name, size });
        }
    }
    Ok(())
}

/// False when the file went away since the folder was listed, as the working
/// files of a save do.
fn add(zip: &mut ZipWriter<BufWriter<fs::File>>, item: &Item) -> Result<bool> {
    let mut file = match fs::File::open(&item.path) {
        Err(e) if e.kind() == io::ErrorKind::NotFound => return Ok(false),
        file => file.at(&item.path)?,
    };
    let meta = file.metadata().at(&item.path)?;
    let options = SimpleFileOptions::default()
        .last_modified_time(zip_time(meta.modified().at(&item.path)?))
        .large_file(meta.len() >= LARGE_FILE);
    let started = zip.start_file(item.name.as_str(), options).map_err(io::Error::from);
    started.and_then(|()| io::copy(&mut file, zip)).at(&item.path)?;
    Ok(true)
}

/// Archives keep local time, from 1980 on.
fn zip_time(time: SystemTime) -> zip::DateTime {
    let t = DateTime::<Local>::from(time);
    let part = |n: u32| n as u8;
    let year = u16::try_from(t.year()).unwrap_or_default();
    zip::DateTime::from_date_and_time(
        year,
        part(t.month()),
        part(t.day()),
        part(t.hour()),
        part(t.minute()),
        part(t.second()),
    )
    .unwrap_or_default()
}

#[cfg(test)]
mod tests {
    use std::io::Read;

    use chrono::NaiveDate;

    use super::*;

    fn now() -> NaiveDateTime {
        NaiveDate::from_ymd_opt(2026, 12, 30).unwrap().and_hms_opt(9, 5, 0).unwrap()
    }

    fn vault(dir: &Path) -> PathBuf {
        let vault = dir.join("База");
        for (name, text) in [("A.md", "a"), ("Work/Б.md", "б"), (".trash/C.md", "c"), ("attachments/x (1).bin", "xyz")]
        {
            let path = vault.join(name);
            fs::create_dir_all(path.parent().unwrap()).unwrap();
            fs::write(path, text).unwrap();
        }
        vault
    }

    #[test]
    fn everything_comes_back_out_of_the_archive() {
        let dir = tempfile::tempdir().unwrap();
        let vault = vault(dir.path());
        let mut steps = Vec::new();
        let path = back_up(&vault, dir.path(), now(), |done| steps.push(done)).unwrap();
        assert_eq!(path.file_name().unwrap(), "База-backup-20261230-0905.zip");
        let mut zip = ZipArchive::new(fs::File::open(&path).unwrap()).unwrap();
        assert_eq!(zip.len(), 4);
        for (name, text) in [("A.md", "a"), ("Work/Б.md", "б"), (".trash/C.md", "c"), ("attachments/x (1).bin", "xyz")]
        {
            let mut read = String::new();
            zip.by_name(name).unwrap().read_to_string(&mut read).unwrap();
            assert_eq!(read, text);
        }
        assert!(steps.is_sorted() && steps.last() == Some(&1.0));
        // Another one in the same minute does not replace it.
        assert!(back_up(&vault, dir.path(), now(), |_| ()).unwrap().ends_with("База-backup-20261230-0905 (1).zip"));
        assert_eq!(fs::read_dir(dir.path()).unwrap().count(), 3);
    }

    #[test]
    fn a_backup_into_the_vault_itself_leaves_itself_out() {
        let dir = tempfile::tempdir().unwrap();
        let vault = vault(dir.path());
        let path = back_up(&vault, &vault, now(), |_| ()).unwrap();
        assert_eq!(ZipArchive::new(fs::File::open(path).unwrap()).unwrap().len(), 4);
    }

    #[test]
    fn a_failed_backup_leaves_no_archive() {
        let dir = tempfile::tempdir().unwrap();
        assert!(back_up(&dir.path().join("none"), dir.path(), now(), |_| ()).is_err());
        assert_eq!(fs::read_dir(dir.path()).unwrap().count(), 0);
    }
}
