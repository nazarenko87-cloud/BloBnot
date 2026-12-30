// No console window beside the program.
#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]

mod commands;
mod session;
mod view;
mod words;

use std::{env, path::PathBuf};

use tauri::Manager;

use session::Session;

/// The program's own folder. Not the one of 2.x, which has settings of its own.
/// `BLOBNOT_HOME` names another one, to try things out.
fn home_dir() -> Option<PathBuf> {
    let user = || env::home_dir().map(|home| home.join(".bloknot3"));
    env::var_os("BLOBNOT_HOME").map(PathBuf::from).or_else(user)
}

fn main() {
    let home = home_dir().expect("the user has a home folder");
    tauri::Builder::default()
        // Two windows would write over each other: the second start shows the first.
        .plugin(tauri_plugin_single_instance::init(|app, _, _| {
            if let Some(window) = app.get_webview_window("main") {
                let _ = window.unminimize();
                let _ = window.set_focus();
            }
        }))
        .plugin(tauri_plugin_window_state::Builder::default().build())
        .plugin(tauri_plugin_dialog::init())
        .plugin(tauri_plugin_opener::init())
        .manage(Session::new(home))
        .invoke_handler(tauri::generate_handler![
            commands::start,
            commands::unlock,
            commands::set_password,
            commands::open_vault,
            commands::copy_vault,
            commands::reload,
            commands::read_note,
            commands::select_note,
            commands::close_tab,
            commands::save_note,
            commands::flush,
            commands::search,
            commands::create_note,
            commands::rename_note,
            commands::move_note,
            commands::delete_note,
            commands::undo_delete,
            commands::toggle_pin,
            commands::create_folder,
            commands::rename_folder,
            commands::delete_folder,
        ])
        .run(tauri::generate_context!())
        .expect("the window opens");
}
