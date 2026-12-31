//! Boards of cards, kept as `.canvas` files in the vault's folder.
mod common;

use blobnot_core::boards::Boards;
use chrono::NaiveDateTime;
use common::Pc;
use serde_json::{Value, json};

const PLAN: &str = r#"{"nodes":[
{"id":"1","type":"file","file":"Work/W.md","x":0,"y":0,"width":240,"height":120,"note":"kept"},
{"id":"2","type":"text","text":"Work/W.md","x":300,"y":0.5,"width":200,"height":80}],
"edges":[{"id":"e","fromNode":"1","toNode":"2"}],"extra":[1]}"#;

fn now() -> NaiveDateTime {
    "2026-12-31T10:20:00".parse().unwrap()
}

fn pc() -> (Pc, Boards) {
    let pc = Pc::with(&[("Work/W.md", "# W"), ("Plan.canvas", PLAN), (".hidden.canvas", "{}")]);
    let boards = Boards::new(pc.dir.path());
    (pc, boards)
}

fn json_of(pc: &Pc, path: &str) -> Value {
    serde_json::from_str(&pc.read(path)).unwrap()
}

#[test]
fn boards_are_listed_by_name_and_made_under_a_free_one() {
    let (pc, boards) = pc();
    assert_eq!(boards.create("Дом: ремонт").unwrap(), "Дом- ремонт");
    assert_eq!(boards.create("Plan").unwrap(), "Plan (1)");
    assert_eq!(boards.list().unwrap(), ["Plan", "Plan (1)", "Дом- ремонт"]);
    assert_eq!((boards.read("Plan").unwrap().as_str(), pc.read("Plan.canvas").as_str()), (PLAN, PLAN));
    for name in ["", " . ", ".x"] {
        assert!(boards.create(name).is_err(), "{name}");
    }
    for name in ["../Plan", "Work/x", "none", "C:x", ""] {
        assert!(boards.read(name).is_err() && boards.trash(name).is_err(), "{name}");
    }
}

#[test]
fn a_change_from_elsewhere_is_kept_beside_the_saved_board() {
    let (pc, boards) = pc();
    assert_eq!(boards.save("Plan", PLAN, r#"{"nodes":[],"edges":[]}"#, now()), Ok(None));
    pc.put("Plan.canvas", r#"{"nodes":[],"other":1}"#);
    let copy = boards.save("Plan", r#"{"nodes":[],"edges":[]}"#, r#"{"nodes":[],"mine":1}"#, now()).unwrap();
    assert_eq!(copy.as_deref(), Some("Plan (conflict 2026-12-31 10-20)"));
    assert_eq!(pc.read("Plan (conflict 2026-12-31 10-20).canvas"), r#"{"nodes":[],"other":1}"#);
    assert_eq!(pc.read("Plan.canvas"), r#"{"nodes":[],"mine":1}"#);

    // The same change made on both sides is no conflict, and a board that went away is made again.
    assert_eq!(boards.save("Plan", "old", r#"{"nodes":[],"mine":1}"#, now()), Ok(None));
    std::fs::remove_file(pc.at("Plan.canvas")).unwrap();
    assert_eq!(boards.save("Plan", r#"{"nodes":[],"mine":1}"#, r#"{"nodes":[]}"#, now()), Ok(None));
    assert_eq!(pc.read("Plan.canvas"), r#"{"nodes":[]}"#);
}

#[test]
fn what_is_no_board_is_not_saved() {
    let (pc, boards) = pc();
    for text in ["", "null", "[]", "{", r#"{"edges":[]}"#] {
        assert!(boards.save("Plan", PLAN, text, now()).is_err(), "{text}");
    }
    assert_eq!(pc.read("Plan.canvas"), PLAN);
}

#[test]
fn a_renamed_note_stays_on_its_boards() {
    let (pc, boards) = pc();
    pc.put("Broken.canvas", "{ not json");
    pc.put("Other.canvas", r#"{"nodes":[{"file":"Workshop/W.md"}]}"#);
    boards.follow("Work/W.md", "Work/New.md").unwrap();
    let plan = json_of(&pc, "Plan.canvas");
    assert_eq!(plan["nodes"][0]["file"], "Work/New.md");
    assert_eq!(plan["nodes"][1]["text"], "Work/W.md");
    let mut before: Value = serde_json::from_str(PLAN).unwrap();
    before["nodes"][0]["file"] = json!("Work/New.md");
    assert_eq!(plan, before);
    boards.follow("Work", "Job").unwrap();
    assert_eq!(json_of(&pc, "Plan.canvas")["nodes"][0]["file"], "Job/New.md");
    assert_eq!(
        (pc.read("Broken.canvas"), pc.read("Other.canvas")),
        ("{ not json".into(), r#"{"nodes":[{"file":"Workshop/W.md"}]}"#.into())
    );
}

#[test]
fn a_board_is_renamed_and_never_over_another() {
    let (pc, boards) = pc();
    boards.create("Дом").unwrap();
    assert!(boards.rename("Plan", "дом").is_err() && boards.rename("Plan", " ").is_err());
    assert_eq!(boards.rename("Plan", "plan").unwrap(), "plan");
    assert_eq!(boards.rename("plan", "Сад").unwrap(), "Сад");
    assert_eq!(
        (boards.list().unwrap(), pc.read("Сад.canvas")),
        (vec!["Дом".to_string(), "Сад".into()], PLAN.to_string())
    );
}

#[test]
fn a_deleted_board_can_be_brought_back() {
    let (pc, boards) = pc();
    let first = boards.trash("Plan").unwrap();
    pc.put("Plan.canvas", "{\"nodes\":[]}");
    let second = boards.trash("Plan").unwrap();
    assert_eq!((first.as_str(), second.as_str(), pc.read(".trash/Plan.canvas").as_str()), ("Plan", "Plan (1)", PLAN));
    boards.create("Plan").unwrap();
    assert_eq!(boards.restore(&first).unwrap(), "Plan (1)");
    assert_eq!(pc.read("Plan (1).canvas"), PLAN);
}

#[test]
fn trying_a_failed_save_again_makes_no_more_copies() {
    let (pc, boards) = pc();
    let locked = |is_locked| {
        let mut may = std::fs::metadata(pc.at("Plan.canvas")).unwrap().permissions();
        may.set_readonly(is_locked);
        std::fs::set_permissions(pc.at("Plan.canvas"), may).unwrap();
    };
    locked(true);
    for _ in 0..2 {
        assert!(boards.save("Plan", "{}", r#"{"nodes":[]}"#, now()).is_err());
    }
    locked(false);
    let copy = boards.save("Plan", "{}", r#"{"nodes":[]}"#, now()).unwrap();
    assert_eq!(copy.as_deref(), Some("Plan (conflict 2026-12-31 10-20)"));
    assert_eq!(boards.list().unwrap().len(), 2);
}
