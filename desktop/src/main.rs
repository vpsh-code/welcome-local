//! Optional local Tauri shell. No IPC commands, remote capabilities or shell plugin.
use std::{
    io::{BufRead, BufReader},
    process::{Child, Command, Stdio},
};
use tauri::{WebviewUrl, WebviewWindowBuilder};
struct Backend(Child);
impl Drop for Backend {
    fn drop(&mut self) {
        let _ = self.0.kill();
        let _ = self.0.wait();
    }
}
fn main() -> Result<(), Box<dyn std::error::Error>> {
    let executable =
        std::env::var_os("NETATMO_GUI_BACKEND").ok_or("Use scripts/open-setup.sh --desktop")?;
    let mut child = Backend(
        Command::new(executable)
            .args(["gui", "--no-browser"])
            .stdin(Stdio::null())
            .stdout(Stdio::piped())
            .stderr(Stdio::null())
            .spawn()?,
    );
    let mut reader = BufReader::new(child.0.stdout.take().ok_or("Missing setup pipe")?);
    let mut line = String::new();
    reader.read_line(&mut line)?;
    let url: tauri::Url = line.trim().parse()?;
    let token = url.fragment().ok_or("Missing local setup session")?;
    if url.scheme() != "http"
        || url.host_str() != Some("127.0.0.1")
        || !url.port().is_some_and(|p| p >= 1024)
        || !url.username().is_empty()
        || url.password().is_some()
        || url.path() != "/"
        || url.query().is_some()
        || token.len() != 64
        || !token.bytes().all(|c| c.is_ascii_hexdigit())
    {
        return Err("Invalid local setup session".into());
    }
    let setup_port = url.port();
    // Keep draining safe backend messages, without sending them to desktop logs.
    std::thread::spawn(move || {
        let mut buf = String::new();
        while reader.read_line(&mut buf).is_ok_and(|n| n > 0) {
            buf.clear();
        }
    });
    tauri::Builder::default()
        .setup(move |app| {
            WebviewWindowBuilder::new(app, "setup", WebviewUrl::External(url.clone()))
                .title("Netatmo Welcome Local")
                .inner_size(1120.0, 780.0)
                .min_inner_size(640.0, 520.0)
                .on_navigation(move |u| {
                    u.scheme() == "http"
                        && u.host_str() == Some("127.0.0.1")
                        && u.username().is_empty()
                        && u.password().is_none()
                        && (u.port() == setup_port
                            || (u.port().is_some_and(|p| p >= 1024) && u.path() == "/stream.html"))
                })
                .on_new_window(|_, _| tauri::webview::NewWindowResponse::Deny)
                .build()?;
            Ok(())
        })
        .run(tauri::generate_context!())?;
    drop(child);
    Ok(())
}
