//! Reminders of a note, of a line in it (`{{remind:}}`), and those of their
//! own from the calendar.
use chrono::Local;
use serde::{Deserialize, Serialize};

use super::Vault;
use crate::{error::Result, line_reminders, moment::Moment, note::Note, small_files::CalendarEvent};

/// A reminder whose time has come.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(tag = "kind", rename_all = "camelCase")]
pub enum Due {
    Note { title: String },
    Line { path: String, title: String },
    Event { id: String, title: String },
}

impl Vault {
    pub fn has_reminder(&self, note: &Note) -> bool {
        self.files.reminders.has(&note.title) || !note.line_reminders().is_empty()
    }

    /// Sets the reminder of the note `title`, or takes it off.
    pub fn set_reminder(&self, title: &str, when: Option<Moment>) -> Result<()> {
        self.files.reminders.set(title, when);
        self.files.reminders.sync()
    }

    pub fn add_event(&self, title: &str, when: Moment) -> Result<()> {
        let id = Local::now().timestamp_micros().to_string();
        let event = CalendarEvent { id: id.clone(), title: title.to_string(), when };
        self.files.events.set(&id, Some(event));
        self.files.events.sync()
    }

    pub fn delete_event(&self, id: &str) -> Result<()> {
        self.files.events.set(id, None);
        self.files.events.sync()
    }

    /// The first reminder that is due. It stays due until [`Self::settle`].
    pub fn check_due(&self, now: Moment) -> Option<Due> {
        let of_note = self.files.reminders.all().into_iter().find(|(_, when)| when.is_before(now));
        if let Some((title, _)) = of_note {
            return Some(Due::Note { title });
        }
        let is_due = |note: &Note| note.line_reminders().iter().any(|when| !when.is_after(now));
        if let Some(note) = self.state().notes.iter().find(|n| is_due(n)) {
            return Some(Due::Line { path: note.path.clone(), title: note.title.clone() });
        }
        let event = self.files.events.all().into_values().find(|e| e.when.is_before(now))?;
        Some(Due::Event { id: event.id, title: event.title })
    }

    /// Takes a due reminder off, or puts it off to `until`.
    pub fn settle(&self, due: &Due, now: Moment, until: Option<Moment>) -> Result<()> {
        match due {
            Due::Note { title } if self.files.reminders.has(title) => self.set_reminder(title, until),
            Due::Note { .. } => Ok(()),
            Due::Event { id, .. } => {
                let event = self.files.events.get(id);
                let moved = event.zip(until).map(|(event, when)| CalendarEvent { when, ..event });
                self.files.events.set(id, moved);
                self.files.events.sync()
            }
            Due::Line { path, .. } => {
                // What the note says now, not when the alert came up.
                let Some(note) = self.refresh(path) else { return Ok(()) };
                let body = match until {
                    Some(until) => line_reminders::move_due(&note.body, now, until),
                    None => line_reminders::strip_due(&note.body, now),
                };
                body.map_or(Ok(()), |body| self.edit_and_flush(path, body))
            }
        }
    }
}
