//! Files attached to notes. They lie in the vault's `attachments` folder and a
//! note names them as `[name](attachments/name.ext)`.
use std::{
    fs, io,
    path::{Path, PathBuf},
};

use percent_encoding::percent_decode_str;

use crate::{
    error::{At, Error, Result},
    safe_file::create_free,
    text::pattern,
};

pub const FOLDER: &str = "attachments";

// The name may hold `(1)`.
pattern!(LINK, r"!?\[[^\]\n]*\]\(attachments/((?:[^()\n]|\([^()\n]*\))+)\)");

/// The file name in a link target. One that is not properly encoded, like a
/// bare `%`, is taken as it is.
pub fn decode_name(target: &str) -> String {
    percent_decode_str(target).decode_utf8().map_or_else(|_| target.to_string(), |name| name.into_owned())
}

/// Whether the text of a note names the attachment `name`.
pub fn is_named_in(body: &str, name: &str) -> bool {
    LINK.captures_iter(body).any(|m| decode_name(&m[1]) == name)
}

/// The attachments folder of a vault on this computer.
pub struct Attachments {
    dir: PathBuf,
}

impl Attachments {
    pub fn new(vault: &Path) -> Self {
        Self { dir: vault.join(FOLDER) }
    }

    /// Where the attachment `name` lies; a name that leads out is refused.
    pub fn path(&self, name: &str) -> Result<PathBuf> {
        let is_bad = name.is_empty() || name == "." || name == ".." || name.contains(['/', '\\', ':', '\0']);
        if is_bad { Err(Error::BadName(name.to_string())) } else { Ok(self.dir.join(name)) }
    }

    /// Copies a file in; gives the name it has here.
    pub fn add(&self, source: &Path) -> Result<String> {
        let name = source.file_name().unwrap_or_default().to_string_lossy();
        let mut file = fs::File::open(source).at(source)?;
        if file.metadata().at(source)?.is_dir() {
            return Err(Error::BadName(source.display().to_string()));
        }
        self.put(&name, |to| io::copy(&mut file, to).map(|_| ()))
    }

    /// Copies the attachment `name` to the file `to`.
    pub fn copy_out(&self, name: &str, to: &Path) -> Result<()> {
        let from = self.path(name)?;
        let real = |path: &Path| fs::canonicalize(path).ok();
        // Copied over itself, a file ends up empty on some systems.
        if real(to).is_some_and(|to| Some(to) == real(&from)) {
            return Ok(());
        }
        fs::copy(&from, to).map(|_| ()).at(to)
    }

    /// Keeps a picture that has no file of its own, as one from the clipboard.
    pub fn add_bytes(&self, name: &str, bytes: &[u8]) -> Result<String> {
        self.put(name, |to| io::Write::write_all(to, bytes))
    }

    fn put(&self, name: &str, write: impl FnOnce(&mut fs::File) -> io::Result<()>) -> Result<String> {
        self.path(name)?;
        fs::create_dir_all(&self.dir).at(&self.dir)?;
        let (path, mut file) = create_free(&self.dir, name)?;
        if let Err(e) = write(&mut file).and_then(|()| file.sync_all()) {
            drop(file);
            // Half a file must not be taken for the attachment.
            let _ = fs::remove_file(&path);
            return Err(e).at(&path);
        }
        Ok(path.file_name().unwrap_or_default().to_string_lossy().into_owned())
    }

    /// Size in bytes, `None` when the file is not there.
    pub fn size(&self, name: &str) -> Option<u64> {
        let meta = fs::metadata(self.path(name).ok()?).ok()?;
        meta.is_file().then_some(meta.len())
    }

    pub fn delete(&self, name: &str) -> Result<()> {
        let path = self.path(name)?;
        match fs::remove_file(&path) {
            Err(e) if e.kind() != io::ErrorKind::NotFound => Err(e).at(&path),
            _ => Ok(()),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_file_never_lands_on_another_one() {
        let dir = tempfile::tempdir().unwrap();
        let source = dir.path().join("отчёт.pdf");
        fs::write(&source, "one").unwrap();
        let files = Attachments::new(&dir.path().join("vault"));
        assert_eq!(files.add(&source).unwrap(), "отчёт.pdf");
        fs::write(&source, "second").unwrap();
        assert_eq!(files.add(&source).unwrap(), "отчёт (1).pdf");
        assert_eq!(files.add_bytes("отчёт.pdf", b"3").unwrap(), "отчёт (2).pdf");
        let sizes = ["отчёт.pdf", "отчёт (1).pdf", "отчёт (2).pdf", "none.pdf"].map(|name| files.size(name));
        assert_eq!(sizes, [Some(3), Some(6), Some(1), None]);
        files.delete("отчёт.pdf").unwrap();
        files.delete("отчёт.pdf").unwrap();
        assert_eq!((files.size("отчёт.pdf"), files.size("отчёт (1).pdf")), (None, Some(6)));
    }

    #[test]
    fn an_attachment_copied_over_itself_stays_whole() {
        let dir = tempfile::tempdir().unwrap();
        let files = Attachments::new(dir.path());
        files.add_bytes("a.pdf", b"whole").unwrap();
        files.copy_out("a.pdf", &files.path("a.pdf").unwrap()).unwrap();
        files.copy_out("a.pdf", &dir.path().join("out.pdf")).unwrap();
        assert_eq!((files.size("a.pdf"), fs::read(dir.path().join("out.pdf")).unwrap()), (Some(5), b"whole".to_vec()));
    }

    #[test]
    fn a_folder_or_a_missing_file_leaves_nothing_behind() {
        let dir = tempfile::tempdir().unwrap();
        let files = Attachments::new(&dir.path().join("vault"));
        assert!(files.add(dir.path()).is_err() && files.add(&dir.path().join("none")).is_err());
        assert!(!dir.path().join("vault").exists());
    }

    #[test]
    fn names_that_lead_out_are_refused() {
        let files = Attachments::new(Path::new("vault"));
        for name in ["", "..", "../A.md", "a/b", "..\\A.md", "C:x", "A.md:stream"] {
            assert!(files.path(name).is_err() && files.delete(name).is_err() && files.size(name).is_none(), "{name}");
        }
    }

    #[test]
    fn a_note_names_its_attachments() {
        let body = "![x](attachments/%D1%84%D0%BE%D1%82%D0%BE.png) и [📎 a (1)](attachments/a%20(1).pdf)\n[c](attachments/100%.txt)";
        for name in ["фото.png", "a (1).pdf", "100%.txt"] {
            assert!(is_named_in(body, name), "{name}");
        }
        assert!(!is_named_in(body, "a.pdf") && !is_named_in("attachments/a.pdf", "a.pdf"));
    }
}
