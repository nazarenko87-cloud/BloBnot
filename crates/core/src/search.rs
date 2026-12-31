//! Search over the whole vault.
use std::sync::Arc;

use crate::{note::Note, text::trim};

/// Characters of the line shown before and after what was found.
const LEAD: usize = 40;
const TAIL: usize = 120;

/// A note that answers a search. Found by its text, it also has the line
/// around the first place.
#[derive(Debug)]
pub struct Hit {
    pub note: Arc<Note>,
    pub excerpt: Option<Excerpt>,
}

#[derive(Debug, PartialEq)]
pub struct Excerpt {
    pub before: String,
    pub found: String,
    pub after: String,
}

/// Notes whose title or text holds every word of `query`: the very title, then
/// titles, the rest by their last change. An empty query lists the notes changed last.
pub fn search(notes: &[Arc<Note>], query: &str, limit: usize) -> Vec<Hit> {
    let phrase = trim(query).to_lowercase();
    let words: Vec<&str> = phrase.split_whitespace().collect();
    let mut by_date = notes.to_vec();
    by_date.sort_by_key(|n| std::cmp::Reverse(n.modified));
    let (mut starts, mut titles, mut texts) = (Vec::new(), Vec::new(), Vec::new());
    for note in by_date {
        let title = note.title_lower();
        if words.iter().all(|w| title.contains(w)) {
            let group = if title.starts_with(&phrase) { &mut starts } else { &mut titles };
            group.push(Hit { note, excerpt: None });
        } else if words.iter().all(|w| title.contains(w) || note.body_lower().contains(w)) {
            let excerpt = excerpt(&note, &phrase, &words);
            texts.push(Hit { note, excerpt });
        }
    }
    starts.sort_by_key(|hit| hit.note.title_lower() != phrase);
    starts.into_iter().chain(titles).chain(texts).take(limit).collect()
}

/// The place in `body` that `lower_bytes` of its lower-case text after `from`
/// lead to: a letter may take more or fewer bytes in lower case.
fn same_place(body: &str, from: usize, lower_bytes: usize) -> usize {
    let mut passed = 0;
    let is_there = |c: char| {
        let is_there = passed >= lower_bytes;
        passed += c.to_lowercase().map(char::len_utf8).sum::<usize>();
        is_there
    };
    body[from..].find(is_there).map_or(body.len(), |at| from + at)
}

fn excerpt(note: &Note, phrase: &str, words: &[&str]) -> Option<Excerpt> {
    let lower = note.body_lower();
    // The words side by side if they are, else the first one that is there.
    let (at, wanted) = std::iter::once(&phrase).chain(words).find_map(|w| Some((lower.find(w)?, *w)))?;
    let body = &note.body;
    let start = same_place(body, 0, at);
    let end = same_place(body, start, wanted.len());
    let line_start = body[..start].rfind('\n').map_or(0, |i| i + 1);
    let line_end = body[end..].find('\n').map_or(body.len(), |i| end + i);
    let lead = &body[line_start..start];
    let before = match lead.char_indices().rev().nth(LEAD - 1) {
        Some((cut, _)) if cut > 0 => format!("…{}", &lead[cut..]),
        _ => lead.to_string(),
    };
    Some(Excerpt {
        before,
        found: body[start..end].to_string(),
        after: body[end..line_end].chars().take(TAIL).collect(),
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    fn notes() -> Vec<Arc<Note>> {
        [
            ("Prices.md", "Strip S-TYPE costs 12", 1),
            ("Old prices.md", "nothing", 3),
            ("Meeting.md", "talked about\nprices of the strip", 2),
        ]
        .map(|(path, body, day)| Arc::new(Note::new(path, body, day)))
        .to_vec()
    }

    fn titles(query: &str) -> Vec<String> {
        search(&notes(), query, 60).iter().map(|h| h.note.title.clone()).collect()
    }

    #[test]
    fn titles_come_first_then_texts_with_their_line() {
        assert_eq!(titles("prices"), ["Prices", "Old prices", "Meeting"]);
        let hits = search(&notes(), "PRICES", 60);
        assert_eq!(hits[0].excerpt, None);
        let excerpt = hits[2].excerpt.as_ref().unwrap();
        assert_eq!(
            (excerpt.before.as_str(), excerpt.found.as_str(), excerpt.after.as_str()),
            ("", "prices", " of the strip")
        );
    }

    #[test]
    fn the_very_title_comes_before_longer_ones() {
        let notes = [("Plan 10.md", 9), ("Plan 100.md", 8), ("Plan 1.md", 1)];
        let notes = notes.map(|(path, day)| Arc::new(Note::new(path, "", day)));
        let found: Vec<String> = search(&notes, "plan 1", 60).iter().map(|h| h.note.title.clone()).collect();
        assert_eq!(found, ["Plan 1", "Plan 10", "Plan 100"]);
    }

    #[test]
    fn every_word_must_be_there_in_any_order() {
        assert_eq!(titles("costs strip"), ["Prices"]);
        assert!(titles("strip absent").is_empty());
    }

    #[test]
    fn without_words_the_last_changed_come() {
        assert_eq!(titles(" "), ["Old prices", "Meeting", "Prices"]);
        assert_eq!(search(&notes(), "", 1).len(), 1);
    }

    #[test]
    fn a_long_line_is_cut_around_the_place() {
        let body = format!("{}İ ЇЖАК {}", "я".repeat(50), "ю".repeat(200));
        let note = Arc::new(Note::new("N.md", body, 0));
        let hits = search(&[note], "їжак", 1);
        let excerpt = hits[0].excerpt.as_ref().unwrap();
        assert!(excerpt.before.starts_with('…') && excerpt.before.chars().count() == LEAD + 1);
        assert_eq!((excerpt.found.as_str(), excerpt.after.chars().count()), ("ЇЖАК", TAIL));
    }
}
