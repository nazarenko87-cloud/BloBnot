//! The hot tasks of the vault. Others may add to the file at any time, so a
//! save first folds in what they wrote.
use chrono::{Local, NaiveDateTime};

use super::{State, Vault};
use crate::{
    error::Result,
    hot_tasks::{self, ARCHIVE_PATH, HotTask, TASKS_PATH},
    small_files::lock,
    text::one_line,
};

fn now() -> NaiveDateTime {
    Local::now().naive_local()
}

impl State {
    fn parse_hot(&mut self, text: &str) -> Vec<HotTask> {
        hot_tasks::parse(text, now(), || self.next_hot_id())
    }

    fn next_hot_id(&mut self) -> u64 {
        self.hot_ids += 1;
        self.hot_ids
    }

    fn hot_task(&mut self, id: u64) -> Option<&mut HotTask> {
        self.hot.iter_mut().find(|t| t.id == id)
    }
}

impl Vault {
    /// Tasks to do, newest first.
    pub fn hot_open(&self) -> Vec<HotTask> {
        self.state().hot.iter().filter(|t| t.done.is_none()).cloned().collect()
    }

    /// Done tasks, last done first.
    pub fn hot_done(&self) -> Vec<HotTask> {
        hot_tasks::done_newest_first(&self.state().hot)
    }

    /// The task ticked last since the program started.
    pub fn hot_last_done(&self) -> Option<u64> {
        self.state().hot_last_done
    }

    /// Why the hot tasks could not be read the last time.
    pub fn hot_error(&self) -> Option<crate::error::Error> {
        self.state().hot_error.clone()
    }

    pub(super) fn load_hot(&self) {
        let error = self.read_hot().err();
        self.state().hot_error = error;
    }

    fn read_hot(&self) -> Result<()> {
        let _file = lock(&self.hot_file);
        let text = self.backend.read_text(TASKS_PATH)?;
        let (kept, archived) = {
            let mut state = self.state();
            if state.hot_unsaved > 0 {
                return Ok(()); // changed here meanwhile: the save takes it in
            }
            let read = state.parse_hot(&text);
            state.hot_baseline = hot_tasks::lines(&read);
            state.hot = read.clone();
            hot_tasks::split_for_archive(read, now())
        };
        if archived.is_empty() {
            return Ok(());
        }
        let archive = self.backend.read_text(ARCHIVE_PATH)?;
        self.backend.write_text(ARCHIVE_PATH, &hot_tasks::append_to_archive(&archive, &archived, now()))?;
        // Not sooner: until then the next save has to leave them in the file.
        self.state().hot.retain(|t| archived.iter().all(|gone| gone.id != t.id));
        self.backend.write_text(TASKS_PATH, &hot_tasks::serialize(&kept, &text))?;
        self.state().hot_baseline = hot_tasks::lines(&kept);
        Ok(())
    }

    fn save_hot(&self) -> Result<()> {
        let _file = lock(&self.hot_file);
        let text = self.backend.read_text(TASKS_PATH)?;
        let written = {
            let mut state = self.state();
            let disk = state.parse_hot(&text);
            let (hot, baseline) = (std::mem::take(&mut state.hot), std::mem::take(&mut state.hot_baseline));
            let merged = hot_tasks::merge_external(&hot, &baseline, &disk, || state.next_hot_id());
            state.hot_baseline = baseline;
            state.hot = merged.clone();
            merged
        };
        self.backend.write_text(TASKS_PATH, &hot_tasks::serialize(&written, &text))?;
        self.state().hot_baseline = hot_tasks::lines(&written);
        Ok(())
    }

    /// Runs `change` and saves, if it changed anything. A change that cannot be
    /// saved is taken back: the user is told, and makes it once more.
    fn change_hot(&self, change: impl FnOnce(&mut State) -> Option<()>) -> Result<()> {
        let (before, mine) = {
            let mut state = self.state();
            let before = (state.hot.clone(), state.hot_baseline.clone(), state.hot_last_done);
            if change(&mut state).is_none() {
                return Ok(());
            }
            state.hot_changes += 1;
            state.hot_unsaved += 1;
            (before, state.hot_changes)
        };
        let saved = self.save_hot();
        let mut state = self.state();
        state.hot_unsaved -= 1;
        // With a later change made meanwhile, that one saves this one too.
        if saved.is_err() && state.hot_changes == mine {
            (state.hot, state.hot_baseline, state.hot_last_done) = before;
        }
        saved
    }

    pub fn add_hot(&self, text: &str) -> Result<()> {
        let text = one_line(text);
        self.change_hot(|state| {
            let created = Some(hot_tasks::to_minute(now()));
            let id = state.next_hot_id();
            (!text.is_empty()).then(|| state.hot.insert(0, HotTask { id, text, done: None, created }))
        })
    }

    /// Rewrites a task's text; its stamps and place stay.
    pub fn edit_hot(&self, id: u64, text: &str) -> Result<()> {
        let text = one_line(text);
        self.change_hot(|state| {
            let task = state.hot_task(id).filter(|t| !text.is_empty() && t.text != text)?;
            task.text = text;
            Some(())
        })
    }

    pub fn complete_hot(&self, id: u64) -> Result<()> {
        self.change_hot(|state| {
            state.hot_task(id).filter(|t| t.done.is_none())?.done = Some(hot_tasks::to_minute(now()));
            state.hot_last_done = Some(id);
            Some(())
        })
    }

    /// Back among the open tasks, at the top.
    pub fn reopen_hot(&self, id: u64) -> Result<()> {
        self.change_hot(|state| {
            let at = state.hot.iter().position(|t| t.id == id && t.done.is_some())?;
            let task = state.hot.remove(at);
            state.hot.insert(0, HotTask { done: None, ..task });
            state.hot_last_done = state.hot_last_done.filter(|last| *last != id);
            Some(())
        })
    }

    pub fn delete_hot(&self, id: u64) -> Result<()> {
        self.change_hot(|state| {
            let at = state.hot.iter().position(|t| t.id == id)?;
            state.hot.remove(at);
            Some(())
        })
    }

    /// Archived tasks, last done first.
    pub fn load_hot_archive(&self) -> Result<Vec<HotTask>> {
        let text = self.backend.read_text(ARCHIVE_PATH)?;
        Ok(hot_tasks::done_newest_first(&hot_tasks::parse(&text, now(), || 0)))
    }
}
