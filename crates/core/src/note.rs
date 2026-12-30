//! One note: a `.md` file of the vault.
use std::{collections::HashSet, sync::OnceLock};

use indexmap::{IndexMap, IndexSet};

use crate::{
    line_reminders,
    moment::Moment,
    properties,
    text::{pattern, trim},
};

/// Never changed in place: an edit makes a new note. What is worked out from
/// the text is kept, as the lists ask for it again and again.
#[derive(Debug, Default)]
pub struct Note {
    /// Place in the vault, '/'-separated: `Work/Plan.md`.
    pub path: String,
    /// File name without `.md`.
    pub title: String,
    pub body: String,
    /// The file's time, in milliseconds since 1970.
    pub modified: i64,
    title_lower: OnceLock<String>,
    body_lower: OnceLock<String>,
    links: OnceLock<IndexSet<String>>,
    link_keys: OnceLock<HashSet<String>>,
    tags: OnceLock<Vec<String>>,
    reminders: OnceLock<Vec<Moment>>,
    properties: OnceLock<IndexMap<String, String>>,
}

pattern!(LINK, r"\[\[([^\]|#]+)(?:#[^\]|]+)?(?:\|[^\]]+)?\]\]");
// Code matches too, only to be stepped over: a `#` in there is not a tag.
pattern!(TAG, r"```(?s:.)*?(?:```|$)|`[^`\n]*`|(?:^|\s)#([A-Za-z0-9_Ѐ-ӿ-]+)");
pattern!(COLOUR, r"^(?i:[0-9a-f]{3}|[0-9a-f]{6}|[0-9a-f]{8})$");
pattern!(BOX, r"(?m)^\s*[-*] \[( |x|X)\]");

/// File name of `path` without `.md`.
pub fn title_of(path: &str) -> &str {
    let name = path.rsplit('/').next().unwrap_or(path);
    match name.len().checked_sub(3) {
        Some(at) if is_note_name(name) => &name[..at],
        _ => name,
    }
}

pub fn is_note_name(name: &str) -> bool {
    let bytes = name.as_bytes();
    bytes.len() >= 3 && bytes[bytes.len() - 3..].eq_ignore_ascii_case(b".md")
}

/// The project folder of the note at `path`, '' at the vault's root.
pub fn folder_of(path: &str) -> &str {
    path.split_once('/').map_or("", |(folder, _)| folder)
}

impl Note {
    pub fn new(path: impl Into<String>, body: impl Into<String>, modified: i64) -> Self {
        let path = path.into();
        Self { title: title_of(&path).to_string(), path, body: body.into(), modified, ..Self::default() }
    }

    pub fn with_body(&self, body: impl Into<String>) -> Self {
        Self::new(self.path.clone(), body, self.modified)
    }

    pub fn with_modified(&self, modified: i64) -> Self {
        Self::new(self.path.clone(), self.body.clone(), modified)
    }

    pub fn at_path(&self, path: impl Into<String>) -> Self {
        Self::new(path, self.body.clone(), self.modified)
    }

    pub fn folder(&self) -> &str {
        folder_of(&self.path)
    }

    pub fn title_lower(&self) -> &str {
        self.title_lower.get_or_init(|| self.title.to_lowercase())
    }

    pub fn body_lower(&self) -> &str {
        self.body_lower.get_or_init(|| self.body.to_lowercase())
    }

    pub fn word_count(&self) -> usize {
        self.body
            .split(|c| c <= ' ' || matches!(c, '\u{a0}' | '\u{2028}' | '\u{2029}'))
            .filter(|w| !w.is_empty())
            .count()
    }

    /// Titles named in `[[links]]`.
    pub fn links(&self) -> &IndexSet<String> {
        self.links.get_or_init(|| {
            LINK.captures_iter(&self.body).map(|m| trim(&m[1]).to_string()).filter(|title| !title.is_empty()).collect()
        })
    }

    /// [`Self::links`] in lower case, as links are matched.
    pub fn link_keys(&self) -> &HashSet<String> {
        self.link_keys.get_or_init(|| self.links().iter().map(|l| l.to_lowercase()).collect())
    }

    /// `#tags` in lower case, each once.
    pub fn tags(&self) -> &[String] {
        self.tags.get_or_init(|| {
            let found: IndexSet<String> = TAG
                .captures_iter(&self.body)
                .filter_map(|m| Some(m.get(1)?.as_str().to_lowercase()))
                .filter(|tag| !COLOUR.is_match(tag))
                .collect();
            found.into_iter().collect()
        })
    }

    /// Ticked and all boxes of the note's checklists; `None` without any.
    pub fn checklist(&self) -> Option<(usize, usize)> {
        let ticked: Vec<bool> = BOX.captures_iter(&self.body).map(|m| &m[1] != " ").collect();
        (!ticked.is_empty()).then(|| (ticked.iter().filter(|t| **t).count(), ticked.len()))
    }

    /// Times of the `{{remind:}}` tags.
    pub fn line_reminders(&self) -> &[Moment] {
        self.reminders.get_or_init(|| line_reminders::parse_all(&self.body))
    }

    pub fn properties(&self) -> &IndexMap<String, String> {
        self.properties.get_or_init(|| properties::parse_front_matter(&self.body).properties)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn note(body: &str) -> Note {
        Note::new("x.md", body, 0)
    }

    #[test]
    fn title_and_folder_come_from_the_path() {
        let n = Note::new("Work/2026/План.MD", "", 0);
        assert_eq!((n.title.as_str(), n.folder()), ("План", "Work"));
        assert_eq!(Note::new("ї", "", 0).title, "ї");
        assert_eq!(Note::new("A.md", "", 0).folder(), "");
    }

    #[test]
    fn links_give_their_target() {
        let n = note("[[Alpha]], [[Beta|b]], [[Note#Heading]], [[Alpha]], [[ ]]");
        assert_eq!(n.links().iter().collect::<Vec<_>>(), ["Alpha", "Beta", "Note"]);
        assert!(note("no links").links().is_empty());
    }

    #[test]
    fn tags_are_lower_case_and_unique() {
        assert_eq!(note("text #Work more #работа and #work again").tags(), ["work", "работа"]);
    }

    #[test]
    fn colour_codes_and_code_are_not_tags() {
        let body = "brand #00ff00 and #FCD116, bg #fff, alpha #00ff00cc #real\n`#inline` text\n```\ncolor: #notatag;\n```\n#after";
        assert_eq!(note(body).tags(), ["real", "after"]);
    }

    #[test]
    fn checklists_are_counted() {
        assert_eq!(note("no boxes").checklist(), None);
        assert_eq!(note("- [x] a\n- [ ] b\n- [X] c\n- [ ] d").checklist(), Some((2, 4)));
    }

    #[test]
    fn words_are_counted_not_the_gaps() {
        assert_eq!(note(" one  two\n\nthree ").word_count(), 3);
        assert_eq!(note(" \n ").word_count(), 0);
    }
}
