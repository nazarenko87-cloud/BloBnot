//! Notes as files for others, and the pictures in them.
use std::{
    fs,
    io::Write,
    path::{Path, PathBuf},
    sync::mpsc::Sender,
};

use base64::{Engine, prelude::BASE64_STANDARD};
use blobnot_core::{attachments::decode_name, error::Error, safe_file::create_free};
use tauri::{AppHandle, Manager, http, webview::PlatformWebview};

use crate::session::{Session, attachments};

const PAGE_STYLE: &str = "body{font-family:'Segoe UI',sans-serif;max-width:760px;margin:2rem auto;padding:0 1rem;\
line-height:1.6;color:#222;overflow-wrap:anywhere}h1,h2,h3{color:#0b5560}code,pre{background:#f0f0f0;border-radius:3px}\
code{padding:2px 4px}pre{padding:12px;overflow-x:auto}table{border-collapse:collapse}td,th{border:1px solid #ccc;\
padding:4px 10px;text-align:left}img{max-width:100%}.sticker{width:44px;height:44px;vertical-align:middle}\
.task{list-style:none;margin-left:-1.4em}.callout{border-left:3px solid #0b5560;background:#0b556014;padding:8px 12px;\
margin:8px 0}dl{display:grid;grid-template-columns:max-content 1fr;gap:2px 16px;color:#555}dd{margin:0}";

/// The kind of a picture by its name; `None` for any other file.
fn picture_kind(name: &str) -> Option<&'static str> {
    match name.rsplit_once('.')?.1.to_lowercase().as_str() {
        "png" => Some("image/png"),
        "jpg" | "jpeg" => Some("image/jpeg"),
        "gif" => Some("image/gif"),
        "webp" => Some("image/webp"),
        "bmp" => Some("image/bmp"),
        _ => None,
    }
}

/// The attached picture named in an address, once the password was given.
pub fn attached_picture(app: &AppHandle, encoded: &str) -> Option<(&'static str, Vec<u8>)> {
    let vault = app.state::<Session>().vault().ok()??;
    let name = decode_name(encoded);
    let kind = picture_kind(&name)?;
    Some((kind, fs::read(attachments(&vault).path(&name).ok()?).ok()?))
}

/// The picture of a sticker, which comes with the program.
pub fn sticker(app: &AppHandle, address: &str) -> Option<(&'static str, Vec<u8>)> {
    let name = address.strip_prefix('/').filter(|name| name.starts_with("assets/stickers/"))?;
    app.asset_resolver().get(name.to_string()).map(|asset| ("image/png", asset.bytes))
}

/// Answers the page's request for `attachment://localhost/<name>`.
pub fn respond(app: &AppHandle, request: &http::Request<Vec<u8>>) -> http::Response<Vec<u8>> {
    let found = attached_picture(app, request.uri().path().trim_start_matches('/'));
    let (status, kind, body) = found.map_or((404, "text/plain", Vec::new()), |(kind, body)| (200, kind, body));
    let answer = http::Response::builder().status(status).header("Content-Type", kind);
    answer.header("X-Content-Type-Options", "nosniff").body(body).expect("the headers are valid")
}

fn escaped(text: &str) -> String {
    text.replace('&', "&amp;").replace('<', "&lt;").replace('>', "&gt;")
}

/// `body` with its pictures inside: `load` gives their bytes.
pub fn with_pictures(body: &str, load: impl Fn(&str) -> Option<(&'static str, Vec<u8>)>) -> String {
    let mut parts = body.split("<img src=\"");
    let mut whole = parts.next().unwrap_or_default().to_string();
    for part in parts {
        let (address, rest) = part.split_once('"').unwrap_or((part, ""));
        let data = load(address).map(|(kind, bytes)| format!("data:{kind};base64,{}", BASE64_STANDARD.encode(bytes)));
        whole += &format!("<img src=\"{}\"{rest}", data.as_deref().unwrap_or(address));
    }
    whole
}

/// A page that needs no other files: `load` gives the bytes of its pictures.
pub fn html_page(title: &str, body: &str, load: impl Fn(&str) -> Option<(&'static str, Vec<u8>)>) -> String {
    let whole = with_pictures(body, load);
    let title = escaped(title);
    format!(
        "<!DOCTYPE html>\n<html>\n<head>\n<meta charset=\"utf-8\">\n<title>{title}</title>\n<style>{PAGE_STYLE}</style>\n\
         </head>\n<body>\n{whole}\n</body>\n</html>\n"
    )
}

/// Writes a new file into `dir`; never over another one.
pub fn write(dir: &Path, name: &str, bytes: &[u8]) -> Result<PathBuf, Error> {
    let (path, mut file) = create_free(dir, name)?;
    match file.write_all(bytes).and_then(|()| file.sync_all()) {
        Ok(()) => Ok(path),
        Err(e) => {
            drop(file);
            let _ = fs::remove_file(&path);
            Err(Error::Io { path: path.display().to_string(), cause: e.to_string() })
        }
    }
}

/// Starts printing the page to `path`; `done` gets the outcome.
#[cfg(windows)]
pub fn print(webview: &PlatformWebview, path: &Path, done: Sender<Result<(), String>>) {
    let answer = done.clone();
    if let Err(error) = start_print(webview, path, done) {
        let _ = answer.send(Err(error.to_string()));
    }
}

#[cfg(not(windows))]
pub fn print(_: &PlatformWebview, _: &Path, done: Sender<Result<(), String>>) {
    let _ = done.send(Err("only on Windows".to_string()));
}

#[cfg(windows)]
fn start_print(webview: &PlatformWebview, path: &Path, done: Sender<Result<(), String>>) -> windows::core::Result<()> {
    use webview2_com::{
        Microsoft::Web::WebView2::Win32::{ICoreWebView2_7, ICoreWebView2Environment6},
        PrintToPdfCompletedHandler,
    };
    use windows::core::{HSTRING, Interface};

    // A4 and its margins, in inches. The page numbers stand in the lower one.
    const PAGE: (f64, f64) = (8.27, 11.69);
    const MARGIN: f64 = 0.62;
    // SAFETY: called on the window's thread, as `with_webview` does, with
    // objects this webview gave.
    unsafe {
        let view: ICoreWebView2_7 = webview.controller().CoreWebView2()?.cast()?;
        let settings = webview.environment().cast::<ICoreWebView2Environment6>()?.CreatePrintSettings()?;
        settings.SetPageWidth(PAGE.0)?;
        settings.SetPageHeight(PAGE.1)?;
        settings.SetMarginTop(MARGIN)?;
        settings.SetMarginBottom(MARGIN)?;
        settings.SetMarginLeft(MARGIN)?;
        settings.SetMarginRight(MARGIN)?;
        settings.SetShouldPrintBackgrounds(true)?;
        let handler = PrintToPdfCompletedHandler::create(Box::new(move |result, is_printed| {
            let outcome = result.map_err(|e| e.to_string());
            let _ = done.send(outcome.and_then(|()| if is_printed { Ok(()) } else { Err("not printed".to_string()) }));
            Ok(())
        }));
        view.PrintToPdf(&HSTRING::from(path), &settings, &handler)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_page_carries_its_pictures() {
        let body = "<p><img src=\"/a.png\" alt=\"a\"> <img src=\"/none.png\"></p>";
        let load = |address: &str| (address == "/a.png").then(|| ("image/png", b"abc".to_vec()));
        let page = html_page("A <b> & c", body, load);
        assert!(page.contains("<p><img src=\"data:image/png;base64,YWJj\" alt=\"a\"> <img src=\"/none.png\"></p>"));
        assert!(page.contains("<title>A &lt;b&gt; &amp; c</title>"));
    }

    #[test]
    fn only_pictures_are_shown() {
        assert_eq!(picture_kind("Фото.JPG"), Some("image/jpeg"));
        for name in ["a.svg", "a.html", "png", "a.png.exe"] {
            assert_eq!(picture_kind(name), None, "{name}");
        }
    }
}
