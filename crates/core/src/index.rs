//! What can be told about the notes taken together.
use std::{cmp::Reverse, collections::HashMap, sync::Arc};

use indexmap::IndexMap;

use crate::{note::Note, text::compare};

/// Notes that `[[link]]` to `title`, in any letter case.
pub fn backlinks(notes: &[Arc<Note>], title: &str) -> Vec<Arc<Note>> {
    let target = title.to_lowercase();
    notes.iter().filter(|n| n.title_lower() != target && n.link_keys().contains(&target)).cloned().collect()
}

/// How many notes carry each tag.
pub fn tag_counts(notes: &[Arc<Note>]) -> HashMap<String, usize> {
    let mut counts = HashMap::new();
    for tag in notes.iter().flat_map(|n| n.tags()) {
        *counts.entry(tag.clone()).or_default() += 1;
    }
    counts
}

/// Notes of every folder ('' is the vault's root), newest first.
pub fn by_folder(notes: &[Arc<Note>]) -> HashMap<String, Vec<Arc<Note>>> {
    let mut folders: HashMap<String, Vec<Arc<Note>>> = HashMap::new();
    for note in notes {
        folders.entry(note.folder().to_string()).or_default().push(note.clone());
    }
    for notes in folders.values_mut() {
        notes.sort_by_key(|n| Reverse(n.modified));
    }
    folders
}

/// Every field name in use, most used first, in the spelling met first.
pub fn property_keys(notes: &[Arc<Note>]) -> Vec<String> {
    let mut found: IndexMap<String, (&str, usize)> = IndexMap::new();
    for key in notes.iter().flat_map(|n| n.properties().keys()) {
        found.entry(key.to_lowercase()).or_insert((key, 0)).1 += 1;
    }
    found.sort_by(|a, x, b, y| y.1.cmp(&x.1).then_with(|| compare(a, b)));
    found.into_values().map(|(key, _)| key.to_string()).collect()
}

/// `names` in the order the user `saved`; new ones follow as they come.
pub fn apply_order(names: &[String], saved: &[String]) -> Vec<String> {
    let known = saved.iter().filter(|n| names.contains(n));
    known.chain(names.iter().filter(|n| !saved.contains(n))).cloned().collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    fn notes(all: &[(&str, &str, i64)]) -> Vec<Arc<Note>> {
        all.iter().map(|(path, body, time)| Arc::new(Note::new(*path, *body, *time))).collect()
    }

    fn titles(notes: &[Arc<Note>]) -> Vec<&str> {
        notes.iter().map(|n| n.title.as_str()).collect()
    }

    #[test]
    fn backlinks_match_in_any_case_and_leave_out_the_note_itself() {
        let all = notes(&[("A.md", "[[a]]", 0), ("B.md", "[[a|x]]", 0), ("C.md", "[[Ab]]", 0)]);
        assert_eq!(titles(&backlinks(&all, "A")), ["B"]);
    }

    #[test]
    fn tags_folders_and_fields_are_gathered() {
        let all = notes(&[
            ("A.md", "---\nStatus: 1\n---\n#x", 1),
            ("Work/B.md", "---\nstatus: 2\nzeta: 1\nalpha: 1\n---\n#x #y", 1),
            ("Work/Deep/C.md", "", 2),
        ]);
        assert_eq!(tag_counts(&all)["x"], 2);
        assert_eq!(titles(&by_folder(&all)["Work"]), ["C", "B"]);
        assert_eq!(property_keys(&all), ["Status", "alpha", "zeta"]);
    }

    #[test]
    fn the_saved_order_comes_first() {
        let names = ["Alpha", "Beta", "Gamma", "Delta"].map(String::from);
        let saved = ["Gamma", "Gone", "Alpha"].map(String::from);
        assert_eq!(apply_order(&names, &saved), ["Gamma", "Alpha", "Beta", "Delta"]);
    }
}
