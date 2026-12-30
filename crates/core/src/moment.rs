//! A point in time as the vault's files write it: wall-clock time, or UTC
//! when it ends in `Z`.
use std::fmt;

use chrono::{DateTime, Datelike, Days, Local, Months, NaiveDate, NaiveDateTime, TimeDelta, TimeZone, Timelike, Utc};

use crate::text::pattern;

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub struct Moment {
    wall: NaiveDateTime,
    is_utc: bool,
}

pattern!(
    ISO,
    r"^([+-]?[0-9]{4,6})-?([0-9]{2})-?([0-9]{2})(?:[ T]([0-9]{2})(?::?([0-9]{2})(?::?([0-9]{2})(?:[.,]([0-9]+))?)?)?( ?[zZ]| ?([-+])([0-9]{2})(?::?([0-9]{2}))?)?)?$"
);

impl Moment {
    pub fn local(wall: NaiveDateTime) -> Self {
        Self { wall, is_utc: false }
    }

    pub fn now() -> Self {
        Self::local(Local::now().naive_local())
    }

    /// The date and time as written, whatever zone it was written in.
    pub fn wall(&self) -> NaiveDateTime {
        self.wall
    }

    pub fn instant(&self) -> DateTime<Utc> {
        if self.is_utc {
            return self.wall.and_utc();
        }
        let at = |wall: NaiveDateTime| Local.from_local_datetime(&wall).earliest();
        // An hour skipped in spring does not exist: take the one after it.
        at(self.wall)
            .or_else(|| at(self.wall + TimeDelta::hours(1)))
            .map_or_else(|| self.wall.and_utc(), |t| t.to_utc())
    }

    pub fn is_before(&self, other: Moment) -> bool {
        self.instant() < other.instant()
    }

    pub fn is_after(&self, other: Moment) -> bool {
        self.instant() > other.instant()
    }

    /// Reads ISO 8601. As in 2.x a day or month too many rolls over into the
    /// next ("02-30" is the 2nd of March).
    pub fn parse(text: &str) -> Option<Self> {
        let m = ISO.captures(text)?;
        let number = |i: usize| m.get(i).map_or(Some(0), |g| g.as_str().parse::<i64>().ok());
        let fraction = m.get(7).map_or("", |g| g.as_str());
        let micros: i64 = format!("{:0<6}", fraction.get(..6).unwrap_or(fraction)).parse().ok()?;
        let first = NaiveDate::from_ymd_opt(number(1)?.try_into().ok()?, 1, 1)?;
        let shift = |date: NaiveDate, months: i64| {
            if months < 0 {
                date.checked_sub_months(Months::new(months.unsigned_abs() as u32))
            } else {
                date.checked_add_months(Months::new(months as u32))
            }
        };
        let month = shift(first, number(2)? - 1)?;
        let day = match number(3)? - 1 {
            -1 => month.checked_sub_days(Days::new(1))?,
            days => month.checked_add_days(Days::new(days as u64))?,
        };
        let time = TimeDelta::hours(number(4)?)
            + TimeDelta::minutes(number(5)?)
            + TimeDelta::seconds(number(6)?)
            + TimeDelta::microseconds(micros);
        let wall = day.and_time(chrono::NaiveTime::MIN).checked_add_signed(time)?;
        if m.get(8).is_none() {
            return Some(Self::local(wall));
        }
        let offset = TimeDelta::hours(number(10)?) + TimeDelta::minutes(number(11)?);
        let is_behind = m.get(9).is_some_and(|sign| sign.as_str() == "-");
        let wall = if is_behind { wall + offset } else { wall - offset };
        Some(Self { wall, is_utc: true })
    }
}

/// `2026-07-13T10:00:00.000`, as 2.x writes it.
impl fmt::Display for Moment {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        let (d, t) = (self.wall.date(), self.wall.time());
        let micros = t.nanosecond() / 1000 % 1_000_000;
        write!(
            f,
            "{:04}-{:02}-{:02}T{:02}:{:02}:{:02}.{:03}",
            d.year(),
            d.month(),
            d.day(),
            t.hour(),
            t.minute(),
            t.second(),
            micros / 1000
        )?;
        if micros % 1000 != 0 {
            write!(f, "{:03}", micros % 1000)?;
        }
        f.write_str(if self.is_utc { "Z" } else { "" })
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn read(text: &str) -> String {
        Moment::parse(text).map_or("-".into(), |m| m.to_string())
    }

    #[test]
    fn reads_what_the_files_hold_and_writes_it_the_same_way() {
        assert_eq!(read("2026-07-13T10:00"), "2026-07-13T10:00:00.000");
        assert_eq!(read("2026-07-13"), "2026-07-13T00:00:00.000");
        assert_eq!(read("2026-07-13 10:05:06.123456"), "2026-07-13T10:05:06.123456");
        assert_eq!(read("2026-07-13T10:00:00.000Z"), "2026-07-13T10:00:00.000Z");
        assert_eq!(read("2026-07-13T10:00+02:00"), "2026-07-13T08:00:00.000Z");
        assert_eq!(read("2026-02-30"), "2026-03-02T00:00:00.000");
        for bad in ["garbage", "", "2026", "13.07.2026", "2026-07-13T10:00 tomorrow"] {
            assert_eq!(read(bad), "-", "{bad}");
        }
    }
}
