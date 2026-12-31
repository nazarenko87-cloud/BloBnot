//! BloBnot: a window on a PC, pages on a phone. The notes are in the core.
mod commands;
mod export;
#[cfg(target_os = "android")]
mod phone;
mod session;
mod view;
mod words;

#[cfg(desktop)]
use std::{env, path::PathBuf};

#[cfg(desktop)]
use tauri::Manager;
use tauri::{Builder, Wry};

use commands::{boards, files, pages, views};
#[cfg(desktop)]
use session::Session;

/// The program's own folder, the one of 2.x: its vault and password stay.
/// `BLOBNOT_HOME` names another one, to try things out.
#[cfg(desktop)]
fn home_dir() -> Option<PathBuf> {
    let user = || env::home_dir().map(|home| home.join(".bloknot"));
    env::var_os("BLOBNOT_HOME").map(PathBuf::from).or_else(user)
}

/// What only a window on a PC needs.
#[cfg(desktop)]
fn on_this_device(builder: Builder<Wry>) -> Builder<Wry> {
    let home = home_dir().expect("the user has a home folder");
    // Two windows would write over each other: the second start shows the first.
    // One with a folder of its own, as the checks have, may stand beside it.
    let one_window = tauri_plugin_single_instance::init(|app, _, _| {
        if let Some(window) = app.get_webview_window("main") {
            let _ = window.unminimize();
            let _ = window.set_focus();
        }
    });
    let builder = if env::var_os("BLOBNOT_HOME").is_some() { builder } else { builder.plugin(one_window) };
    builder.plugin(tauri_plugin_window_state::Builder::default().build()).manage(Session::new(home))
}

#[cfg(target_os = "android")]
fn on_this_device(builder: Builder<Wry>) -> Builder<Wry> {
    builder.plugin(phone::plugin())
}

#[cfg_attr(mobile, tauri::mobile_entry_point)]
pub fn run() {
    on_this_device(Builder::default())
        .plugin(tauri_plugin_dialog::init())
        .plugin(tauri_plugin_opener::init())
        .register_asynchronous_uri_scheme_protocol("attachment", |context, request, responder| {
            let app = context.app_handle().clone();
            tauri::async_runtime::spawn_blocking(move || responder.respond(export::respond(&app, &request)));
        })
        .invoke_handler(tauri::generate_handler![
            commands::start,
            commands::unlock,
            commands::set_password,
            commands::open_vault,
            commands::use_folder,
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
            boards::list_boards,
            boards::read_board,
            boards::save_board,
            boards::create_board,
            boards::rename_board,
            boards::trash_board,
            boards::restore_board,
            views::change_setting,
            views::add_task,
            views::edit_task,
            views::complete_task,
            views::reopen_task,
            views::delete_task,
            views::task_archive,
            views::due,
            views::settle,
            views::set_reminder,
            views::add_event,
            views::delete_event,
            views::set_field,
            views::toggle_secret,
            views::set_glyph,
            views::set_folder_colour,
            views::move_folder,
            views::archive_note,
            views::load_shelf,
            views::restore_note,
            views::delete_forever,
            views::templates,
            views::use_template,
            files::attach_files,
            files::attach_picture,
            files::attachment_sizes,
            files::open_attachment,
            files::save_attachment,
            files::delete_attachment,
            files::back_up,
            files::export_html,
            files::with_pictures,
            files::save_export,
            files::export_pdf,
            files::note_context,
            pages::show_note,
            pages::catch_up,
            pages::take_text,
            pages::refresh,
            pages::rest,
            pages::quick_note,
            pages::matching,
            pages::looks_of_2x,
            #[cfg(target_os = "android")]
            phone::pick_folder,
            #[cfg(target_os = "android")]
            phone::is_trial,
            #[cfg(target_os = "android")]
            phone::save_page,
            #[cfg(target_os = "android")]
            phone::print,
            #[cfg(target_os = "android")]
            phone::leave,
            #[cfg(target_os = "android")]
            phone::set_bars,
        ])
        .run(tauri::generate_context!())
        .expect("the window opens");
}
