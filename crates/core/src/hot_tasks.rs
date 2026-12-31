//! Hot tasks: short to-dos in `_hot/tasks.md`, a plain Markdown checklist:
//!
//! ```markdown
//! - [ ] Call the supplier + 2026-09-22 09:15
//! - [x] Send the invoice + 2026-09-21 11:00 ✓ 2026-09-21 14:30
//! ```
//!
//! `+` is when a task was added, `✓` when it was done; both are optional.
use std::{cmp::Reverse, collections::HashSet};

use chrono::{NaiveDateTime, TimeDelta, Timelike};

use crate::{
    moment::Moment,
    text::{one_line, pattern, trim_end},
};

pub const TASKS_PATH: &str = "_hot/tasks.md";
pub const ARCHIVE_PATH: &str = "_hot/archive.md";
/// The first lines of the two files.
const TITLES: [&str; 2] = ["# Hot tasks", "# Hot tasks — archive"];
/// Done tasks older than this move to the archive.
const ARCHIVE_AFTER: TimeDelta = TimeDelta::days(30);

#[derive(Clone, Debug, PartialEq)]
pub struct HotTask {
    /// Known to this run of the program only, not written to the file.
    pub id: u64,
    pub text: String,
    pub done: Option<NaiveDateTime>,
    pub created: Option<NaiveDateTime>,
}

pattern!(TASK_LINE, r"^\s*[-*] \[( |x|X)\]\s?(.*)$");
pattern!(DONE_STAMP, r"\s*✓\s*([0-9]{4}-[0-9]{2}-[0-9]{2}(?:[ T][0-9]{2}:[0-9]{2})?)\s*$");
pattern!(CREATED_STAMP, r"\s*\+\s*([0-9]{4}-[0-9]{2}-[0-9]{2}(?:[ T][0-9]{2}:[0-9]{2})?)\s*$");

/// Text before the stamp and its time, when `text` ends in one.
fn take_stamp<'a>(stamp: &regex::Regex, text: &'a str) -> (&'a str, Option<NaiveDateTime>) {
    let found = stamp.captures(text).and_then(|m| Some((m.get(0)?.start(), Moment::parse(&m[1])?.wall())));
    match found {
        Some((at, time)) => (&text[..at], Some(time)),
        None => (text, None),
    }
}

/// Reads the checklist lines; the rest of the file is ignored. A ticked line
/// without a stamp counts as done at `now`.
pub fn parse(source: &str, now: NaiveDateTime, mut next_id: impl FnMut() -> u64) -> Vec<HotTask> {
    let mut tasks = Vec::new();
    for line in source.split('\n') {
        let Some(m) = TASK_LINE.captures(trim_end(line)) else { continue };
        let is_ticked = &m[1] != " ";
        let rest = m.get(2).map_or("", |g| g.as_str());
        let (rest, done) = if is_ticked {
            let (rest, done) = take_stamp(&DONE_STAMP, rest);
            (rest, done.or(Some(now)))
        } else {
            (rest, None)
        };
        let (rest, created) = take_stamp(&CREATED_STAMP, rest);
        let text = one_line(rest);
        if !text.is_empty() {
            tasks.push(HotTask { id: next_id(), text, done, created });
        }
    }
    tasks
}

/// The precision the file has, so that a task in memory equals the same one
/// read back.
pub fn to_minute(time: NaiveDateTime) -> NaiveDateTime {
    time.with_second(0).and_then(|t| t.with_nanosecond(0)).unwrap_or(time)
}

impl HotTask {
    pub fn line(&self) -> String {
        let stamp = |mark: &str, time: Option<NaiveDateTime>| {
            time.map_or(String::new(), |t| format!(" {mark} {}", t.format("%Y-%m-%d %H:%M")))
        };
        let tick = if self.done.is_some() { 'x' } else { ' ' };
        format!("- [{tick}] {}{}{}", self.text, stamp("+", self.created), stamp("✓", self.done))
    }
}

/// The done ones, last done first.
pub fn done_newest_first(tasks: &[HotTask]) -> Vec<HotTask> {
    let mut done: Vec<HotTask> = tasks.iter().filter(|t| t.done.is_some()).cloned().collect();
    done.sort_by_key(|t| Reverse(t.done));
    done
}

/// What someone wrote into the file beside the tasks and the program's title.
fn own_lines(source: &str) -> String {
    let is_own = |line: &&str| !TASK_LINE.is_match(trim_end(line)) && !TITLES.contains(&trim_end(line));
    let lines: Vec<&str> = source.lines().filter(is_own).collect();
    lines.join("\n").trim_matches('\n').to_string()
}

/// The tasks, then the lines of the file `source` that are not the program's.
fn write_under(title: &str, tasks: &[HotTask], source: &str) -> String {
    let open = tasks.iter().filter(|t| t.done.is_none()).map(HotTask::line);
    let done = done_newest_first(tasks);
    let lines = open.chain(done.iter().map(HotTask::line)).map(|l| l + "\n");
    let own = Some(own_lines(source)).filter(|own| !own.is_empty());
    let own = own.map_or(String::new(), |own| format!("\n{own}\n"));
    format!("{title}\n\n{}{own}", lines.collect::<String>())
}

/// The text to put in place of `source`: open tasks in their order, then the
/// done ones, newest first.
pub fn serialize(tasks: &[HotTask], source: &str) -> String {
    write_under(TITLES[0], tasks, source)
}

pub fn lines(tasks: &[HotTask]) -> HashSet<String> {
    tasks.iter().map(HotTask::line).collect()
}

/// Tasks to keep, and done ones old enough for the archive.
pub fn split_for_archive(tasks: Vec<HotTask>, now: NaiveDateTime) -> (Vec<HotTask>, Vec<HotTask>) {
    tasks.into_iter().partition(|t| t.done.is_none_or(|done| now - done <= ARCHIVE_AFTER))
}

/// Folds what someone else wrote to the file into the program's list, so that
/// a save never erases it.
///
/// `baseline` holds the lines as the program last read or wrote them; a line
/// outside it is an outside change. A task that vanished outside stays:
/// losing one is worse than keeping one.
pub fn merge_external(
    memory: &[HotTask],
    baseline: &HashSet<String>,
    disk: &[HotTask],
    mut next_id: impl FnMut() -> u64,
) -> Vec<HotTask> {
    let mut merged = memory.to_vec();
    let mut added = Vec::new();
    for task in disk.iter().filter(|t| !baseline.contains(&t.line())) {
        let is_same = |m: &HotTask| m.text == task.text;
        let is_new = if task.done.is_none() {
            !merged.iter().any(is_same)
        } else if let Some(open) = merged.iter_mut().find(|m| is_same(m) && m.done.is_none()) {
            open.done = task.done;
            false
        } else {
            !merged.iter().any(|m| m.line() == task.line())
        };
        if is_new {
            added.push(HotTask { id: next_id(), ..task.clone() });
        }
    }
    added.extend(merged);
    added
}

/// The archive file with `archived` added; one already there is not repeated,
/// as archiving may be tried again after a failed write.
pub fn append_to_archive(existing: &str, archived: &[HotTask], now: NaiveDateTime) -> String {
    let mut all = parse(existing, now, || 0);
    let seen = lines(&all);
    all.extend(archived.iter().filter(|t| !seen.contains(&t.line())).cloned());
    write_under(TITLES[1], &all, existing)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn at(text: &str) -> NaiveDateTime {
        Moment::parse(text).unwrap().wall()
    }

    fn now() -> NaiveDateTime {
        at("2026-09-21 15:00")
    }

    fn read(source: &str) -> Vec<HotTask> {
        let mut id = 100;
        parse(source, now(), || {
            id += 1;
            id
        })
    }

    fn texts(tasks: &[HotTask]) -> Vec<&str> {
        tasks.iter().map(|t| t.text.as_str()).collect()
    }

    #[test]
    fn reads_open_and_done_tasks_with_their_stamps() {
        let tasks = read("# Hot tasks\n\n- [ ] Call the supplier\n- [x] Send the invoice ✓ 2026-09-21 14:30\n");
        assert_eq!(texts(&tasks), ["Call the supplier", "Send the invoice"]);
        assert_eq!((tasks[0].done, tasks[1].done), (None, Some(at("2026-09-21 14:30"))));
    }

    #[test]
    fn ignores_other_lines_and_empty_tasks() {
        assert_eq!(
            texts(&read("# Title\nsome prose\n* [ ] star bullet\n-[ ] broken\n- [ ] \n- [ ]   ")),
            ["star bullet"]
        );
    }

    #[test]
    fn a_tick_without_a_stamp_is_done_now() {
        assert_eq!(read("- [X] Hand-ticked")[0].done, Some(now()));
    }

    #[test]
    fn windows_line_endings_work() {
        let tasks = read("- [ ] a\r\n- [x] b ✓ 2026-09-20 09:05\r\n");
        assert_eq!(texts(&tasks), ["a", "b"]);
        assert_eq!(tasks[1].done, Some(at("2026-09-20 09:05")));
    }

    #[test]
    fn writes_open_first_then_done_newest_first() {
        let source = "- [ ] first\n- [x] older ✓ 2026-09-20 10:00\n- [ ] second\n- [x] newer ✓ 2026-09-21 09:00";
        let text = serialize(&read(source), source);
        assert_eq!(
            text,
            "# Hot tasks\n\n- [ ] first\n- [ ] second\n- [x] newer ✓ 2026-09-21 09:00\n- [x] older ✓ 2026-09-20 10:00\n"
        );
        assert_eq!(serialize(&read(&text), &text), text);
    }

    #[test]
    fn both_stamps_survive_and_a_plus_in_the_text_is_none() {
        let line = "- [x] call + 2026-09-22 09:15 ✓ 2026-09-22 14:30";
        let task = &read(line)[0];
        assert_eq!((task.text.as_str(), task.created), ("call", Some(at("2026-09-22 09:15"))));
        assert_eq!(task.line(), line);
        let sum = &read("- [ ] buy 2 + 2 adapters")[0];
        assert_eq!((sum.text.as_str(), sum.created), ("buy 2 + 2 adapters", None));
    }

    #[test]
    fn outside_tasks_and_completions_are_taken_in() {
        let memory = read("- [ ] a\n- [ ] b");
        let disk = read("- [ ] new\n- [ ] a\n- [x] b ✓ 2026-09-21 10:00\n");
        let merged = merge_external(&memory, &lines(&memory), &disk, || 1);
        let got: Vec<String> = merged.iter().map(HotTask::line).collect();
        assert_eq!(got, ["- [ ] new", "- [ ] a", "- [x] b ✓ 2026-09-21 10:00"]);
        assert_eq!(merged[2].id, memory[1].id);
    }

    #[test]
    fn deletions_are_replayed_from_the_program_only() {
        let known = read("- [ ] keep me");
        assert_eq!(merge_external(&known, &lines(&known), &[], || 1), known);
        assert!(merge_external(&[], &lines(&known), &known, || 1).is_empty());
    }

    #[test]
    fn only_old_done_tasks_are_archived_and_only_once() {
        let tasks = read("- [ ] open\n- [x] recent ✓ 2026-08-23 15:00\n- [x] old ✓ 2026-08-21 15:00");
        let (keep, archive) = split_for_archive(tasks, now());
        assert_eq!((texts(&keep), texts(&archive)), (vec!["open", "recent"], vec!["old"]));
        let first = append_to_archive("", &archive, now());
        assert_eq!(append_to_archive(&first, &archive, now()), first);
    }
}
