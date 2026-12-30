//! The hot tasks of an open vault, whose file others may write to.
mod common;

use std::thread;

use blobnot_core::{hot_tasks::HotTask, vault::Vault};
use chrono::{Days, Local};
use common::{Pc, titles};

const FILE: &str = "_hot/tasks.md";

fn texts(tasks: &[HotTask]) -> Vec<&str> {
    tasks.iter().map(|t| t.text.as_str()).collect()
}

fn id_of(vault: &Vault, text: &str) -> u64 {
    vault.hot_open().iter().chain(&vault.hot_done()).find(|t| t.text == text).unwrap().id
}

fn long_ago() -> String {
    (Local::now() - Days::new(40)).format("%Y-%m-%d %H:%M").to_string()
}

#[test]
fn tasks_are_added_ticked_reopened_and_deleted() {
    let pc = Pc::with(&[("Note.md", "")]);
    let vault = pc.open();
    vault.add_hot("   ").unwrap();
    assert!(!pc.has(FILE));
    vault.add_hot("Call Oleg").unwrap();
    vault.add_hot("Order profile").unwrap();
    assert_eq!(texts(&vault.hot_open()), ["Order profile", "Call Oleg"]);

    let call = id_of(&vault, "Call Oleg");
    vault.complete_hot(call).unwrap();
    assert_eq!((texts(&vault.hot_done()), vault.hot_last_done()), (vec!["Call Oleg"], Some(call)));
    assert!(pc.read(FILE).contains("- [x] Call Oleg + ") && pc.read(FILE).contains(" ✓ "));

    vault.reopen_hot(call).unwrap();
    assert_eq!((texts(&vault.hot_open())[0], vault.hot_last_done()), ("Call Oleg", None));
    vault.delete_hot(call).unwrap();
    assert!(!pc.read(FILE).contains("Call Oleg"));
}

#[test]
fn an_edit_keeps_the_stamps_and_ignores_what_makes_no_sense() {
    let pc = Pc::with(&[]);
    let vault = pc.open();
    vault.add_hot("Call Olge").unwrap();
    let before = vault.hot_open()[0].clone();
    vault.edit_hot(before.id, "  Call Oleg\nabout the office ").unwrap();
    vault.edit_hot(before.id, "   ").unwrap();
    vault.edit_hot(9999, "ghost").unwrap();
    let after = vault.hot_open()[0].clone();
    assert_eq!(after, HotTask { text: "Call Oleg about the office".into(), ..before });
    assert!(after.created.is_some());
}

#[test]
fn outside_changes_survive_a_save_and_come_with_a_refresh() {
    let pc = Pc::with(&[]);
    let vault = pc.open();
    vault.add_hot("from app").unwrap();
    vault.add_hot("ticked outside").unwrap();
    pc.put(FILE, "# Hot tasks\n\n- [ ] from MCP\n- [ ] from app\n- [x] ticked outside ✓ 2026-12-21 10:00\n");
    vault.add_hot("second").unwrap();
    assert_eq!(texts(&vault.hot_open()), ["from MCP", "second", "from app"]);
    assert_eq!(texts(&vault.hot_done()), ["ticked outside"]);
    assert!(pc.read(FILE).contains("from MCP"));

    pc.put(FILE, "- [ ] one\n- [ ] two\n");
    vault.reload().unwrap();
    assert_eq!(texts(&vault.hot_open()), ["one", "two"]);
}

#[test]
fn changes_made_at_once_all_get_to_the_file() {
    let pc = Pc::with(&[]);
    let vault = pc.open();
    thread::scope(|scope| {
        for i in 0..20 {
            let vault = &vault;
            scope.spawn(move || vault.add_hot(&format!("task {i}")).unwrap());
        }
    });
    let shown: Vec<String> = vault.hot_open().iter().map(HotTask::line).collect();
    assert_eq!(shown.len(), 20);
    assert_eq!(pc.read(FILE), format!("# Hot tasks\n\n{}\n", shown.join("\n")));
}

#[test]
fn old_done_tasks_go_to_the_archive() {
    let old = long_ago();
    let pc = Pc::with(&[
        (FILE, &format!("- [ ] keep\n- [x] ancient ✓ {old}\n")),
        ("_hot/archive.md", "- [x] real ✓ 2026-07-01 09:00\n- [ ] typed here by hand\n"),
        ("Note.md", ""),
    ]);
    let vault = pc.open();
    assert!(vault.hot_done().is_empty() && !pc.read(FILE).contains("ancient"));
    assert_eq!(texts(&vault.load_hot_archive().unwrap()), ["ancient", "real"]);
    assert_eq!((titles(&vault.notes()), vault.folders()), (vec!["Note"], vec![]));
}

#[test]
fn a_task_ticked_during_a_refresh_is_not_lost() {
    for _ in 0..20 {
        let pc = Pc::with(&[(FILE, "- [ ] open\n")]);
        let vault = pc.open();
        pc.put(FILE, &format!("- [ ] open\n- [x] ancient ✓ {}\n", long_ago()));
        let open = id_of(&vault, "open");
        thread::scope(|scope| {
            scope.spawn(|| vault.reload().unwrap());
            scope.spawn(|| vault.complete_hot(open).unwrap());
        });
        // A refresh that came first gave the task a new id: tick that one.
        if let Some(task) = vault.hot_open().first() {
            vault.complete_hot(task.id).unwrap();
        }
        vault.reload().unwrap();
        assert_eq!(texts(&vault.hot_done()), ["open"]);
        assert!(!pc.read(FILE).contains("ancient"));
    }
}
