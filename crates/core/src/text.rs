//! Text rules shared with BloBnot 2.x, so both read a note the same way.
use std::cmp::Ordering;

/// A pattern compiled once.
macro_rules! pattern {
    ($name:ident, $re:expr) => {
        static $name: std::sync::LazyLock<regex::Regex> =
            std::sync::LazyLock::new(|| regex::Regex::new($re).expect("a valid pattern"));
    };
}
pub(crate) use pattern;

fn is_space(c: char) -> bool {
    c.is_whitespace() || c == '\u{feff}'
}

pub fn trim(s: &str) -> &str {
    s.trim_matches(is_space)
}

pub fn trim_end(s: &str) -> &str {
    s.trim_end_matches(is_space)
}

/// The order 2.x sorts names in.
pub fn compare(a: &str, b: &str) -> Ordering {
    a.encode_utf16().cmp(b.encode_utf16())
}

/// The start of `s`, at most `units` UTF-16 units long; `None` when it all fits.
pub fn cut(s: &str, units: usize) -> Option<&str> {
    let mut used = 0;
    for (at, c) in s.char_indices() {
        used += c.len_utf16();
        if used > units {
            return Some(&s[..at]);
        }
    }
    None
}

/// `s` as one line with single spaces.
pub fn one_line(s: &str) -> String {
    s.split(is_space).filter(|w| !w.is_empty()).collect::<Vec<_>>().join(" ")
}

/// A note or folder name that is safe as a file name on every platform; empty
/// when nothing usable is left.
pub fn clean_title(wanted: &str) -> String {
    let safe: String = wanted.chars().map(|c| if c < ' ' || r#"<>:"/\|?*"#.contains(c) { '-' } else { c }).collect();
    // Windows drops a trailing dot or space, which would make another clash.
    one_line(&safe).trim_end_matches(['.', ' ']).to_string()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn titles_lose_what_a_file_name_cannot_hold() {
        assert_eq!(clean_title("a/b: c?"), "a-b- c-");
        assert_eq!(clean_title("  Plans   2027. . "), "Plans 2027");
        assert_eq!(clean_title("Plans/2027"), "Plans-2027");
        assert_eq!(clean_title(" .. "), "");
    }

    #[test]
    fn a_cut_never_splits_a_character() {
        assert_eq!(cut("їжак", 4), None);
        assert_eq!(cut("їжак", 2), Some("їж"));
        assert_eq!(cut("a🚀b", 2), Some("a"));
    }
}
