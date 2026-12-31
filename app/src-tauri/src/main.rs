// No console window beside the program.
#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]

fn main() {
    blobnot_app::run();
}
