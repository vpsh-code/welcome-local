//! Terminal Wi-Fi setup for a camera, over the Bluetooth helper (the same helper the page uses).
//!
//! One implementation for Linux and macOS: find the camera, list the 2.4 GHz networks this computer
//! can see, ask which one and for its password (hidden), and send them to the camera. The password is
//! never printed, logged or put on a command line.
use super::{Result, error};
use serde_json::{Value, json};
use std::{
    io::{BufRead, BufReader, Write},
    os::unix::net::UnixStream,
    path::{Path, PathBuf},
    time::Duration,
};

/// Where answers come from (the terminal, or a script in tests).
pub trait Ask {
    fn line(&mut self, prompt: &str) -> Result<String>;
    fn secret(&mut self, prompt: &str) -> Result<String>;
}

pub struct Terminal;
impl Ask for Terminal {
    fn line(&mut self, prompt: &str) -> Result<String> {
        print!("{prompt}");
        std::io::stdout().flush()?;
        let mut s = String::new();
        if std::io::stdin().read_line(&mut s)? == 0 {
            return Err(error("No answer was given"));
        }
        Ok(s.trim_end_matches(['\n', '\r']).to_owned())
    }
    fn secret(&mut self, prompt: &str) -> Result<String> {
        Ok(rpassword::prompt_password(prompt)?)
    }
}

/// The helper's private socket on this computer (or the one shared into the container).
pub fn default_socket() -> PathBuf {
    if let Some(p) = std::env::var_os("WELCOME_BT_SOCKET") {
        return PathBuf::from(p);
    }
    if cfg!(target_os = "macos") {
        return PathBuf::from(std::env::var_os("HOME").unwrap_or_default())
            .join(".welcome-local/run/bluetooth.sock");
    }
    let shared = Path::new("/run/welcome-bluetooth/bluetooth.sock");
    if shared.exists() {
        return shared.to_path_buf();
    }
    let runtime = std::env::var_os("XDG_RUNTIME_DIR")
        .map(PathBuf::from)
        .unwrap_or_else(|| {
            use std::os::unix::fs::MetadataExt;
            let uid = std::fs::metadata("/proc/self")
                .map(|m| m.uid())
                .unwrap_or(0);
            PathBuf::from(format!("/tmp/welcome-{uid}"))
        });
    runtime.join("welcome-bluetooth/bluetooth.sock")
}

fn call(sock: &Path, request: &Value, seconds: u64) -> Result<Value> {
    let mut stream = UnixStream::connect(sock).map_err(|_| {
        error("The Bluetooth helper is not reachable. ./install.sh starts it on a computer with a Bluetooth adapter (on a Mac it is the Welcome app's helper).")
    })?;
    stream.set_read_timeout(Some(Duration::from_secs(seconds)))?;
    stream.set_write_timeout(Some(Duration::from_secs(10)))?;
    let mut line = serde_json::to_vec(request)?;
    line.push(b'\n');
    stream.write_all(&line)?;
    let mut reply = String::new();
    BufReader::new(stream).read_line(&mut reply)?;
    serde_json::from_str(&reply).map_err(|_| {
        error("The Bluetooth helper gave no usable answer. Check its log (./doctor.sh bluetooth).")
    })
}

fn choose<'a, T>(
    ask: &mut dyn Ask,
    out: &mut dyn Write,
    items: &'a [T],
    label: impl Fn(&T) -> String,
    prompt: &str,
) -> Result<&'a T> {
    for (i, item) in items.iter().enumerate() {
        writeln!(out, "  {}  {}", i + 1, label(item))?;
    }
    loop {
        let answer = ask.line(prompt)?;
        if let Some(item) = answer
            .trim()
            .parse::<usize>()
            .ok()
            .and_then(|n| n.checked_sub(1))
            .and_then(|n| items.get(n))
        {
            return Ok(item);
        }
        writeln!(out, "  Type one of the numbers.")?;
    }
}

pub fn run_with(sock: &Path, ask: &mut dyn Ask, out: &mut dyn Write) -> Result<()> {
    writeln!(
        out,
        "Looking for the camera over Bluetooth (about 15 seconds). Power it and put it upright, within a few metres."
    )?;
    let reply = call(sock, &json!({"op": "scan"}), 60)?;
    if let Some(e) = reply["error"].as_str() {
        return Err(error(e));
    }
    let cameras: Vec<String> = reply["cameras"]
        .as_array()
        .map(|a| {
            a.iter()
                .filter_map(|c| c["address"].as_str().map(str::to_owned))
                .collect()
        })
        .unwrap_or_default();
    let address = match cameras.as_slice() {
        [] => {
            return Err(error(
                "No camera found over Bluetooth. Is it powered, upright and close? A camera already on your network or on a cable does not need this step.",
            ));
        }
        [one] => one.clone(),
        many => choose(ask, out, many, Clone::clone, "Which camera? ")?.clone(),
    };
    writeln!(out, "Camera found: {address}")?;

    writeln!(
        out,
        "Looking at the Wi-Fi networks this computer can see (2.4 GHz only: the camera cannot use 5 GHz)..."
    )?;
    let nets = call(sock, &json!({"op": "wifi-scan"}), 60)?;
    if let Some(e) = nets["error"].as_str() {
        // A server often has no Wi-Fi card or NetworkManager to list networks: the name can be typed.
        writeln!(out, "{e} You can type the network name instead.")?;
    }
    let usable: Vec<(String, i64)> = nets["networks"]
        .as_array()
        .map(|a| {
            a.iter()
                .filter(|n| n["allowed"].as_bool().unwrap_or(true))
                .filter_map(|n| {
                    Some((
                        n["ssid"].as_str()?.to_owned(),
                        n["signal"].as_i64().unwrap_or(0),
                    ))
                })
                .collect()
        })
        .unwrap_or_default();
    let ssid = if usable.is_empty() {
        ask.line("Type the network name (2.4 GHz, WPA2): ")?
            .trim()
            .to_owned()
    } else {
        choose(
            ask,
            out,
            &usable,
            |(s, q)| format!("{s}  (signal {q})"),
            "Which network? ",
        )?
        .0
        .clone()
    };
    if !(1..=32).contains(&ssid.len()) {
        return Err(error("A Wi-Fi name is 1 to 32 characters."));
    }

    let password = ask.secret(&format!("Password for {ssid} (hidden): "))?;
    if !(8..=63).contains(&password.len()) {
        return Err(error(
            "This camera needs a WPA2 password of 8 to 63 characters.",
        ));
    }
    writeln!(
        out,
        "Sending the network to the camera. This takes up to 3 minutes; keep the camera close."
    )?;
    let result = call(
        sock,
        &json!({"op": "join", "address": address, "ssid": ssid, "password": password, "disposable": true}),
        200,
    )?;
    if result["joined"].as_bool() == Some(true) {
        writeln!(out, "The camera accepted the network and is joining it.")?;
        return Ok(());
    }
    Err(error(result["error"].as_str().unwrap_or(
        "The camera did not join. Check the password and that the network is 2.4 GHz.",
    )))
}

pub fn run(socket: Option<PathBuf>) -> Result<()> {
    let sock = socket.unwrap_or_else(default_socket);
    run_with(&sock, &mut Terminal, &mut std::io::stdout())?;
    println!(
        "Next: finish pairing with the camera's PIN (open the Welcome page, or run ./pair.sh on a server)."
    );
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::{
        os::unix::net::UnixListener,
        sync::{
            Arc, Mutex,
            atomic::{AtomicUsize, Ordering},
        },
    };

    static N: AtomicUsize = AtomicUsize::new(0);

    struct Script(Vec<String>);
    impl Ask for Script {
        fn line(&mut self, _: &str) -> Result<String> {
            if self.0.is_empty() {
                return Err(error("No answer was given"));
            }
            Ok(self.0.remove(0))
        }
        fn secret(&mut self, p: &str) -> Result<String> {
            self.line(p)
        }
    }

    /// A fake helper speaking the one-JSON-line protocol. Returns the socket and the requests seen.
    fn helper(join: Value, no_listing: bool) -> (PathBuf, Arc<Mutex<Vec<Value>>>) {
        let path = std::env::temp_dir().join(format!(
            "wl-{}-{}.sock",
            std::process::id(),
            N.fetch_add(1, Ordering::SeqCst)
        ));
        let _ = std::fs::remove_file(&path);
        let listener = UnixListener::bind(&path).unwrap();
        let seen = Arc::new(Mutex::new(Vec::new()));
        let log = seen.clone();
        std::thread::spawn(move || {
            for conn in listener.incoming() {
                let Ok(mut conn) = conn else { return };
                let mut line = String::new();
                BufReader::new(conn.try_clone().unwrap())
                    .read_line(&mut line)
                    .unwrap();
                let req: Value = serde_json::from_str(&line).unwrap();
                let reply = match req["op"].as_str().unwrap() {
                    "scan" => json!({"cameras": [{"address": "AA:BB:CC:DD:EE:FF"}]}),
                    "wifi-scan" if no_listing => {
                        json!({"error": "This computer cannot list Wi-Fi networks."})
                    }
                    "wifi-scan" => json!({"networks": [
                        {"ssid": "Home", "signal": 70, "allowed": true},
                        {"ssid": "Other", "signal": 40, "allowed": true}]}),
                    _ => join.clone(),
                };
                log.lock().unwrap().push(req);
                let _ = writeln!(conn, "{reply}");
            }
        });
        (path, seen)
    }

    fn run_script(
        join: Value,
        answers: &[&str],
        no_listing: bool,
    ) -> (Result<()>, String, Vec<Value>) {
        let (path, seen) = helper(join, no_listing);
        let mut out = Vec::new();
        let mut ask = Script(answers.iter().map(|s| s.to_string()).collect());
        let result = run_with(&path, &mut ask, &mut out);
        let _ = std::fs::remove_file(&path);
        let requests = seen.lock().unwrap().clone();
        (result, String::from_utf8(out).unwrap(), requests)
    }

    #[test]
    fn success_sends_the_chosen_network_and_never_prints_the_password() {
        let (r, out, reqs) = run_script(
            json!({"joined": true}),
            &["1", "secret-password-123"],
            false,
        );
        assert!(r.is_ok());
        assert!(!out.contains("secret-password-123"));
        let join = reqs.last().unwrap();
        assert_eq!(join["op"], "join");
        assert_eq!(join["ssid"], "Home");
        assert_eq!(join["address"], "AA:BB:CC:DD:EE:FF");
        assert_eq!(join["disposable"], true);
    }

    #[test]
    fn second_network_can_be_chosen_and_a_bad_number_is_asked_again() {
        let (r, out, reqs) = run_script(
            json!({"joined": true}),
            &["9", "2", "secret-password-123"],
            false,
        );
        assert!(r.is_ok());
        assert!(out.contains("Type one of the numbers."));
        assert_eq!(reqs.last().unwrap()["ssid"], "Other");
    }

    #[test]
    fn the_helpers_error_is_shown_not_hidden() {
        let (r, out, _) = run_script(
            json!({"error": "The camera cannot see \"Home\"."}),
            &["1", "secret-password-123"],
            false,
        );
        assert!(r.unwrap_err().to_string().contains("cannot see"));
        assert!(!out.contains("secret-password-123"));
    }

    #[test]
    fn a_short_password_is_refused_before_anything_is_sent() {
        let (r, _, reqs) = run_script(json!({"joined": true}), &["1", "short"], false);
        assert!(r.unwrap_err().to_string().contains("8 to 63"));
        assert!(!reqs.iter().any(|q| q["op"] == "join"));
    }

    #[test]
    fn a_server_that_cannot_list_networks_lets_you_type_the_name() {
        let (r, out, reqs) = run_script(
            json!({"joined": true}),
            &["TypedNet", "secret-password-123"],
            true,
        );
        assert!(r.is_ok());
        assert!(out.contains("type the network name"));
        assert_eq!(reqs.last().unwrap()["ssid"], "TypedNet");
    }

    #[test]
    fn a_missing_helper_gives_a_plain_message() {
        let mut out = Vec::new();
        let e = run_with(
            Path::new("/nonexistent/bluetooth.sock"),
            &mut Script(vec![]),
            &mut out,
        )
        .unwrap_err();
        assert!(e.to_string().contains("not reachable"));
    }
}
