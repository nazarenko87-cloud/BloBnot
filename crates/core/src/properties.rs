//! Note fields: flat `key: value` lines in a block fenced by `---` at the very
//! top of a note. Anything else in the block is left exactly as it is.
use indexmap::IndexMap;

use crate::text::{pattern, trim, trim_end};

#[derive(Debug, Default, PartialEq)]
pub struct FrontMatter {
    /// Fields in the order they appear, keys in their own spelling.
    pub properties: IndexMap<String, String>,
    /// Lines the block takes, fences included; 0 when there is none.
    pub line_count: usize,
}

pattern!(KEY_VALUE, r"^([A-Za-zЀ-ӿ0-9_][A-Za-z0-9_Ѐ-ӿ .\-]*?)\s*:\s*([^\r\n\x{2028}\x{2029}]*)$");

/// Name and value of a field line.
fn key_value(line: &str) -> Option<(&str, &str)> {
    let m = KEY_VALUE.captures(trim_end(line))?;
    Some((trim(m.get(1)?.as_str()), m.get(2)?.as_str()))
}

fn is_fence(line: &str) -> bool {
    trim_end(line) == "---"
}

fn closing_fence(lines: &[&str]) -> Option<usize> {
    if !is_fence(lines.first()?) {
        return None;
    }
    lines.iter().skip(1).position(|l| is_fence(l)).map(|at| at + 1)
}

fn unquote(value: &str) -> &str {
    let v = trim(value);
    ['"', '\''].iter().find_map(|&q| v.strip_prefix(q)?.strip_suffix(q)).unwrap_or(v)
}

pub fn parse_front_matter(body: &str) -> FrontMatter {
    // Most notes have no block: do not cut them into lines to find out.
    if !body.starts_with("---") {
        return FrontMatter::default();
    }
    let lines: Vec<&str> = body.split('\n').collect();
    let Some(close) = closing_fence(&lines) else {
        return FrontMatter::default();
    };
    let properties = lines[1..close]
        .iter()
        .filter_map(|line| key_value(line))
        .map(|(key, value)| (key.to_string(), unquote(value).to_string()))
        .collect();
    FrontMatter { properties, line_count: close + 1 }
}

/// The note without its fields: what a reader sees.
pub fn strip_front_matter(body: &str) -> &str {
    let mut rest = body;
    for _ in 0..parse_front_matter(body).line_count {
        rest = rest.split_once('\n').map_or("", |(_, after)| after);
    }
    rest
}

/// `value` on one line, quoted when it would otherwise be misread.
fn encode(value: &str) -> String {
    pattern!(BREAKS, r"[\r\n]+");
    let v = BREAKS.replace_all(value, " ");
    let is_misread = v != trim(&v) || v.contains(" #") || v.starts_with('#') || v == "---";
    if is_misread { format!("\"{}\"", v.replace('"', "'")) } else { v.into_owned() }
}

/// Sets `key` to `value`, adding the block or the line as needed. An empty
/// value removes the field; the block goes too once it holds nothing.
pub fn set_property(body: &str, key: &str, value: &str) -> String {
    let key = trim(key);
    if key.is_empty() {
        return body.to_string();
    }
    let lines: Vec<&str> = body.split('\n').collect();
    let is_removal = trim(value).is_empty();
    let Some(close) = closing_fence(&lines) else {
        return if is_removal { body.to_string() } else { format!("---\n{key}: {}\n---\n{body}", encode(value)) };
    };
    let wanted = key.to_lowercase();
    let mut is_found = false;
    let mut updated: Vec<String> = Vec::new();
    for line in &lines[1..close] {
        match key_value(line) {
            Some((name, _)) if name.to_lowercase() == wanted => {
                is_found = true;
                if !is_removal {
                    updated.push(format!("{name}: {}", encode(value)));
                }
            }
            _ => updated.push(line.to_string()),
        }
    }
    if !is_found && !is_removal {
        updated.push(format!("{key}: {}", encode(value)));
    }
    let rest = lines[close + 1..].join("\n");
    if updated.iter().all(|l| trim(l).is_empty()) {
        return rest;
    }
    // No line after the block: do not add one.
    let end = if close + 1 < lines.len() { "\n" } else { "" };
    format!("---\n{}\n---{end}{rest}", updated.join("\n"))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn fields(body: &str) -> Vec<(String, String)> {
        parse_front_matter(body).properties.into_iter().collect()
    }

    fn pairs(expected: &[(&str, &str)]) -> Vec<(String, String)> {
        expected.iter().map(|(k, v)| (k.to_string(), v.to_string())).collect()
    }

    #[test]
    fn reads_pairs_from_the_top_block() {
        let body = "---\nmanager: Олег\nstatus: needs fixes\nscore: 4\n---\n# Report\n";
        assert_eq!(parse_front_matter(body).line_count, 5);
        assert_eq!(fields(body), pairs(&[("manager", "Олег"), ("status", "needs fixes"), ("score", "4")]));
    }

    #[test]
    fn no_block_or_an_unclosed_one_has_no_fields() {
        for body in ["# Just a note\n---\nhr later", "", "---\nkey: v\n# no end"] {
            assert_eq!(parse_front_matter(body), FrontMatter::default());
        }
    }

    #[test]
    fn quotes_go_and_odd_lines_are_ignored() {
        let body = "---\ntitle: \"  spaced \"\n# comment\n- list item\nok: yes\n---";
        assert_eq!(fields(body), pairs(&[("title", "  spaced "), ("ok", "yes")]));
    }

    #[test]
    fn windows_line_endings_work() {
        assert_eq!(fields("---\r\nstatus: done\r\n---\r\nbody"), pairs(&[("status", "done")]));
    }

    #[test]
    fn set_adds_replaces_and_removes() {
        assert_eq!(set_property("# Note\ntext", "status", "open"), "---\nstatus: open\n---\n# Note\ntext");
        assert_eq!(
            set_property("---\nStatus: open\nscore: 3\n---\n# N", "status", "done"),
            "---\nStatus: done\nscore: 3\n---\n# N"
        );
        assert_eq!(set_property("---\na: 1\n---\nbody", "b", "2"), "---\na: 1\nb: 2\n---\nbody");
        let one = set_property("---\na: 1\nb: 2\n---\nbody", "a", "");
        assert_eq!(one, "---\nb: 2\n---\nbody");
        assert_eq!(set_property(&one, "b", " "), "body");
        assert_eq!(set_property("---\na: 1\n---", "a", "2"), "---\na: 2\n---");
    }

    #[test]
    fn lines_it_does_not_understand_stay() {
        assert_eq!(
            set_property("---\n# keep me\ntags: [a, b]\nx: 1\n---\n", "x", "2"),
            "---\n# keep me\ntags: [a, b]\nx: 2\n---\n"
        );
    }

    #[test]
    fn values_stay_on_one_safe_line() {
        assert_eq!(fields(&set_property("", "note", "two\nlines")), pairs(&[("note", "two lines")]));
        assert_eq!(fields(&set_property("", "tag", "#urgent")), pairs(&[("tag", "#urgent")]));
    }

    #[test]
    fn stripping_leaves_only_the_text() {
        assert_eq!(strip_front_matter("---\na: 1\n---\n# Hi"), "# Hi");
        assert_eq!(strip_front_matter("---\na: 1\n---"), "");
        assert_eq!(strip_front_matter("# Hi"), "# Hi");
    }
}
