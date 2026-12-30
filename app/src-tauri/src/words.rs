//! What went wrong, in the words of the user.
use blobnot_core::error::Error;

pub fn error(error: &Error) -> String {
    match error {
        Error::Io { path, cause } => format!("Файл недоступен: {path} ({cause})"),
        Error::NameTaken(name) => format!("«{name}» уже есть"),
        Error::Unreachable(path) => format!("Папка базы недоступна: {path}"),
        Error::NoNote(path) => format!("Заметки нет на диске: {path}"),
        Error::BadName(name) => format!("Это имя не подходит: {name}"),
        Error::NotSaved(title) => format!("Текст заметки «{title}» ещё не сохранён"),
    }
}
