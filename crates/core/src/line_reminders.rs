//! `{{remind:2026-07-13T10:00}}` tags inside a note's text.
use regex::Captures;

use crate::{
    moment::Moment,
    text::{pattern, trim},
};

pattern!(TAG, r"\{\{remind:([^}]+)\}\}");

pub fn build_tag(when: Moment) -> String {
    format!("{{{{remind:{when}}}}}")
}

fn time_of(tag: &Captures) -> Option<Moment> {
    Moment::parse(trim(&tag[1]))
}

pub fn parse_all(body: &str) -> Vec<Moment> {
    TAG.captures_iter(body).filter_map(|m| time_of(&m)).collect()
}

/// Rewrites every tag due at `now`; `None` when none is.
fn rewrite_due(body: &str, now: Moment, new_tag: &str) -> Option<String> {
    let mut is_changed = false;
    let result = TAG.replace_all(body, |m: &Captures| match time_of(m) {
        Some(t) if !t.is_after(now) => {
            is_changed = true;
            new_tag.to_string()
        }
        _ => m[0].to_string(),
    });
    is_changed.then(|| result.into_owned())
}

/// Takes out the tags due at `now`; `None` when there is nothing to do.
pub fn strip_due(body: &str, now: Moment) -> Option<String> {
    rewrite_due(body, now, "")
}

/// Moves the tags due at `now` to `until`; `None` when none is due.
pub fn move_due(body: &str, now: Moment, until: Moment) -> Option<String> {
    rewrite_due(body, now, &build_tag(until))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn at(text: &str) -> Moment {
        Moment::parse(text).unwrap()
    }

    #[test]
    fn finds_valid_tags_and_skips_broken_ones() {
        let (past, future) = (at("2026-07-01T09:00"), at("2026-12-31T18:30"));
        let body = format!("a {}\nb {{{{remind:garbage}}}}\nc {}", build_tag(past), build_tag(future));
        assert_eq!(parse_all(&body), [past, future]);
    }

    #[test]
    fn only_due_tags_are_removed_or_moved() {
        let (past, now, future) = (at("2026-07-01T09:00"), at("2026-07-12"), at("2026-12-31T18:30"));
        let later = build_tag(future);
        let body = format!("do {} later {later}", build_tag(past));
        assert_eq!(strip_due(&body, now), Some(format!("do  later {later}")));
        assert_eq!(move_due(&body, now, future), Some(format!("do {later} later {later}")));
        assert_eq!(strip_due(&later, now), None);
        assert_eq!(move_due(&later, now, future), None);
    }
}
