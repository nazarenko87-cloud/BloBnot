//! A vault in a folder of a PC, which other PCs change too.
mod common;

use std::fs;

use blobnot_core::{
    error::Error,
    line_reminders::build_tag,
    moment::Moment,
    note::Note,
    vault::{Due, Shelf, Vault},
};
use common::{Pc, at, titles};

fn pc() -> Pc {
    Pc::with(&[("A.md", "# A"), ("B.md", "# B\n[[A]]"), ("Work/W.md", "# W")])
}

fn body(vault: &Vault, path: &str) -> String {
    vault.note(path).unwrap().body.clone()
}

#[test]
fn overlapping_saves_end_with_the_newest_text() {
    let pc = pc();
    let vault = pc.open();
    for i in 0..60 {
        std::thread::scope(|scope| {
            vault.edit("A.md", format!("one {i} {}", "x".repeat(100_000))).unwrap();
            scope.spawn(|| vault.flush());
            std::thread::sleep(std::time::Duration::from_micros(300 * (i % 20)));
            vault.edit("A.md", format!("two {i}")).unwrap();
            vault.flush().unwrap();
        });
        assert_eq!(pc.read("A.md"), format!("two {i}"));
    }
    assert!(vault.take_conflicts().is_empty() && !vault.is_dirty());
}

#[test]
fn a_failed_write_keeps_the_edit_and_says_so() {
    let pc = pc();
    let vault = pc.open();
    // A folder in the file's place: every write fails.
    fs::remove_file(pc.at("A.md")).unwrap();
    fs::create_dir(pc.at("A.md")).unwrap();
    vault.edit("A.md", "precious").unwrap();
    assert!(vault.flush().is_err());
    assert!(vault.is_dirty() && vault.save_error().is_some());
    // The note cannot be put away with its last words missing either.
    assert!(vault.put_away("A.md", Shelf::Trash).is_err());
    assert_eq!(body(&vault, "A.md"), "precious");

    fs::remove_dir(pc.at("A.md")).unwrap();
    vault.flush().unwrap();
    assert!(!vault.is_dirty() && vault.save_error().is_none());
    assert_eq!(pc.read("A.md"), "precious");
}

#[test]
fn an_edit_from_another_pc_is_kept_as_a_copy() {
    let pc = pc();
    let vault = pc.open();
    pc.edit_elsewhere("A.md", "from the other PC");
    vault.edit("A.md", "from this PC").unwrap();
    vault.flush().unwrap();

    assert_eq!(pc.read("A.md"), "from this PC");
    assert_eq!(pc.conflict_copies(), ["from the other PC"]);
    let conflict = &vault.take_conflicts()[0];
    assert_eq!(conflict.title, "A");
    assert!(titles(&vault.notes()).contains(&conflict.copy.as_str()));
}

#[test]
fn own_saves_are_no_conflict() {
    let pc = pc();
    let vault = pc.open();
    for text in ["first", "second"] {
        vault.edit("A.md", text).unwrap();
        vault.flush().unwrap();
    }
    assert!(pc.conflict_copies().is_empty());
}

#[test]
fn text_typed_over_an_outside_change_is_saved_with_a_copy() {
    let pc = pc();
    let vault = pc.open();
    vault.edit("A.md", "mine").unwrap();
    pc.edit_elsewhere("A.md", "theirs");
    vault.reload().unwrap();
    vault.edit("A.md", "mine, more").unwrap();
    vault.flush().unwrap();
    assert_eq!(pc.read("A.md"), "mine, more");
    assert_eq!(pc.conflict_copies(), ["theirs"]);
}

#[test]
fn opening_a_note_picks_up_a_newer_file() {
    let pc = pc();
    let vault = pc.open();
    pc.edit_elsewhere("B.md", "from the other PC");
    let before = vault.reload_count();
    vault.select("B.md", Moment::now()).unwrap();
    assert_eq!(vault.current().unwrap().body, "from the other PC");
    assert!(vault.reload_count() > before);
}

#[test]
fn a_new_note_never_replaces_a_file() {
    let pc = pc();
    let vault = pc.open();
    pc.put("Plan.md", "written at home"); // the list does not know it yet
    let note = vault.create_note("Plan", "", None).unwrap();
    assert_eq!((note.title.as_str(), note.body.as_str()), ("Plan (1)", "# Plan (1)\n\n"));
    assert_eq!(vault.created().unwrap().path, note.path);
    assert_eq!(vault.create_note("a", "", None).unwrap().title, "a (1)");
    assert_eq!(vault.create_note("a/b: c?", "Work", Some("text")).unwrap().path, "Work/a-b- c-.md");
    assert_eq!((pc.read("Plan.md"), pc.read("A.md")), ("written at home".into(), "# A".into()));
    assert_eq!(pc.read("Work/a-b- c-.md"), "text");
}

#[test]
fn a_field_edit_keeps_what_another_pc_wrote() {
    let pc = pc();
    let vault = pc.open();
    pc.edit_elsewhere("A.md", "changed at home");
    vault.set_property("A.md", "status", "ok").unwrap();
    assert_eq!(pc.read("A.md"), "---\nstatus: ok\n---\nchanged at home");
}

#[test]
fn a_rename_takes_the_heading_links_and_records_along() {
    let pc = Pc::with(&[
        ("Plan.md", "# Plan\n\nbody"),
        ("Links.md", "# Links\n[[Plan]], [[plan|the plan]], [[Plan#Goals]], [[Planet]]"),
    ]);
    let vault = pc.open();
    vault.files().pinned.toggle("Plan").unwrap();
    vault.select("Plan.md", Moment::now()).unwrap();
    pc.edit_elsewhere("Links.md", "[[Plan]], [[plan|the plan]], [[Plan#Goals]], [[Planet]]\nadded at home");

    let renamed = vault.rename_note("Plan.md", "Roadmap").unwrap().unwrap();
    assert_eq!((renamed.path.as_str(), renamed.body.as_str()), ("Roadmap.md", "# Roadmap\n\nbody"));
    assert!(!pc.has("Plan.md"));
    assert_eq!(pc.read("Roadmap.md"), "# Roadmap\n\nbody");
    assert_eq!(pc.read("Links.md"), "[[Roadmap]], [[Roadmap|the plan]], [[Roadmap#Goals]], [[Planet]]\nadded at home");
    assert_eq!(pc.read("pinned.json"), "[\"Roadmap\"]");
    assert_eq!(pc.read("recent.json"), "[\"Roadmap\"]");
    assert_eq!(vault.current().unwrap().title, "Roadmap");
    assert!(titles(&vault.open_tabs()).contains(&"Roadmap"));
}

#[test]
fn a_rename_does_not_replace_a_note_or_do_nothing_by_mistake() {
    let pc = pc();
    let vault = pc.open();
    assert!(vault.rename_note("A.md", "   ").unwrap().is_none());
    assert!(vault.rename_note("A.md", "A").unwrap().is_none());
    assert_eq!(vault.rename_note("A.md", "b").unwrap().unwrap().title, "b (1)");
    assert_eq!(vault.rename_note("B.md", "b").unwrap().unwrap().title, "b"); // letter case only
    assert_eq!(pc.read("b.md"), "# b\n[[b (1)]]");
    // One the list does not know yet.
    pc.put("Taken.md", "mine");
    assert_eq!(vault.rename_note("b.md", "Taken").unwrap_err(), Error::NameTaken("Taken".into()));
    assert_eq!(pc.read("Taken.md"), "mine");
}

#[test]
fn a_rename_whose_links_fail_still_points_at_the_new_file() {
    let pc = pc();
    let vault = pc.open();
    vault.files().pinned.toggle("A").unwrap();
    vault.select("A.md", Moment::now()).unwrap();
    fs::remove_file(pc.at("B.md")).unwrap();
    fs::create_dir(pc.at("B.md")).unwrap();
    vault.rename_note("A.md", "Renamed").unwrap();
    assert!(pc.has("Renamed.md") && !pc.has("A.md"));
    assert!(vault.files().pinned.has("Renamed"));

    fs::remove_dir(pc.at("B.md")).unwrap();
    vault.edit(&vault.current().unwrap().path, "more").unwrap();
    vault.flush().unwrap();
    assert!(!pc.has("A.md"));
    assert_eq!((pc.read("Renamed.md"), pc.read("B.md")), ("more".into(), "# B\n[[Renamed]]".into()));
}

#[test]
fn a_moved_note_keeps_its_text_tab_and_later_edits() {
    let pc = pc();
    let vault = pc.open();
    vault.select("A.md", Moment::now()).unwrap();
    vault.edit("A.md", "last words").unwrap();
    vault.move_note("A.md", "Work").unwrap();
    assert!(!pc.has("A.md"));
    assert_eq!(pc.read("Work/A.md"), "last words");
    assert_eq!(vault.current().unwrap().path, "Work/A.md");
    assert_eq!(titles(&vault.open_tabs()), ["A"]);
    vault.edit("Work/A.md", "more").unwrap();
    vault.flush().unwrap();
    assert!(!pc.has("A.md"));
    assert_eq!(pc.read("Work/A.md"), "more");
}

#[test]
fn a_move_never_replaces_a_note() {
    let pc = pc();
    let vault = pc.open();
    pc.put("Work/A.md", "another");
    assert_eq!(vault.move_note("A.md", "Work").unwrap().title, "A (1)");
    assert_eq!((pc.read("Work/A.md"), pc.read("Work/A (1).md")), ("another".into(), "# A".into()));
}

#[test]
fn a_note_in_an_old_encoding_keeps_its_words() {
    let pc = Pc::with(&[]);
    fs::write(pc.at("Old.md"), b"\xcf\xf0\xe8\xe2\xe5\xf2\n").unwrap();
    let vault = pc.open();
    vault.edit("Old.md", format!("{}more", vault.note("Old.md").unwrap().body)).unwrap();
    vault.flush().unwrap();
    assert_eq!(pc.read("Old.md"), "Привет\nmore");
}

#[test]
fn a_deleted_note_leaves_the_marks_to_another_of_its_name() {
    let pc = Pc::with(&[("Work/Plan.md", "work"), ("Home/Plan.md", "home")]);
    let vault = pc.open();
    let files = vault.files();
    files.pinned.toggle("Plan").unwrap();
    files.secret.toggle("Plan").unwrap();
    vault.set_reminder("Plan", Some(at("2030-01-01T10:00"))).unwrap();
    vault.put_away("Work/Plan.md", Shelf::Trash).unwrap();
    assert!(files.pinned.has("Plan") && files.secret.has("Plan") && files.reminders.has("Plan"));
    vault.put_away("Home/Plan.md", Shelf::Trash).unwrap();
    assert!(!files.pinned.has("Plan") && !files.secret.has("Plan") && !files.reminders.has("Plan"));
}

#[test]
fn a_note_with_another_name_leaves_the_marks_to_its_namesake_too() {
    let pc = Pc::with(&[("Work/Plan.md", "work"), ("Home/Plan.md", "home"), ("Plan.md", "root")]);
    let vault = pc.open();
    let files = vault.files();
    files.pinned.toggle("Plan").unwrap();
    files.secret.toggle("Plan").unwrap();
    let is_marked = |title: &str| (files.pinned.has(title), files.secret.has(title));

    vault.rename_note("Work/Plan.md", "Budget").unwrap();
    assert_eq!((is_marked("Budget"), is_marked("Plan")), ((true, true), (true, true)));
    // The name is taken there, so that it gets another one.
    assert_eq!(vault.move_note("Plan.md", "Home").unwrap().title, "Plan (1)");
    assert_eq!((is_marked("Plan (1)"), is_marked("Plan")), ((true, true), (true, true)));
    // The last of its name takes them along.
    vault.rename_note("Home/Plan.md", "House").unwrap();
    assert_eq!((is_marked("House"), is_marked("Plan")), ((true, true), (false, false)));
}

#[test]
fn a_deleted_note_stays_deleted_and_can_be_taken_back() {
    let pc = pc();
    let vault = pc.open();
    vault.files().pinned.toggle("W").unwrap();
    vault.select("Work/W.md", Moment::now()).unwrap();
    vault.edit("Work/W.md", "typed just now").unwrap();
    let title = vault.put_away("Work/W.md", Shelf::Trash).unwrap();
    vault.flush().unwrap();
    vault.reload().unwrap();
    assert!(!pc.has("Work/W.md") && vault.note("Work/W.md").is_none());
    assert!(!vault.files().pinned.has("W"));
    assert_eq!(vault.edit("Work/W.md", "late"), Err(Error::NoNote("Work/W.md".into())));
    assert_eq!(vault.load_shelf(Shelf::Trash).unwrap()[0].body, "typed just now");

    vault.undo_delete(&title, Moment::now()).unwrap();
    assert_eq!(vault.current().unwrap().path, "Work/W.md");
    assert_eq!(pc.read("Work/W.md"), "typed just now");
    assert!(vault.load_shelf(Shelf::Trash).unwrap().is_empty());
}

#[test]
fn a_deleted_folder_comes_back_note_by_note() {
    let pc = pc();
    let vault = pc.open();
    pc.put("Work/Deep/X.md", "deep");
    pc.put("projectorder.json", "[\"Work\",\"Home\"]");
    vault.reload().unwrap();
    vault.files().folder_colours.set("Work", Some(2));
    vault.files().sync().unwrap();
    vault.delete_folder("Work").unwrap();
    assert!(vault.folders().is_empty() && !pc.has("Work"));
    assert_eq!((pc.read("project_colors.json"), pc.read("projectorder.json")), ("{}".into(), "[\"Home\"]".into()));
    let archived = vault.load_shelf(Shelf::Archive).unwrap();
    assert_eq!(titles(&archived), ["W", "X"]);
    vault.restore(&archived[0], Shelf::Archive).unwrap();
    assert_eq!((pc.read("Work/W.md"), vault.folders()), ("# W".into(), vec!["Work".into()]));
    vault.delete_forever(&archived[1]).unwrap();
    assert!(vault.load_shelf(Shelf::Archive).unwrap().is_empty());
}

#[test]
fn other_files_of_a_deleted_folder_go_to_the_trash() {
    let pc = pc();
    let vault = pc.open();
    pc.put("Work/Pictures/a.png", "picture");
    pc.put("Work/price.xlsx", "table");
    vault.delete_folder("Work").unwrap();
    assert!(!pc.has("Work") && pc.has("_archive/W.md"));
    assert_eq!(
        (pc.read(".trash/Work/Pictures/a.png"), pc.read(".trash/Work/price.xlsx")),
        ("picture".into(), "table".into())
    );

    // The files of the first one stay when the next is called the same.
    vault.create_folder("Work").unwrap();
    pc.put("Work/price.xlsx", "another");
    vault.delete_folder("Work").unwrap();
    assert_eq!(
        (pc.read(".trash/Work/price.xlsx"), pc.read(".trash/Work (1)/price.xlsx")),
        ("table".into(), "another".into())
    );
}

#[test]
fn a_folder_delete_that_fails_can_be_finished() {
    let pc = pc();
    let vault = pc.open();
    pc.put("_archive", "a file where the archive goes");
    assert!(vault.delete_folder("Work").is_err());
    assert_eq!((vault.folders(), pc.read("Work/W.md")), (vec!["Work".to_string()], "# W".into()));
    assert!(vault.note("Work/W.md").is_some());

    fs::remove_file(pc.at("_archive")).unwrap();
    vault.delete_folder("Work").unwrap();
    assert!(!pc.has("Work") && pc.has("_archive/W.md"));
}

#[test]
fn a_folder_is_renamed_even_if_its_place_cannot_be_written() {
    let pc = pc();
    let vault = pc.open();
    fs::create_dir(pc.at("projectorder.json")).unwrap();
    assert_eq!(vault.rename_folder("Work", "Clients"), Ok(true));
    assert_eq!((vault.folders()[0].as_str(), pc.has("Clients/W.md"), pc.has("Work")), ("Clients", true, false));
}

#[test]
fn a_locked_list_of_places_is_not_written_over() {
    let pc = Pc::with(&[("Work/Plan.md", "work"), ("Home/List.md", "home")]);
    let vault = pc.open();
    vault.put_away("Work/Plan.md", Shelf::Trash).unwrap();
    // A folder in the file's place cannot be read, much like a locked file.
    let list = pc.at(".trash/.origins.json");
    fs::rename(&list, pc.at("aside")).unwrap();
    fs::create_dir(&list).unwrap();
    vault.put_away("Home/List.md", Shelf::Trash).unwrap();
    assert!(!pc.has(".trash/..origins.json.tmp"), "nothing was written");
    fs::remove_dir(&list).unwrap();
    fs::rename(pc.at("aside"), &list).unwrap();
    vault.undo_delete("Plan", Moment::now()).unwrap();
    assert_eq!(pc.read("Work/Plan.md"), "work");
}

#[test]
fn a_renamed_folder_keeps_its_notes_colour_place_and_tabs() {
    let pc = pc();
    fs::create_dir(pc.at("Home")).unwrap();
    let vault = pc.open();
    vault.files().folder_colours.set("Work", Some(2));
    vault.reorder_folders(1, 0).unwrap();
    assert_eq!(vault.folders(), ["Work", "Home"]);
    vault.select("Work/W.md", Moment::now()).unwrap();
    vault.edit("Work/W.md", "last words").unwrap();

    assert_eq!(vault.rename_folder("Work", "home"), Err(Error::NameTaken("home".into())));
    assert_eq!(vault.rename_folder("Work", " "), Ok(false));
    assert_eq!(vault.rename_folder("Work", "Clients"), Ok(true));
    assert_eq!(vault.folders(), ["Clients", "Home"]);
    assert_eq!(vault.files().folder_colours.get("Clients"), Some(2));
    assert_eq!(vault.current().unwrap().path, "Clients/W.md");
    assert!(titles(&vault.open_tabs()).contains(&"W"));
    assert_eq!((pc.read("Clients/W.md"), pc.has("Work")), ("last words".into(), false));
}

#[test]
fn a_folder_cannot_take_a_name_kept_for_the_vault() {
    let pc = pc();
    let vault = pc.open();
    for name in ["attachments", "_Archive", ".git", "  "] {
        assert!(vault.create_folder(name).is_err(), "{name}");
    }
    assert!(vault.rename_folder("Work", "_archive").is_err());
    assert_eq!(vault.create_folder("Plans/2027").unwrap(), "Plans-2027");
    #[cfg(windows)]
    assert_eq!(vault.create_folder("WORK").unwrap(), "Work");
}

#[test]
fn a_refresh_reads_only_what_changed_and_keeps_the_place() {
    let pc = pc();
    let vault = pc.open();
    let a = vault.note("A.md").unwrap();
    vault.select("Work/W.md", Moment::now()).unwrap();
    pc.edit_elsewhere("B.md", "new B");
    fs::rename(pc.at("Work/W.md"), pc.at("W.md")).unwrap();
    vault.reload().unwrap();
    assert!(std::sync::Arc::ptr_eq(&vault.note("A.md").unwrap(), &a));
    assert_eq!(body(&vault, "B.md"), "new B");
    assert_eq!(vault.current().unwrap().path, "W.md");
}

#[test]
fn a_vault_that_went_away_is_not_an_empty_one() {
    let pc = pc();
    fs::create_dir(pc.at("vault")).unwrap();
    pc.put("vault/N.md", "text");
    let disk = blobnot_core::disk::Disk::new(pc.at("vault"));
    let vault = Vault::open(Box::new(disk), pc.dir.path(), None).unwrap();
    fs::rename(pc.at("vault"), pc.at("elsewhere")).unwrap();
    assert!(vault.reload().is_err());
    assert_eq!(body(&vault, "N.md"), "text");
}

#[test]
fn a_note_that_cannot_be_read_does_not_stop_the_others() {
    let pc = pc();
    let vault = pc.open();
    #[cfg(windows)]
    {
        use std::os::windows::fs::OpenOptionsExt;
        // Held by another program, as a sync client may do.
        let _locked = fs::File::options().write(true).share_mode(0).open(pc.at("A.md")).unwrap();
        assert_eq!(pc.open().skipped(), ["A"]);
        assert_eq!(titles(&pc.open().notes()), ["B", "W"]);
        vault.reload().unwrap();
    }
    assert_eq!(body(&vault, "A.md"), "# A");
}

#[test]
fn paths_do_not_lead_out_of_the_vault() {
    use blobnot_core::backend::Backend;
    let pc = pc();
    let disk = blobnot_core::disk::Disk::new(pc.at("Work"));
    // Elsewhere a backslash is a letter like any other.
    let of_windows = if cfg!(windows) { "..\\A.md" } else { "" };
    for path in ["../A.md", "x/../../A.md", "/A.md", "", of_windows] {
        assert!(disk.write_text(path, "out").is_err(), "{path}");
        assert!(disk.write(&Note::new(path, "out", 0)).is_err(), "{path}");
    }
    assert_eq!(pc.read("A.md"), "# A");
}

/// On Windows the two are one file, see `b` above.
#[test]
#[cfg(target_os = "linux")]
fn another_note_in_other_letter_case_is_not_written_over() {
    let pc = pc();
    pc.put("a.md", "the small one");
    let vault = pc.open();
    assert!(vault.rename_note("A.md", "a").is_err());
    assert_eq!((pc.read("A.md"), pc.read("a.md")), ("# A".into(), "the small one".into()));
    pc.put("work/N.md", "n");
    vault.reload().unwrap();
    assert!(vault.rename_folder("Work", "work").is_err());
    assert_eq!(vault.rename_note("B.md", "b").unwrap().unwrap().title, "b");
}

#[test]
fn reminders_come_due_and_can_be_put_off() {
    let pc = pc();
    let vault = pc.open();
    let (now, later) = (at("2030-01-02T10:00"), at("2030-01-03T10:00"));
    let past = at("2030-01-01T09:00");
    assert_eq!(vault.check_due(now), None);
    vault.set_reminder("A", Some(past)).unwrap();
    vault.edit("B.md", format!("call {}", build_tag(past))).unwrap();
    vault.add_event("Dentist", past).unwrap();
    assert!(vault.has_reminder(&vault.note("B.md").unwrap()));

    let of_note = vault.check_due(now).unwrap();
    assert_eq!(of_note, Due::Note { title: "A".into() });
    vault.settle(&of_note, now, Some(later)).unwrap();
    assert_eq!(vault.files().reminders.get("A"), Some(later));

    let of_line = vault.check_due(now).unwrap();
    assert_eq!(of_line, Due::Line { path: "B.md".into(), title: "B".into() });
    vault.settle(&of_line, now, Some(later)).unwrap();
    assert_eq!(pc.read("B.md"), format!("call {}", build_tag(later)));

    let of_event = vault.check_due(now).unwrap();
    assert!(matches!(&of_event, Due::Event { title, .. } if title == "Dentist"));
    vault.settle(&of_event, now, None).unwrap();
    assert_eq!((vault.check_due(now), pc.read("calendar_events.json")), (None, "[]".into()));
}

#[test]
fn opening_a_note_clears_its_past_reminders() {
    let pc = pc();
    let vault = pc.open();
    let (now, past, future) = (at("2030-01-02"), at("2030-01-01"), at("2030-01-03"));
    vault.set_reminder("A", Some(past)).unwrap();
    vault.set_reminder("B", Some(future)).unwrap();
    pc.edit_elsewhere("A.md", &format!("x {}y", build_tag(past)));
    vault.select("A.md", now).unwrap();
    vault.select("B.md", now).unwrap();
    assert_eq!(pc.read("A.md"), "x y");
    assert!(pc.conflict_copies().is_empty());
    assert_eq!(pc.read("reminders.json"), "{\"B\":\"2030-01-03T00:00:00.000\"}");
}

#[test]
fn tabs_close_and_recent_notes_are_remembered() {
    let pc = pc();
    let vault = pc.open();
    for path in ["B.md", "Work/W.md", "B.md"] {
        vault.select(path, Moment::now()).unwrap();
    }
    assert_eq!(titles(&vault.open_tabs()), ["A", "B", "W"]);
    vault.close_tab("B.md");
    assert_eq!(vault.current().unwrap().title, "W");
    assert_eq!(titles(&pc.open().recent()), ["B", "W"]);
}

#[test]
fn a_note_of_a_template_has_its_own_heading() {
    let text = "---\nkind: call\n---\n# Meeting\r\n\n## Who\n# Meeting\n";
    let pc = Pc::with(&[("_templates/Meeting.md", text), ("New.md", "")]);
    let vault = pc.open();
    let template = &vault.load_templates().unwrap()[0];
    assert_eq!(vault.create_from(template, "New", "").unwrap().path, "New (1).md");
    assert_eq!(pc.read("New (1).md"), text.replacen("# Meeting", "# New (1)", 1));
    assert_eq!(pc.read("_templates/Meeting.md"), text);
}

#[test]
fn the_own_glyph_of_a_note_wins_over_that_of_its_tag() {
    let pc = Pc::with(&[("A.md", "body #work"), ("glyphs.json", "{\"work\":\"💼\"}")]);
    let vault = pc.open();
    let note = vault.note("A.md").unwrap();
    assert_eq!(vault.glyph_of(&note).as_deref(), Some("💼"));
    vault.files().note_glyphs.set("A", Some("🚀".into()));
    assert_eq!(vault.glyph_of(&note).as_deref(), Some("🚀"));
}

#[test]
fn opening_a_vault_changes_nothing_in_it() {
    let pc = pc();
    pc.put("_templates/T.md", "template");
    pc.put("_hot/tasks.md", "- [ ] by hand\n");
    let files = || {
        let mut all = Vec::new();
        for dir in ["", "Work", "_templates", "_hot"] {
            for file in fs::read_dir(pc.at(dir)).unwrap().map(Result::unwrap) {
                // Windows tells the time of a folder late.
                if file.path().is_file() {
                    all.push((file.path(), file.metadata().unwrap().modified().unwrap()));
                }
            }
        }
        all
    };
    let before = files();
    let vault = pc.open();
    vault.reload().unwrap();
    assert_eq!(files(), before);
    assert_eq!(titles(&vault.notes()), ["A", "B", "W"]);
    assert_eq!(titles(&vault.load_templates().unwrap()), ["T"]);
}

#[test]
fn typing_over_a_text_that_was_replaced_unseen_keeps_both() {
    let pc = pc();
    let vault = pc.open();
    // The editor shows "# A"; a refresh takes in another text meanwhile.
    pc.edit_elsewhere("A.md", "theirs");
    vault.reload().unwrap();
    vault.edit_from("A.md", "# A", "# A, typed").unwrap();
    vault.flush().unwrap();
    assert_eq!((pc.read("A.md"), pc.conflict_copies()), ("# A, typed".into(), vec!["theirs".to_string()]));
    vault.edit_from("A.md", "# A, typed", "# A, more").unwrap();
    vault.flush().unwrap();
    assert_eq!((pc.read("A.md"), pc.conflict_copies().len()), ("# A, more".into(), 1));
}

#[test]
fn the_tabs_of_the_last_session_come_back() {
    let pc = pc();
    let vault = pc.open();
    vault.select("Work/W.md", Moment::now()).unwrap();
    let mut tabs = vault.tabs();
    tabs.open.push("Gone.md".into());
    let vault = pc.open();
    vault.restore_tabs(tabs);
    assert_eq!((titles(&vault.open_tabs()), vault.current().unwrap().title.clone()), (vec!["A", "W"], "W".into()));
    vault.restore_tabs(Default::default());
    assert_eq!(vault.open_tabs().len(), 2);
}
