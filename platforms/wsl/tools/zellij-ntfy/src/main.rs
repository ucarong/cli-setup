use serde::Deserialize;
use serde_json::Value;
use std::collections::{HashMap, HashSet};
use std::env;
use std::process::{Command, ExitCode};
use std::thread;
use std::time::Duration;

const VERSION: &str = env!("CARGO_PKG_VERSION");

#[derive(Debug, Deserialize)]
struct Pane {
    id: u64,
    #[serde(default)]
    is_plugin: bool,
    #[serde(default)]
    tab_name: Option<String>,
    #[serde(default)]
    pane_command: Option<String>,
    #[serde(default)]
    attention: Option<Attention>,
    #[serde(default)]
    program_status: Option<Vec<ProgramStatus>>,
}

#[derive(Debug, Deserialize)]
struct Attention {
    #[serde(default)]
    status: String,
    #[serde(default)]
    since_ms: Option<u64>,
    #[serde(default)]
    changed_ms: Option<u64>,
    #[serde(default)]
    muted: Option<Value>,
    #[serde(default)]
    remembered: Option<RememberedAttention>,
}

#[derive(Debug, Deserialize)]
struct RememberedAttention {
    #[serde(default)]
    status: String,
    #[serde(default)]
    since_ms: Option<u64>,
}

#[derive(Debug, Deserialize)]
struct ProgramStatus {
    #[serde(default)]
    app: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Eq)]
struct AlertSignature {
    source: &'static str,
    status: String,
    since_ms: u64,
}

struct Config {
    ntfy_url: String,
    ntfy_token: Option<String>,
    web_url: Option<String>,
    poll_secs: u64,
    include_focused: bool,
    session_filter: Vec<String>,
}

fn env_non_empty(key: &str) -> Option<String> {
    env::var(key)
        .ok()
        .map(|v| v.trim().to_string())
        .filter(|v| !v.is_empty())
}

fn parse_bool_env(key: &str, default: bool) -> bool {
    match env_non_empty(key) {
        Some(v) => matches!(v.to_ascii_lowercase().as_str(), "1" | "true" | "yes" | "on"),
        None => default,
    }
}

fn load_config(cli_sessions: Vec<String>) -> Result<Config, String> {
    let ntfy_url = env_non_empty("NTFY_URL")
        .ok_or_else(|| "NTFY_URL is not set (configure ~/.config/cli-setup/zellij-ntfy.env)".to_string())?;
    let ntfy_token = env_non_empty("NTFY_TOKEN");
    let web_url = env_non_empty("ZELLIJ_WEB_URL").map(|u| u.trim_end_matches('/').to_string());
    let poll_secs = env_non_empty("ZELLIJ_NTFY_POLL_SECS")
        .and_then(|v| v.parse::<u64>().ok())
        .filter(|&v| v >= 1)
        .unwrap_or(3);
    let include_focused = parse_bool_env("ZELLIJ_NTFY_INCLUDE_FOCUSED", true);

    let session_filter = if !cli_sessions.is_empty() {
        cli_sessions
    } else {
        env_non_empty("ZELLIJ_NTFY_SESSIONS")
            .map(|s| {
                s.split(',')
                    .map(|item| item.trim().to_string())
                    .filter(|item| !item.is_empty())
                    .collect()
            })
            .unwrap_or_default()
    };

    Ok(Config {
        ntfy_url,
        ntfy_token,
        web_url,
        poll_secs,
        include_focused,
        session_filter,
    })
}

fn normalize_status(raw: &str) -> String {
    raw.chars()
        .filter(|c| !c.is_whitespace() && *c != '_' && *c != '-')
        .map(|c| c.to_ascii_lowercase())
        .collect()
}

fn alert_meta(norm_status: &str) -> Option<(&'static str, &'static str, &'static str)> {
    match norm_status {
        "needsyou" => Some(("Needs your attention", "high", "bell")),
        "failed" => Some(("Command failed", "high", "x")),
        "done" => Some(("Task completed", "default", "white_check_mark")),
        _ => None,
    }
}

fn is_muted(muted: &Option<Value>) -> bool {
    match muted {
        None | Some(Value::Null) => false,
        Some(Value::Bool(b)) => *b,
        Some(Value::String(s)) => !s.trim().is_empty(),
        Some(_) => true,
    }
}

fn extract_alert(pane: &Pane, include_focused: bool) -> Option<(AlertSignature, &'static str, &'static str, &'static str)> {
    let att = pane.attention.as_ref()?;
    if is_muted(&att.muted) {
        return None;
    }

    let primary_norm = normalize_status(&att.status);
    if let Some((msg, priority, tag)) = alert_meta(&primary_norm) {
        let since = att.since_ms.unwrap_or(0);
        let ts = if since > 0 {
            since
        } else {
            att.changed_ms.unwrap_or(0)
        };
        return Some((
            AlertSignature {
                source: "attention",
                status: primary_norm,
                since_ms: ts,
            },
            msg,
            priority,
            tag,
        ));
    }

    if include_focused && primary_norm == "idle" {
        if let Some(rem) = att.remembered.as_ref() {
            let rem_norm = normalize_status(&rem.status);
            let rem_since = rem.since_ms.unwrap_or(0);
            if rem_since > 0 {
                if let Some((msg, priority, tag)) = alert_meta(&rem_norm) {
                    return Some((
                        AlertSignature {
                            source: "remembered",
                            status: rem_norm,
                            since_ms: rem_since,
                        },
                        msg,
                        priority,
                        tag,
                    ));
                }
            }
        }
    }

    None
}

fn pane_app_label(pane: &Pane) -> String {
    if let Some(app) = pane
        .program_status
        .as_deref()
        .unwrap_or(&[])
        .iter()
        .find_map(|ps| ps.app.as_deref())
        .map(str::trim)
        .filter(|s| !s.is_empty())
    {
        return app.to_string();
    }

    if let Some(cmd) = pane.pane_command.as_deref().map(str::trim).filter(|s| !s.is_empty()) {
        let first = cmd.split_whitespace().next().unwrap_or(cmd);
        let base = first.rsplit('/').next().unwrap_or(first);
        if !base.is_empty() {
            return base.to_string();
        }
    }

    "terminal".to_string()
}

fn list_active_sessions() -> Vec<String> {
    let output = match Command::new("zellij")
        .args(["list-sessions", "--no-formatting"])
        .output()
    {
        Ok(out) => out,
        Err(_) => return Vec::new(),
    };

    if !output.status.success() {
        return Vec::new();
    }

    let stdout = String::from_utf8_lossy(&output.stdout);
    let mut sessions = Vec::new();
    for line in stdout.lines() {
        if line.contains("EXITED") {
            continue;
        }
        if let Some((name, _)) = line.split_once(" [Created ") {
            let trimmed = name.trim();
            if !trimmed.is_empty() {
                sessions.push(trimmed.to_string());
            }
        }
    }
    sessions
}

fn list_panes(session: &str) -> Result<Vec<Pane>, String> {
    let output = Command::new("timeout")
        .args(["5", "zellij", "--session", session, "action", "list-panes", "--json"])
        .output()
        .or_else(|_| {
            Command::new("zellij")
                .args(["--session", session, "action", "list-panes", "--json"])
                .output()
        })
        .map_err(|e| format!("failed to run zellij for '{session}': {e}"))?;

    if !output.status.success() {
        let stderr = String::from_utf8_lossy(&output.stderr);
        return Err(format!(
            "list-panes failed for '{session}': {}",
            stderr.trim()
        ));
    }

    serde_json::from_slice::<Vec<Pane>>(&output.stdout)
        .map_err(|e| format!("failed to parse list-panes JSON for '{session}': {e}"))
}

fn send_ntfy(
    cfg: &Config,
    title: &str,
    message: &str,
    priority: &str,
    tag: &str,
    session: Option<&str>,
) -> Result<(), String> {
    let mut cmd = Command::new("curl");
    cmd.args([
        "-fsS",
        "--max-time",
        "10",
        "-H",
        &format!("Title: {title}"),
        "-H",
        &format!("Priority: {priority}"),
        "-H",
        &format!("Tags: {tag}"),
    ]);

    if let Some(token) = cfg.ntfy_token.as_deref() {
        cmd.args(["-H", &format!("Authorization: Bearer {token}")]);
    }

    if let Some(base) = cfg.web_url.as_deref() {
        let click_url = match session {
            Some(s) => format!("{base}/{s}"),
            None => base.to_string(),
        };
        cmd.args(["-H", &format!("Click: {click_url}")]);
    }

    cmd.args(["-d", message, &cfg.ntfy_url]);

    let output = cmd
        .output()
        .map_err(|e| format!("failed to execute curl: {e}"))?;

    if !output.status.success() {
        let stderr = String::from_utf8_lossy(&output.stderr);
        return Err(format!("curl returned non-zero: {}", stderr.trim()));
    }

    Ok(())
}

fn usage() {
    println!(
        "zellij-ntfy {VERSION}\n\
Usage: zellij-ntfy [OPTIONS] [SESSION ...]\n\n\
Options:\n\
  --once          Inspect active sessions once and print current alert states\n\
  --test          Send a single test notification to NTFY_URL\n\
  -V, --version   Print version\n\
  -h, --help      Print help\n\n\
Environment:\n\
  NTFY_URL                    ntfy topic URL (required)\n\
  NTFY_TOKEN                  Optional Bearer token for authenticated ntfy servers\n\
  ZELLIJ_WEB_URL              Optional base URL for click-to-open (e.g. https://zellij.example.com)\n\
  ZELLIJ_NTFY_POLL_SECS       Poll interval in seconds (default: 3)\n\
  ZELLIJ_NTFY_INCLUDE_FOCUSED Track remembered Done/NeedsYou/Failed on focused panes (default: true)\n\
  ZELLIJ_NTFY_SESSIONS        Optional comma-separated session filter (default: all active sessions)"
    );
}

fn main() -> ExitCode {
    let mut once = false;
    let mut test_mode = false;
    let mut cli_sessions = Vec::new();

    for arg in env::args().skip(1) {
        match arg.as_str() {
            "-V" | "--version" => {
                println!("zellij-ntfy {VERSION}");
                return ExitCode::SUCCESS;
            }
            "-h" | "--help" => {
                usage();
                return ExitCode::SUCCESS;
            }
            "--once" => once = true,
            "--test" => test_mode = true,
            other if other.starts_with('-') => {
                eprintln!("[ERR] Unknown option: {other}");
                return ExitCode::FAILURE;
            }
            session => cli_sessions.push(session.to_string()),
        }
    }

    let cfg = match load_config(cli_sessions) {
        Ok(c) => c,
        Err(e) => {
            eprintln!("[ERR] {e}");
            return ExitCode::FAILURE;
        }
    };

    if test_mode {
        match send_ntfy(
            &cfg,
            "Zellij · Test",
            "zellij-ntfy notification test successful",
            "high",
            "white_check_mark",
            None,
        ) {
            Ok(()) => {
                println!("[OK] Test notification sent.");
                return ExitCode::SUCCESS;
            }
            Err(e) => {
                eprintln!("[ERR] Failed to send test notification: {e}");
                return ExitCode::FAILURE;
            }
        }
    }

    println!(
        "[INFO] zellij-ntfy {VERSION} started (poll={}s, include_focused={}, click_url={})",
        cfg.poll_secs,
        cfg.include_focused,
        if cfg.web_url.is_some() { "enabled" } else { "disabled" }
    );

    let mut seen: HashMap<(String, u64), AlertSignature> = HashMap::new();
    let mut first_pass = true;

    loop {
        let sessions: Vec<String> = if cfg.session_filter.is_empty() {
            list_active_sessions()
        } else {
            cfg.session_filter.clone()
        };

        let active_session_set: HashSet<&str> = sessions.iter().map(String::as_str).collect();
        seen.retain(|(sess, _), _| active_session_set.contains(sess.as_str()));

        for session in &sessions {
            let panes = match list_panes(session) {
                Ok(p) => p,
                Err(e) => {
                    if once {
                        eprintln!("[WARN] {e}");
                    }
                    continue;
                }
            };

            let mut active_panes: HashSet<u64> = HashSet::new();
            for pane in &panes {
                if pane.is_plugin {
                    continue;
                }
                active_panes.insert(pane.id);

                let key = (session.clone(), pane.id);
                let Some((sig, status_msg, priority, tag)) =
                    extract_alert(pane, cfg.include_focused)
                else {
                    continue;
                };

                if once {
                    let tab = pane.tab_name.as_deref().unwrap_or("tab");
                    let app = pane_app_label(pane);
                    println!(
                        "[STATE] session={session} pane={} tab={tab} app={app} source={} status={} since_ms={}",
                        pane.id, sig.source, sig.status, sig.since_ms
                    );
                    continue;
                }

                if first_pass {
                    seen.insert(key, sig);
                    continue;
                }

                if seen.get(&key) == Some(&sig) {
                    continue;
                }

                let tab = pane.tab_name.as_deref().unwrap_or("tab");
                let app = pane_app_label(pane);
                let title = format!("Zellij · {session} / {tab}");
                let body = format!("[{app}] {status_msg}");

                match send_ntfy(&cfg, &title, &body, priority, tag, Some(session)) {
                    Ok(()) => {
                        println!(
                            "[SENT] session={session} pane={} tab={tab} app={app} status={}",
                            pane.id, sig.status
                        );
                        seen.insert(key, sig);
                    }
                    Err(e) => {
                        eprintln!("[WARN] ntfy send failed ({session}/{}): {e}", pane.id);
                    }
                }
            }

            seen.retain(|(sess, pid), _| sess != session || active_panes.contains(pid));
        }

        if once {
            return ExitCode::SUCCESS;
        }

        first_pass = false;
        thread::sleep(Duration::from_secs(cfg.poll_secs));
    }
}
