//! A note as plain text for lists and cards.
use regex::Captures;

use crate::{
    note::Note,
    properties::strip_front_matter,
    text::{cut, pattern, trim},
};

/// Longest line shown under a title.
const MAX_LINE: usize = 140;
/// Lines kept for a card.
const CARD_LINES: usize = 8;

pattern!(TABLE_RULE, r"^\|?[\s:|-]+\|?$");
pattern!(RULE, r"^(-{3,}|\*{3,}|_{3,})$");
pattern!(HEADING, r"^#{1,6}\s");
pattern!(BOX, r"^[-*+]\s+\[([ xX])\]\s+");
pattern!(LIST_MARK, r"^([-*+]\s+(\[[ xX]\]\s+)?|[0-9]+\.\s+|>\s*)");
pattern!(CALLOUT, r"^\[!(NOTE|WARNING|IMPORTANT)\]\s*");
pattern!(WIKI_LINK, r"\[\[([^\]|#]+)(?:#[^\]|]+)?(?:\|([^\]]+))?\]\]");
pattern!(WEB_LINK, r"!?\[([^\]]*)\]\([^)]*\)");
pattern!(MARKS, r"[*_`~]|\{\{remind:[^}]*\}\}");
pattern!(TITLE_LEAD, r"^[_\s]+");
pattern!(AFTER_TITLE, r"^[\s—–:\-·.,]+");

/// The first line a reader would see, without the title repeated.
pub fn first_line(note: &Note) -> String {
    plain_lines(note, false).next().unwrap_or_default()
}

/// The start of the note for a card, checklists with their boxes.
pub fn card_text(note: &Note) -> String {
    plain_lines(note, true).take(CARD_LINES).collect::<Vec<_>>().join("\n")
}

/// Lazy: a long note has the answer at its top.
fn plain_lines(note: &Note, with_boxes: bool) -> impl Iterator<Item = String> {
    let heading = format!("# {}", note.title);
    let mut is_first = true;
    strip_front_matter(&note.body).split('\n').filter_map(move |raw| {
        let line = trim(raw);
        if line == heading {
            return None;
        }
        let mut text = plain(line);
        if is_first && !text.is_empty() {
            text = without_title(&text, &note.title);
        }
        if text.is_empty() {
            return None;
        }
        is_first = false;
        if let Some(start) = cut(&text, MAX_LINE) {
            text = format!("{start}…");
        }
        let ticked = BOX.captures(line).filter(|_| with_boxes).map(|m| &m[1] != " ");
        Some(match ticked {
            Some(true) => format!("☑ {text}"),
            Some(false) => format!("☐ {text}"),
            None => text,
        })
    })
}

/// A trimmed line without its marks; empty when nothing is left to read.
fn plain(line: &str) -> String {
    if line.is_empty() || line.starts_with("```") || RULE.is_match(line) {
        return String::new();
    }
    let mut text = line.to_string();
    if line.starts_with('|') {
        if TABLE_RULE.is_match(line) {
            return String::new();
        }
        text = line.split('|').map(trim).filter(|c| !c.is_empty()).collect::<Vec<_>>().join(" · ");
    }
    for mark in [&HEADING, &LIST_MARK, &CALLOUT] {
        text = mark.replace(&text, "").into_owned();
    }
    let text = WIKI_LINK
        .replace_all(&text, |m: &Captures| m.get(2).unwrap_or(m.get(1).expect("a title")).as_str().to_string());
    let text = WEB_LINK.replace_all(&text, "$1");
    trim(&MARKS.replace_all(&text, "")).to_string()
}

/// "Claude улучшения" under the title "Claude": skip the repeated name.
fn without_title(text: &str, title: &str) -> String {
    let name = TITLE_LEAD.replace(title, "");
    let length = name.chars().count();
    let after = text.chars().nth(length).unwrap_or(' ');
    let goes_on = after.is_ascii_alphanumeric() || after == '_' || ('Ѐ'..='ӿ').contains(&after);
    if name.is_empty() || goes_on || !text.to_lowercase().starts_with(&name.to_lowercase()) {
        return text.to_string();
    }
    let rest: String = text.chars().skip(length).collect();
    AFTER_TITLE.replace(&rest, "").into_owned()
}

#[cfg(test)]
mod tests {
    use super::*;

    fn note(title: &str, body: &str) -> Note {
        Note::new(format!("{title}.md"), body, 0)
    }

    #[test]
    fn the_title_is_not_repeated() {
        for (title, body, line) in [
            ("Claude", "Claude улучшения", "улучшения"),
            ("Deep Seek", "# Deep Seek — (DSH)\nmore", "(DSH)"),
            ("_Карта блокнота", "# Карта блокнота\n\nОглавление", "Оглавление"),
            ("Plan", "Plan\nnext steps", "next steps"),
            ("Plan", "Planning ahead", "Planning ahead"),
        ] {
            assert_eq!(first_line(&note(title, body)), line);
        }
    }

    #[test]
    fn a_table_reads_as_its_cells() {
        assert_eq!(first_line(&note("T", "| Модель | Цена |\n|---|---|\n| Mini | 0,38 |")), "Модель · Цена");
        assert_eq!(first_line(&note("T", "|:--|--:|\n| a | b |")), "a · b");
    }

    #[test]
    fn a_card_shows_plain_text_with_boxes() {
        let body = "# Склад\n\nНужны **стеллажи**, см. [[Покупки|список]].\n\n---\n## Задачи\n- [x] Замер\n- [ ] Кабель\n```\ncode\n```\n";
        assert_eq!(card_text(&note("Склад", body)), "Нужны стеллажи, см. список.\nЗадачи\n☑ Замер\n☐ Кабель\ncode");
        assert_eq!(card_text(&note("Empty", "")), "");
        assert_eq!(card_text(&note("Plan", "Plan\nnext steps\nPlan B")), "next steps\nPlan B");
    }
}
