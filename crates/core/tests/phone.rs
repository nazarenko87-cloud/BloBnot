//! A vault in a cloud folder of a phone, which a PC changes too.
mod common;

use std::{
    cell::RefCell,
    fs,
    sync::{Arc, Mutex, atomic::Ordering::SeqCst},
    thread,
};

use blobnot_core::{
    error::Error,
    moment::Moment,
    saf::{Level, Saf, SafEntry, Step, walk},
    vault::{Shelf, Vault},
};
use common::{Phone, PhoneHome, titles};

fn phone() -> PhoneHome {
    PhoneHome::with(&[("A.md", "# A"), ("Work/B.md", "# B")])
}

fn body(vault: &Vault, path: &str) -> String {
    vault.note(path).unwrap().body.clone()
}

#[test]
fn an_edit_from_the_pc_is_kept_as_a_copy_beside_the_note() {
    let phone = phone();
    let vault = phone.open();
    phone.cloud.put("Work/B.md", "from the PC");
    vault.edit("Work/B.md", "from the phone").unwrap();
    vault.flush().unwrap();
    assert_eq!(phone.cloud.text("Work/B.md").unwrap(), "from the phone");
    let copies = phone.cloud.conflict_copies();
    assert!(copies.len() == 1 && copies[0].starts_with("Work/B (conflict "));
    assert_eq!(phone.cloud.text(&copies[0]).unwrap(), "from the PC");
}

#[test]
fn own_saves_and_files_that_are_gone_are_no_conflict() {
    let phone = phone();
    let vault = phone.open();
    for text in ["one", "one two"] {
        vault.edit("A.md", text).unwrap();
        vault.flush().unwrap();
    }
    phone.cloud.remove("A.md");
    vault.edit("A.md", "kept").unwrap();
    vault.flush().unwrap();
    assert_eq!(phone.cloud.text("A.md").unwrap(), "kept");
    assert!(phone.cloud.conflict_copies().is_empty());
}

#[test]
fn opening_a_note_shows_what_the_pc_wrote() {
    let phone = phone();
    let vault = phone.open();
    phone.cloud.put_at("A.md", "newer", 77_000);
    vault.select("A.md", Moment::now()).unwrap();
    let current = vault.current().unwrap();
    assert_eq!((current.body.as_str(), current.modified), ("newer", 77_000));
    vault.edit("A.md", "newer still").unwrap();
    vault.flush().unwrap();
    assert!(phone.cloud.conflict_copies().is_empty());
}

#[test]
fn a_note_shows_at_once_and_catches_up_with_its_file() {
    let phone = phone();
    let vault = phone.open();
    phone.cloud.put("Work/B.md", "newer");
    phone.cloud.read.lock().unwrap().clear();
    vault.show("Work/B.md").unwrap();
    assert_eq!(vault.current().unwrap().body, "# B");
    assert!(phone.cloud.read.lock().unwrap().is_empty());
    vault.show("A.md").unwrap();
    vault.catch_up("Work/B.md", Moment::now()).unwrap();
    assert_eq!((body(&vault, "Work/B.md"), vault.current().unwrap().title.clone()), ("newer".into(), "A".into()));
}

#[test]
fn a_quick_note_is_called_after_its_first_line() {
    let phone = phone();
    let vault = phone.open();
    let title = |title: &str, text: &str| vault.quick_note(title, text, "").unwrap().map(|n| n.title.clone());
    assert_eq!((title("", " \n "), title(" ", "")), (None, None));
    assert_eq!(title("", "\n Buy milk\nand bread\n\n").unwrap(), "Buy milk");
    assert_eq!(phone.cloud.text("Buy milk.md").unwrap(), "# Buy milk\n\n\n Buy milk\nand bread\n");
    assert_eq!(title("A", "text").unwrap(), "A (1)");
    assert_eq!(phone.cloud.text("A (1).md").unwrap(), "# A (1)\n\ntext\n");
    assert_eq!(title("Only a title", "").unwrap(), "Only a title");
    assert_eq!(title("", &"ї".repeat(80)).unwrap(), "ї".repeat(60));
    phone.cloud.writes_fail.store(true, SeqCst);
    assert!(vault.quick_note("", "kept on the page", "").is_err());
}

#[test]
fn nothing_is_overwritten_while_the_file_cannot_be_checked() {
    let phone = phone();
    let vault = phone.open();
    phone.cloud.put("A.md", "from the PC");
    phone.cloud.reads_fail.store(true, SeqCst);
    vault.edit("A.md", "from the phone").unwrap();
    assert!(vault.flush().is_err());
    assert_eq!(phone.cloud.text("A.md").unwrap(), "from the PC");
    assert!(vault.is_dirty() && vault.save_error().is_some());

    phone.cloud.reads_fail.store(false, SeqCst);
    vault.flush().unwrap();
    assert_eq!(phone.cloud.text("A.md").unwrap(), "from the phone");
    assert_eq!(phone.cloud.text(&phone.cloud.conflict_copies()[0]).unwrap(), "from the PC");
}

#[test]
fn text_typed_while_a_write_runs_is_kept_and_saved() {
    let phone = phone();
    let vault = phone.open();
    phone.cloud.writing.shut();
    vault.edit("A.md", "one").unwrap();
    thread::scope(|scope| {
        let first = scope.spawn(|| vault.flush());
        phone.cloud.writing.wait_for_someone();
        vault.edit("A.md", "one two").unwrap();
        assert!(vault.is_dirty());
        // One that comes second waits for the first.
        let second = scope.spawn(|| vault.flush());
        phone.cloud.writing.open();
        first.join().unwrap().unwrap();
        second.join().unwrap().unwrap();
    });
    assert_eq!((body(&vault, "A.md"), phone.cloud.text("A.md").unwrap()), ("one two".into(), "one two".into()));
    assert!(!vault.is_dirty() && phone.cloud.conflict_copies().is_empty());
}

#[test]
fn a_note_moves_to_another_folder_and_back() {
    let phone = phone();
    let vault = phone.open();
    vault.edit("A.md", "last words").unwrap();
    vault.move_note("A.md", "Work").unwrap();
    assert_eq!(phone.cloud.notes(), ["Work/A.md", "Work/B.md"]);
    assert_eq!(phone.cloud.text("Work/A.md").unwrap(), "last words");
    vault.move_note("Work/A.md", "").unwrap();
    assert_eq!(phone.cloud.notes(), ["A.md", "Work/B.md"]);
}

#[test]
fn a_move_that_could_not_remove_the_old_file_is_finished_later() {
    let phone = phone();
    let vault = phone.open();
    phone.cloud.deletes_fail.store(true, SeqCst);
    assert!(vault.move_note("A.md", "Work").is_err());
    assert_eq!((phone.cloud.text("A.md").unwrap(), body(&vault, "A.md")), ("# A".into(), "# A".into()));

    phone.cloud.deletes_fail.store(false, SeqCst);
    vault.reload().unwrap();
    vault.move_note("A.md", "Work").unwrap();
    assert_eq!(phone.cloud.notes(), ["Work/A.md", "Work/B.md"]);
    assert_eq!(titles(&vault.notes()), ["A", "B"]);
}

#[test]
fn a_moved_text_from_the_pc_is_no_conflict_later() {
    let phone = phone();
    let vault = phone.open();
    vault.edit("A.md", "mine").unwrap();
    vault.flush().unwrap();
    phone.cloud.put("A.md", "from the PC");
    vault.move_note("A.md", "Work").unwrap();
    assert_eq!(body(&vault, "Work/A.md"), "from the PC");
    vault.edit("Work/A.md", "from the PC, and me").unwrap();
    vault.flush().unwrap();
    assert!(phone.cloud.conflict_copies().is_empty());
}

#[test]
fn a_note_whose_archive_copy_fails_is_not_deleted() {
    let phone = phone();
    let vault = phone.open();
    phone.cloud.writes_fail.store(true, SeqCst);
    assert!(vault.put_away("A.md", Shelf::Archive).is_err());
    assert!(phone.cloud.changed.lock().unwrap().is_empty());
    assert!(vault.note("A.md").is_some());
}

#[test]
fn a_note_the_cloud_reads_as_empty_is_put_away_with_its_text() {
    let phone = phone();
    let vault = phone.open();
    phone.cloud.put("A.md", "");
    vault.put_away("A.md", Shelf::Archive).unwrap();
    assert_eq!(phone.cloud.text("_archive/A.md").unwrap(), "# A");
}

#[test]
fn a_deleted_folder_takes_no_file_with_it() {
    let phone = phone();
    let vault = phone.open();
    phone.cloud.put("Work/plan.pdf", "not a note");
    assert!(vault.delete_folder("Work").is_err());
    assert_eq!(phone.cloud.text("Work/plan.pdf").unwrap(), "not a note");
    assert_eq!(phone.cloud.text("_archive/B.md").unwrap(), "# B");
    phone.cloud.remove("Work/plan.pdf");
    vault.delete_folder("Work").unwrap();
}

#[test]
fn a_folder_with_a_note_that_reads_as_empty_is_not_deleted() {
    let phone = phone();
    let vault = phone.open();
    phone.cloud.put("Work/B.md", "");
    assert!(vault.delete_folder("Work").is_err());
    assert!(phone.cloud.text("Work/B.md").is_some() && phone.cloud.text("_archive/B.md").is_none());
}

#[test]
fn hot_tasks_the_cloud_gave_as_empty_are_not_written_over() {
    const TASKS: &str = "# Hot tasks\n\n- [ ] from the PC\n";
    let phone = PhoneHome::with(&[("_hot/tasks.md", TASKS)]);
    *phone.cloud.unfetched.lock().unwrap() = vec!["_hot/tasks.md".into()];
    let vault = phone.open();
    vault.reload().unwrap();
    assert!(vault.hot_error().is_some());
    assert!(vault.add_hot("from the phone").is_err());
    assert_eq!(phone.cloud.text("_hot/tasks.md").unwrap(), TASKS);

    phone.cloud.unfetched.lock().unwrap().clear();
    vault.add_hot("from the phone").unwrap();
    let written = phone.cloud.text("_hot/tasks.md").unwrap();
    assert!(written.contains("from the PC") && written.matches("from the phone").count() == 1, "{written}");
}

#[test]
fn an_archive_the_cloud_gave_as_empty_is_not_written_over() {
    let phone = PhoneHome::with(&[
        ("_hot/tasks.md", "- [x] ancient ✓ 2020-01-01 10:00\n"),
        ("_hot/archive.md", "- [x] older ✓ 2019-01-01 10:00\n"),
    ]);
    *phone.cloud.unfetched.lock().unwrap() = vec!["_hot/archive.md".into()];
    let vault = phone.open();
    vault.reload().unwrap();
    assert!(vault.hot_error().is_some() && vault.load_hot_archive().is_err());
    assert!(phone.cloud.text("_hot/archive.md").unwrap().contains("older"));
    assert!(phone.cloud.text("_hot/tasks.md").unwrap().contains("ancient"));
}

#[test]
fn hot_tasks_start_in_a_vault_without_them_and_in_an_empty_file() {
    for files in [&[][..], &[("_hot/tasks.md", "")]] {
        let phone = PhoneHome::with(files);
        phone.open().add_hot("first").unwrap();
        assert!(phone.cloud.text("_hot/tasks.md").unwrap().contains("first"));
    }
}

/// The cloud does not answer a refresh until `meanwhile` is done.
fn refresh_slowly(phone: &PhoneHome, vault: &Vault, meanwhile: impl FnOnce()) {
    phone.cloud.listing.shut();
    thread::scope(|scope| {
        let refresh = scope.spawn(|| vault.reload());
        phone.cloud.listing.wait_for_someone();
        meanwhile();
        phone.cloud.listing.open();
        refresh.join().unwrap().unwrap();
    });
}

#[test]
fn the_copy_shows_first_then_only_news_is_read() {
    let phone = phone();
    drop(phone.open());
    phone.cloud.put("A.md", "from the PC");
    phone.cloud.put("New.md", "new");
    phone.cloud.remove("Work/B.md");

    let vault = phone.open();
    assert!(vault.is_from_copy() && phone.cloud.read.lock().unwrap().is_empty());
    assert_eq!((titles(&vault.notes()), vault.folders()), (vec!["A", "B"], vec!["Work".to_string()]));
    assert_eq!(body(&vault, "A.md"), "# A");

    vault.reload().unwrap();
    assert!(!vault.is_from_copy());
    assert_eq!(titles(&vault.notes()), ["A", "New"]);
    assert_eq!(body(&vault, "A.md"), "from the PC");
    assert!(phone.cloud.changed.lock().unwrap().is_empty(), "opening writes nothing to the vault");
}

#[test]
fn unchanged_notes_are_not_read_again() {
    let phone = phone();
    drop(phone.open());
    let vault = phone.open();
    vault.reload().unwrap();
    assert_eq!(*phone.cloud.read.lock().unwrap(), ["_hot/tasks.md"]);
}

#[test]
fn an_edit_made_on_an_old_copy_keeps_the_pcs_text_too() {
    let phone = phone();
    drop(phone.open());
    phone.cloud.put("A.md", "from the PC");
    let vault = phone.open();
    vault.edit("A.md", "from the phone").unwrap();
    vault.flush().unwrap();
    vault.reload().unwrap();
    assert_eq!(phone.cloud.text("A.md").unwrap(), "from the phone");
    assert_eq!(phone.cloud.text(&phone.cloud.conflict_copies()[0]).unwrap(), "from the PC");
    assert_eq!((body(&vault, "A.md"), vault.notes().len()), ("from the phone".into(), 3));
}

#[test]
fn a_slow_refresh_does_not_undo_what_was_done_meanwhile() {
    let phone = PhoneHome::with(&[("A.md", "# A"), ("Gone.md", "x"), ("Saved.md", "x")]);
    let vault = phone.open();
    refresh_slowly(&phone, &vault, || {
        vault.edit("Saved.md", "saved meanwhile").unwrap();
        vault.flush().unwrap();
        vault.put_away("Gone.md", Shelf::Trash).unwrap();
        vault.create_note("Made", "", None).unwrap();
        vault.edit("A.md", "typed meanwhile").unwrap();
    });
    assert_eq!(titles(&vault.notes()), ["A", "Made", "Saved"]);
    assert_eq!(body(&vault, "Saved.md"), "saved meanwhile");
    assert_eq!(body(&vault, "A.md"), "typed meanwhile");
    vault.flush().unwrap();
    assert_eq!(phone.cloud.text("A.md").unwrap(), "typed meanwhile");
    assert!(phone.cloud.conflict_copies().is_empty());
}

#[test]
fn a_rename_waits_until_the_names_in_the_folder_are_known() {
    let phone = phone();
    let vault = phone.open();
    phone.cloud.put("Taken.md", "mine");
    phone.cloud.listing.shut();
    thread::scope(|scope| {
        scope.spawn(|| vault.reload());
        phone.cloud.listing.wait_for_someone();
        let rename = scope.spawn(|| vault.rename_note("A.md", "Taken"));
        phone.cloud.listing.open();
        assert_eq!(rename.join().unwrap().unwrap().unwrap().title, "Taken (1)");
    });
    assert_eq!(phone.cloud.text("Taken.md").unwrap(), "mine");
}

#[test]
fn only_saved_text_gets_into_the_copy() {
    let phone = phone();
    let vault = phone.open();
    vault.edit("Work/B.md", "saved").unwrap();
    vault.flush().unwrap();
    phone.cloud.writes_fail.store(true, SeqCst);
    vault.edit("A.md", "never saved").unwrap();
    assert!(vault.flush().is_err());
    vault.save_copy().unwrap();
    let copy = fs::read_to_string(phone.copy()).unwrap();
    assert!(!copy.contains("never saved") && copy.contains("# A") && copy.contains("saved"));
    drop(vault);
    assert_eq!(body(&phone.open(), "Work/B.md"), "saved");
}

#[test]
fn secret_notes_are_left_out_of_the_copy() {
    let phone = phone();
    let vault = phone.open();
    vault.toggle_secret("A").unwrap();
    assert!(!fs::read_to_string(phone.copy()).unwrap().contains("# A"));
    drop(vault);

    let vault = phone.open();
    assert_eq!(titles(&vault.notes()), ["B"]);
    vault.reload().unwrap();
    assert_eq!(titles(&vault.notes()), ["A", "B"]);
    assert!(!fs::read_to_string(phone.copy()).unwrap().contains("# A"));
}

#[test]
fn a_note_the_cloud_gave_as_empty_is_not_remembered_empty() {
    let phone = phone();
    let vault = phone.open();
    phone.cloud.put_at("A.md", "", 90_000);
    vault.reload().unwrap();
    drop(vault);
    phone.cloud.put_at("A.md", "here it is", 90_000);
    let vault = phone.open();
    vault.reload().unwrap();
    assert_eq!(body(&vault, "A.md"), "here it is");
}

#[test]
fn without_the_cloud_the_copy_stays_and_the_refresh_says_so() {
    let phone = phone();
    drop(phone.open());
    let vault = phone.open();
    phone.cloud.reads_fail.store(true, SeqCst);
    assert!(vault.reload().is_err());
    assert_eq!(titles(&vault.notes()), ["A", "B"]);
    phone.cloud.reads_fail.store(false, SeqCst);
    vault.reload().unwrap();
}

#[test]
fn a_damaged_copy_only_makes_the_start_slower() {
    let phone = phone();
    drop(phone.open());
    fs::write(phone.copy(), "{\"version\":2,\"vault\":\"content://vault\",\"notes\":[{").unwrap();
    let vault = phone.open();
    assert!(!vault.is_from_copy());
    assert_eq!(titles(&vault.notes()), ["A", "B"]);
}

/// A level of folders "a" (with "a/b" inside) and "c".
fn level(uri: Option<&str>) -> Result<Level, Error> {
    let entry = |name: &str, uri: &str| SafEntry { rel_path: name.into(), modified: 1, uri: Some(uri.into()) };
    match uri {
        None => Ok(Level { notes: vec![entry("1.md", "1")], dirs: vec![entry("a", "A"), entry("c", "C")] }),
        Some("A") => Ok(Level { notes: vec![entry("2.md", "2")], dirs: vec![entry("b", "B")] }),
        Some("B") => Ok(Level { notes: vec![entry("3.md", "3")], dirs: vec![] }),
        _ => Ok(Level::default()),
    }
}

#[test]
fn every_folder_is_looked_into_and_told() {
    let told = RefCell::new(Vec::new());
    let notes = walk(level, &|done, total| told.borrow_mut().push((done, total))).unwrap();
    let paths: Vec<&str> = notes.iter().map(|e| e.rel_path.as_str()).collect();
    assert_eq!(paths, ["1.md", "a/2.md", "a/b/3.md"]);
    assert_eq!(*told.borrow(), [(1, 3), (3, 4), (4, 4)]);
}

#[test]
fn a_folder_that_cannot_be_listed_is_an_error() {
    let broken = |uri: Option<&str>| match uri {
        Some("B") => Err(Error::Unreachable("B".into())),
        uri => level(uri),
    };
    assert!(walk(broken, &|_, _| ()).is_err());
}

#[test]
fn a_refresh_tells_how_many_changed_notes_are_left() {
    let phone = phone();
    drop(phone.open());
    phone.cloud.put("A.md", "from the PC");
    phone.cloud.put("New.md", "new");
    let told = Arc::new(Mutex::new(Vec::new()));
    let heard = told.clone();
    let backend = Saf::new("content://vault", Phone(phone.cloud.clone()))
        .telling(move |p| heard.lock().unwrap().push((p.step, p.done, p.total)));
    let vault = Vault::open(Box::new(backend), phone.dir.path(), Some(phone.copy())).unwrap();
    vault.reload().unwrap();
    let steps = [(Step::Folders, 1, 1), (Step::Notes, 0, 2), (Step::Notes, 1, 2), (Step::Notes, 2, 2)];
    assert_eq!(*told.lock().unwrap(), steps);
    told.lock().unwrap().clear();
    vault.reload().unwrap();
    assert_eq!(*told.lock().unwrap(), steps[..1], "nothing changed, nothing is read");
}
