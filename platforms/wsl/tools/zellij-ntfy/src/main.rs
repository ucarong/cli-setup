use serde::Deserialize;
use serde_json::Value;
use std::collections::{HashMap, HashSet};
use std::env;
use std::io::{BufRead, BufReader};
use std::process::{Command, ExitCode, Stdio};
use std::sync::{Arc, Mutex};
use std::thread;
use std::time::Duration;

const VERSION: &str = env!("CARGO_PKG_VERSION");
const BOT_TAG: &str = "robot";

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
    text: Option<String>,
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
    text: Option<String>,
    #[serde(default)]
    since_ms: Option<u64>,
}

#[derive(Debug, Deserialize)]
struct ProgramStatus {
    #[serde(default)]
    app: Option<String>,
    #[serde(default)]
    title: Option<String>,
    #[serde(default)]
    msg: Option<String>,
}

#[derive(Debug, Deserialize)]
struct NtfyEvent {
    #[serde(default)]
    event: String,
    #[serde(default)]
    message: Option<String>,
    #[serde(default)]
    tags: Option<Vec<String>>,
}

#[derive(Debug, Clone, PartialEq, Eq)]
struct AlertSignature {
    source: &'static str,
    status: String,
    since_ms: u64,
}

#[derive(Debug, Clone)]
struct PaneTarget {
    session: String,
    pane_id: u64,
    tab_name: String,
    app: String,
}

#[derive(Clone)]
struct Config {
    ntfy_url: String,
    ntfy_token: Option<String>,
    web_url: Option<String>,
    poll_secs: u64,
    include_focused: bool,
    include_summary: bool,
    summary_max_lines: usize,
    summary_max_chars: usize,
    done_priority: String,
    allow_remote_input: bool,
    allowed_apps: Vec<String>,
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

fn is_public_ntfy_sh(url: &str) -> bool {
    let lower = url.to_ascii_lowercase();
    let rest = lower
        .strip_prefix("https://")
        .or_else(|| lower.strip_prefix("http://"))
        .unwrap_or(&lower);
    let host = rest.split('/').next().unwrap_or("");
    let host_no_port = host.split(':').next().unwrap_or(host);
    host_no_port == "ntfy.sh" || host_no_port.ends_with(".ntfy.sh")
}

fn load_config(cli_sessions: Vec<String>) -> Result<Config, String> {
    let ntfy_url = env_non_empty("NTFY_URL")
        .ok_or_else(|| "NTFY_URL is not set (configure ~/.config/cli-setup/zellij-ntfy.env)".to_string())?
        .trim_end_matches('/')
        .to_string();
    let ntfy_token = env_non_empty("NTFY_TOKEN");
    let web_url = env_non_empty("ZELLIJ_WEB_URL").map(|u| u.trim_end_matches('/').to_string());
    let poll_secs = env_non_empty("ZELLIJ_NTFY_POLL_SECS")
        .and_then(|v| v.parse::<u64>().ok())
        .filter(|&v| v >= 1)
        .unwrap_or(3);
    let include_focused = parse_bool_env("ZELLIJ_NTFY_INCLUDE_FOCUSED", true);
    let summary_max_lines = env_non_empty("NTFY_SUMMARY_MAX_LINES")
        .and_then(|v| v.parse::<usize>().ok())
        .filter(|&v| v >= 1)
        .unwrap_or(20);
    let summary_max_chars = env_non_empty("NTFY_SUMMARY_MAX_CHARS")
        .and_then(|v| v.parse::<usize>().ok())
        .filter(|&v| v >= 80)
        .unwrap_or(1500);
    let done_priority = env_non_empty("ZELLIJ_NTFY_DONE_PRIORITY").unwrap_or_else(|| "default".to_string());

    let public_server = is_public_ntfy_sh(&ntfy_url);

    // Markdown summaries default ON for private/self-hosted servers, OFF on public ntfy.sh
    let mut include_summary = parse_bool_env("NTFY_INCLUDE_SUMMARY", !public_server);
    if public_server && include_summary {
        eprintln!("[WARN] Disabling NTFY_INCLUDE_SUMMARY on public ntfy.sh for privacy.");
        include_summary = false;
    }

    // Two-way remote input defaults ON only on private servers with NTFY_TOKEN configured
    let mut allow_remote_input =
        parse_bool_env("NTFY_ALLOW_REMOTE_INPUT", !public_server && ntfy_token.is_some());
    if allow_remote_input && public_server {
        eprintln!("[WARN] Refusing NTFY_ALLOW_REMOTE_INPUT on public ntfy.sh for security.");
        allow_remote_input = false;
    }
    if allow_remote_input && ntfy_token.is_none() {
        eprintln!("[WARN] Refusing NTFY_ALLOW_REMOTE_INPUT without NTFY_TOKEN authentication.");
        allow_remote_input = false;
    }

    let allowed_apps = env_non_empty("NTFY_ALLOWED_APPS")
        .map(|s| {
            s.split(',')
                .map(|a| a.trim().to_ascii_lowercase())
                .filter(|a| !a.is_empty())
                .collect::<Vec<_>>()
        })
        .filter(|v| !v.is_empty())
        .unwrap_or_else(|| {
            vec![
                "agy".to_string(),
                "antigravity".to_string(),
                "codex".to_string(),
            ]
        });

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
        include_summary,
        summary_max_lines,
        summary_max_chars,
        done_priority,
        allow_remote_input,
        allowed_apps,
        session_filter,
    })
}

fn normalize_status(raw: &str) -> String {
    raw.chars()
        .filter(|c| !c.is_whitespace() && *c != '_' && *c != '-')
        .map(|c| c.to_ascii_lowercase())
        .collect()
}

fn alert_meta<'a>(norm_status: &str, done_priority: &'a str) -> Option<(&'static str, &'a str, &'static str)> {
    match norm_status {
        "needsyou" => Some(("Needs your attention", "high", "bell")),
        "failed" => Some(("Command failed", "high", "x")),
        "done" => Some(("Task completed", done_priority, "white_check_mark")),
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

fn extract_alert<'a>(
    pane: &Pane,
    include_focused: bool,
    done_priority: &'a str,
) -> Option<(AlertSignature, &'static str, &'a str, &'static str)> {
    let att = pane.attention.as_ref()?;
    if is_muted(&att.muted) {
        return None;
    }

    let primary_norm = normalize_status(&att.status);
    if let Some((msg, priority, tag)) = alert_meta(&primary_norm, done_priority) {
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
                if let Some((msg, priority, tag)) = alert_meta(&rem_norm, done_priority) {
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

fn strip_status_prefix(text: &str) -> &str {
    let t = text.trim();
    for prefix in ["done:", "needs you:", "failed:", "working:"] {
        if let Some(rest) = t.strip_prefix(prefix) {
            return rest.trim();
        }
    }
    t
}

fn condense_markdown_summary(raw: &str, max_lines: usize, max_chars: usize) -> String {
    // Strip fenced code blocks and keep up to max_lines key summary lines
    let mut lines: Vec<String> = Vec::new();
    let mut in_code_block = false;
    let mut skipped_more = false;
    for line in raw.lines() {
        let trimmed = line.trim();
        if trimmed.starts_with("```") {
            in_code_block = !in_code_block;
            continue;
        }
        if in_code_block || trimmed.is_empty() {
            continue;
        }
        if lines.len() >= max_lines {
            skipped_more = true;
            break;
        }
        lines.push(trimmed.to_string());
    }
    let joined = if lines.is_empty() {
        raw.trim().to_string()
    } else {
        lines.join("\n")
    };
    let mut iter = joined.chars();
    let collected: String = iter.by_ref().take(max_chars).collect();
    if iter.next().is_some() || skipped_more {
        format!("{collected}\n\n… *(tap for details in Zellij Web)*")
    } else {
        collected
    }
}

fn is_divider_line(trimmed: &str) -> bool {
    let count = trimmed.chars().count();
    count >= 10
        && trimmed
            .chars()
            .all(|c| matches!(c, '─' | '━' | '═' | '╌' | '╍' | '-' | '_'))
}

fn is_prompt_line(trimmed: &str) -> bool {
    trimmed == ">"
        || trimmed == "›"
        || trimmed.starts_with("> ")
        || trimmed.starts_with("› ")
}

fn is_agent_meta_line(trimmed: &str) -> bool {
    trimmed.starts_with("▸ Thought")
        || trimmed.starts_with("○ Thought")
        || trimmed.starts_with("● Ran ")
        || trimmed.starts_with("● Ran(")
        || trimmed.starts_with("• Ran ")
        || trimmed.starts_with("✓ Ran ")
        || trimmed.starts_with("✗ Ran ")
        || trimmed.starts_with("● Edited ")
        || trimmed.starts_with("● Read ")
        || trimmed.starts_with("● Wrote ")
        || trimmed.starts_with("● Searched ")
}

fn is_tui_footer_line(trimmed: &str) -> bool {
    let lower = trimmed.to_ascii_lowercase();
    lower.contains("? for shortcuts")
        || lower.contains("ctrl+o to expand")
        || lower.contains("shift+tab")
        || lower.contains("context left")
        || (trimmed.contains(" · ")
            && (lower.starts_with("auto ")
                || lower.starts_with("accept-edits")
                || lower.starts_with("plan ")
                || lower.contains("gemini")
                || lower.contains("gpt-")
                || lower.contains("claude")))
}

fn extract_report_from_screen(screen: &str, max_lines: usize, max_chars: usize) -> Option<String> {
    let mut raw_lines: Vec<&str> = screen.lines().collect();
    while raw_lines.last().is_some_and(|l| l.trim().is_empty()) {
        raw_lines.pop();
    }
    if raw_lines.is_empty() {
        return None;
    }

    // 1. Strip bottom TUI status bar & input box (agy: two divider lines wrapping '>' prompt;
    //    codex: footer + '›' prompt line).
    let mut end = raw_lines.len();
    while end > 0 {
        let t = raw_lines[end - 1].trim();
        if t.is_empty() || is_tui_footer_line(t) {
            end -= 1;
        } else {
            break;
        }
    }

    // Check for bottom boxed input area: ... [divider] ... [> prompt] ... [divider]
    if end > 0 && is_divider_line(raw_lines[end - 1].trim()) {
        let bottom_div = end - 1;
        let search_floor = bottom_div.saturating_sub(25);
        let mut top_div: Option<usize> = None;
        let mut saw_prompt = false;
        for i in (search_floor..bottom_div).rev() {
            let t = raw_lines[i].trim();
            if is_prompt_line(t) {
                saw_prompt = true;
            } else if is_divider_line(t) && saw_prompt {
                top_div = Some(i);
                break;
            }
        }
        if let Some(td) = top_div {
            end = td;
        } else {
            end = bottom_div;
        }
    } else {
        // Fallback for non-boxed bottom prompt (e.g. codex '› ' near bottom)
        let search_floor = end.saturating_sub(8);
        for i in (search_floor..end).rev() {
            if is_prompt_line(raw_lines[i].trim()) {
                end = i;
                if end > 0 && is_divider_line(raw_lines[end - 1].trim()) {
                    end -= 1;
                }
                break;
            }
        }
    }

    while end > 0 && (raw_lines[end - 1].trim().is_empty() || is_divider_line(raw_lines[end - 1].trim())) {
        end -= 1;
    }
    if end == 0 {
        return None;
    }

    // 2. Walk upward from the end of the latest response until hitting thinking/tool/prompt markers
    let mut collected_rev: Vec<String> = Vec::new();
    let mut non_empty_count = 0usize;
    let mut truncated = false;

    for i in (0..end).rev() {
        let trimmed = raw_lines[i].trim();
        if trimmed.is_empty() {
            if non_empty_count > 0 && !collected_rev.last().is_some_and(|s| s.is_empty()) {
                collected_rev.push(String::new());
            }
            continue;
        }
        if is_divider_line(trimmed) {
            continue;
        }
        if is_agent_meta_line(trimmed) || is_prompt_line(trimmed) {
            if non_empty_count > 0 {
                break;
            }
            continue;
        }
        if non_empty_count >= max_lines {
            truncated = true;
            break;
        }
        collected_rev.push(trimmed.to_string());
        non_empty_count += 1;
    }

    while collected_rev.last().is_some_and(|s| s.is_empty()) {
        collected_rev.pop();
    }
    if collected_rev.is_empty() {
        return None;
    }

    collected_rev.reverse();
    let joined = collected_rev.join("\n");
    let mut iter = joined.chars();
    let body: String = iter.by_ref().take(max_chars).collect();
    if iter.next().is_some() || truncated {
        Some(format!("{body}\n\n… *(tap for details in Zellij Web)*"))
    } else {
        Some(body)
    }
}

fn dump_pane_screen(session: &str, pane_id: u64) -> Option<String> {
    let pane_ref = format!("terminal_{pane_id}");
    let output = Command::new("timeout")
        .args([
            "3",
            "zellij",
            "--session",
            session,
            "action",
            "dump-screen",
            "-p",
            &pane_ref,
        ])
        .output()
        .ok()?;
    if !output.status.success() {
        return None;
    }
    let text = String::from_utf8_lossy(&output.stdout).into_owned();
    if text.trim().is_empty() {
        None
    } else {
        Some(text)
    }
}

fn extract_summary_markdown(
    session: &str,
    pane: &Pane,
    max_lines: usize,
    max_chars: usize,
) -> Option<String> {
    let title = pane
        .program_status
        .as_deref()
        .and_then(|list| {
            list.iter()
                .find_map(|ps| ps.title.as_deref())
                .map(str::trim)
                .filter(|s| !s.is_empty())
        });

    // Prefer actual rendered pane report via dump-screen (captures up to max_lines,
    // unlike program_status.msg which agents often truncate to 1 paragraph).
    if let Some(screen) = dump_pane_screen(session, pane.id) {
        if let Some(report) = extract_report_from_screen(&screen, max_lines, max_chars) {
            return Some(match title {
                Some(t) => format!("**{t}**\n\n{report}"),
                None => report,
            });
        }
    }

    if let Some(ps_list) = pane.program_status.as_deref() {
        for ps in ps_list {
            if let Some(msg) = ps.msg.as_deref().map(str::trim).filter(|s| !s.is_empty()) {
                let concise = condense_markdown_summary(msg, max_lines, max_chars);
                return Some(match title {
                    Some(t) => format!("**{t}**\n\n{concise}"),
                    None => concise,
                });
            }
        }
    }

    if let Some(att) = pane.attention.as_ref() {
        if let Some(text) = att
            .text
            .as_deref()
            .map(strip_status_prefix)
            .filter(|s| !s.is_empty())
        {
            return Some(condense_markdown_summary(text, max_lines, max_chars));
        }
        if let Some(rem) = att.remembered.as_ref() {
            if let Some(text) = rem
                .text
                .as_deref()
                .map(strip_status_prefix)
                .filter(|s| !s.is_empty())
            {
                return Some(condense_markdown_summary(text, max_lines, max_chars));
            }
        }
    }

    None
}

fn list_active_sessions(filter: &[String]) -> Vec<String> {
    if !filter.is_empty() {
        return filter.to_vec();
    }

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

fn is_allowed_app(app: &str, allowed_apps: &[String]) -> bool {
    let lower = app.to_ascii_lowercase();
    allowed_apps.iter().any(|a| a == "*" || a == &lower)
}

fn collect_live_agent_targets(cfg: &Config) -> Vec<PaneTarget> {
    let mut targets = Vec::new();
    for session in list_active_sessions(&cfg.session_filter) {
        let Ok(panes) = list_panes(&session) else {
            continue;
        };
        for pane in panes {
            if pane.is_plugin {
                continue;
            }
            let app = pane_app_label(&pane);
            if is_allowed_app(&app, &cfg.allowed_apps) {
                targets.push(PaneTarget {
                    session: session.clone(),
                    pane_id: pane.id,
                    tab_name: pane.tab_name.unwrap_or_else(|| "tab".to_string()),
                    app,
                });
            }
        }
    }
    targets
}

fn send_ntfy(
    cfg: &Config,
    title: &str,
    message: &str,
    priority: &str,
    tag: &str,
    session: Option<&str>,
    markdown: bool,
) -> Result<(), String> {
    let tags = if tag.is_empty() {
        BOT_TAG.to_string()
    } else {
        format!("{BOT_TAG},{tag}")
    };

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
        &format!("Tags: {tags}"),
    ]);

    if markdown {
        cmd.args(["-H", "Markdown: yes"]);
    }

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

    cmd.args(["--data-binary", message, &cfg.ntfy_url]);

    let output = cmd
        .output()
        .map_err(|e| format!("failed to execute curl: {e}"))?;

    if !output.status.success() {
        let stderr = String::from_utf8_lossy(&output.stderr);
        return Err(format!("curl returned non-zero: {}", stderr.trim()));
    }

    Ok(())
}

fn inject_into_pane(target: &PaneTarget, text: &str) -> Result<(), String> {
    let pane_ref = format!("terminal_{}", target.pane_id);

    let write_out = Command::new("timeout")
        .args([
            "5",
            "zellij",
            "--session",
            &target.session,
            "action",
            "write-chars",
            "-p",
            &pane_ref,
            text,
        ])
        .output()
        .map_err(|e| format!("failed to run zellij write-chars: {e}"))?;

    if !write_out.status.success() {
        let stderr = String::from_utf8_lossy(&write_out.stderr);
        return Err(format!("write-chars failed: {}", stderr.trim()));
    }

    thread::sleep(Duration::from_millis(120));

    let enter_out = Command::new("timeout")
        .args([
            "5",
            "zellij",
            "--session",
            &target.session,
            "action",
            "write",
            "-p",
            &pane_ref,
            "13",
        ])
        .output()
        .map_err(|e| format!("failed to run zellij write Enter: {e}"))?;

    if !enter_out.status.success() {
        let stderr = String::from_utf8_lossy(&enter_out.stderr);
        return Err(format!("write Enter failed: {}", stderr.trim()));
    }

    Ok(())
}

fn resolve_target(
    cfg: &Config,
    explicit_hint: Option<&str>,
    last_target: &Arc<Mutex<Option<PaneTarget>>>,
) -> Result<PaneTarget, String> {
    let live = collect_live_agent_targets(cfg);
    if live.is_empty() {
        return Err(format!(
            "No active allowed agent panes found (allowed: {}).",
            cfg.allowed_apps.join(", ")
        ));
    }

    if let Some(hint) = explicit_hint {
        let h = hint.to_ascii_lowercase();
        let matches: Vec<PaneTarget> = live
            .into_iter()
            .filter(|t| {
                t.app.to_ascii_lowercase() == h
                    || t.tab_name.to_ascii_lowercase() == h
                    || t.session.to_ascii_lowercase() == h
                    || (h == "agy" && t.app.eq_ignore_ascii_case("antigravity"))
            })
            .collect();

        if let Some(found) = matches.into_iter().next() {
            return Ok(found);
        }
        return Err(format!(
            "No active agent pane matches '@{hint}'. Send `/status` to list targets."
        ));
    }

    if let Ok(guard) = last_target.lock() {
        if let Some(prev) = guard.as_ref() {
            if let Some(still_alive) = live
                .iter()
                .find(|t| t.session == prev.session && t.pane_id == prev.pane_id)
            {
                return Ok(still_alive.clone());
            }
        }
    }

    if live.len() == 1 {
        return Ok(live[0].clone());
    }

    let choices: Vec<String> = live
        .iter()
        .map(|t| format!("`@{}` ({}/{})", t.tab_name, t.session, t.app))
        .collect();
    Err(format!(
        "Multiple agent panes active. Prefix your message with one of: {}",
        choices.join(", ")
    ))
}

fn handle_remote_message(
    cfg: &Config,
    raw_msg: &str,
    last_target: &Arc<Mutex<Option<PaneTarget>>>,
) {
    let msg = raw_msg.trim();
    if msg.is_empty() {
        return;
    }

    if msg.eq_ignore_ascii_case("/status") || msg.eq_ignore_ascii_case("/help") {
        let targets = collect_live_agent_targets(cfg);
        let body = if targets.is_empty() {
            "No active agent panes (`agy` / `codex`) found.".to_string()
        } else {
            let lines: Vec<String> = targets
                .iter()
                .map(|t| {
                    format!(
                        "- `@{}` · session `{}` · pane `{}` (`{}`)",
                        t.tab_name, t.session, t.pane_id, t.app
                    )
                })
                .collect();
            format!(
                "**Active agent panes:**\n{}\n\nReply directly (routes to latest), or prefix `@agy` / `@codex`. Quick replies: `/y`, `/n`, `/status`.",
                lines.join("\n")
            )
        };
        let _ = send_ntfy(
            cfg,
            "Zellij · Status",
            &body,
            "low",
            "information_source",
            targets.first().map(|t| t.session.as_str()),
            true,
        );
        return;
    }

    let (hint, payload): (Option<&str>, &str) = if msg.eq_ignore_ascii_case("/y") {
        (None, "y")
    } else if msg.eq_ignore_ascii_case("/n") {
        (None, "n")
    } else if let Some(rest) = msg.strip_prefix('@') {
        match rest.split_once(char::is_whitespace) {
            Some((target_hint, prompt)) if !prompt.trim().is_empty() => {
                (Some(target_hint.trim()), prompt.trim())
            }
            _ => {
                let _ = send_ntfy(
                    cfg,
                    "Zellij · Reply Usage",
                    "Use `@<tab|app> <message>` (e.g. `@codex run tests`) or `/status`.",
                    "low",
                    "warning",
                    None,
                    true,
                );
                return;
            }
        }
    } else {
        (None, msg)
    };

    match resolve_target(cfg, hint, last_target) {
        Ok(target) => match inject_into_pane(&target, payload) {
            Ok(()) => {
                println!(
                    "[RECV] Delivered reply -> session={} pane={} tab={} app={}",
                    target.session, target.pane_id, target.tab_name, target.app
                );
                if let Ok(mut guard) = last_target.lock() {
                    *guard = Some(target.clone());
                }
                let ack = format!(
                    "Delivered to `{}` / `{}` (`{}`)",
                    target.session, target.tab_name, target.app
                );
                let _ = send_ntfy(
                    cfg,
                    "Zellij · Sent",
                    &ack,
                    "min",
                    "incoming_envelope",
                    Some(&target.session),
                    true,
                );
            }
            Err(e) => {
                eprintln!("[WARN] Failed to inject reply: {e}");
                let _ = send_ntfy(
                    cfg,
                    "Zellij · Delivery Failed",
                    &format!("Could not write to `{}`: {e}", target.tab_name),
                    "default",
                    "warning",
                    Some(&target.session),
                    true,
                );
            }
        },
        Err(reason) => {
            let _ = send_ntfy(
                cfg,
                "Zellij · Target Not Found",
                &reason,
                "low",
                "warning",
                None,
                true,
            );
        }
    }
}

fn spawn_reply_listener(cfg: Config, last_target: Arc<Mutex<Option<PaneTarget>>>) {
    thread::spawn(move || {
        let stream_url = format!("{}/json", cfg.ntfy_url);
        println!("[INFO] Two-way reply listener started on {stream_url}");

        loop {
            let mut cmd = Command::new("curl");
            cmd.args(["-sSN", "--no-buffer"]);
            if let Some(token) = cfg.ntfy_token.as_deref() {
                cmd.args(["-H", &format!("Authorization: Bearer {token}")]);
            }
            cmd.arg(&stream_url)
                .stdout(Stdio::piped())
                .stderr(Stdio::null());

            match cmd.spawn() {
                Ok(mut child) => {
                    if let Some(stdout) = child.stdout.take() {
                        let reader = BufReader::new(stdout);
                        for line in reader.lines() {
                            let Ok(line) = line else {
                                break;
                            };
                            let trimmed = line.trim();
                            if trimmed.is_empty() {
                                continue;
                            }
                            let Ok(ev) = serde_json::from_str::<NtfyEvent>(trimmed) else {
                                continue;
                            };
                            if ev.event != "message" {
                                continue;
                            }
                            // Ignore our own outbound messages tagged with BOT_TAG
                            if ev
                                .tags
                                .as_deref()
                                .unwrap_or(&[])
                                .iter()
                                .any(|t| t == BOT_TAG)
                            {
                                continue;
                            }
                            if let Some(msg) = ev.message.as_deref() {
                                handle_remote_message(&cfg, msg, &last_target);
                            }
                        }
                    }
                    let _ = child.wait();
                }
                Err(e) => {
                    eprintln!("[WARN] Reply listener failed to spawn curl: {e}");
                }
            }

            thread::sleep(Duration::from_secs(3));
        }
    });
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
  NTFY_URL                    ntfy topic URL (required; e.g. http://127.0.0.1:2586/zellij)\n\
  NTFY_TOKEN                  Bearer token for self-hosted/authenticated ntfy (required for remote input)\n\
  ZELLIJ_WEB_URL              Optional base URL for click-to-open (e.g. https://zellij.example.com)\n\
  NTFY_INCLUDE_SUMMARY        Send Markdown summary from agent reports (default: true on private server)\n\
  NTFY_SUMMARY_MAX_LINES      Max lines for Markdown summary (default: 20)\n\
  NTFY_SUMMARY_MAX_CHARS      Max characters for Markdown summary (default: 1500)\n\
  NTFY_ALLOW_REMOTE_INPUT     Allow smartphone replies -> Zellij agent panes (default: true when private+token)\n\
  NTFY_ALLOWED_APPS           Comma-separated allowed target apps (default: agy,antigravity,codex)\n\
  ZELLIJ_NTFY_POLL_SECS       Poll interval in seconds (default: 3)\n\
  ZELLIJ_NTFY_DONE_PRIORITY   ntfy priority for Done notifications (default: default)\n\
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
            "**zellij-ntfy** Markdown notification test successful!",
            "high",
            "white_check_mark",
            None,
            true,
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
        "[INFO] zellij-ntfy {VERSION} started (poll={}s, summary={}, remote_input={}, click_url={})",
        cfg.poll_secs,
        cfg.include_summary,
        cfg.allow_remote_input,
        if cfg.web_url.is_some() { "enabled" } else { "disabled" }
    );

    let last_target: Arc<Mutex<Option<PaneTarget>>> = Arc::new(Mutex::new(None));
    if !once && cfg.allow_remote_input {
        spawn_reply_listener(cfg.clone(), Arc::clone(&last_target));
    }

    let mut seen: HashMap<(String, u64), AlertSignature> = HashMap::new();
    let mut first_pass = true;

    loop {
        let sessions = list_active_sessions(&cfg.session_filter);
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
                    extract_alert(pane, cfg.include_focused, &cfg.done_priority)
                else {
                    continue;
                };

                let tab = pane.tab_name.as_deref().unwrap_or("tab");
                let app = pane_app_label(pane);

                if once {
                    println!(
                        "[STATE] session={session} pane={} tab={tab} app={app} source={} status={} since_ms={}",
                        pane.id, sig.source, sig.status, sig.since_ms
                    );
                    continue;
                }

                if first_pass {
                    seen.insert(key, sig);
                    if is_allowed_app(&app, &cfg.allowed_apps) {
                        if let Ok(mut guard) = last_target.lock() {
                            *guard = Some(PaneTarget {
                                session: session.clone(),
                                pane_id: pane.id,
                                tab_name: tab.to_string(),
                                app: app.clone(),
                            });
                        }
                    }
                    continue;
                }

                if seen.get(&key) == Some(&sig) {
                    continue;
                }

                let title = format!("Zellij · {session} / {tab}");
                let (body, use_markdown) = if cfg.include_summary {
                    match extract_summary_markdown(
                        session,
                        pane,
                        cfg.summary_max_lines,
                        cfg.summary_max_chars,
                    ) {
                        Some(summary) => (format!("**[{app}] {status_msg}**\n\n{summary}"), true),
                        None => (format!("**[{app}] {status_msg}**"), true),
                    }
                } else {
                    (format!("[{app}] {status_msg}"), false)
                };

                match send_ntfy(
                    &cfg,
                    &title,
                    &body,
                    priority,
                    tag,
                    Some(session),
                    use_markdown,
                ) {
                    Ok(()) => {
                        println!(
                            "[SENT] session={session} pane={} tab={tab} app={app} status={} md={}",
                            pane.id, sig.status, use_markdown
                        );
                        seen.insert(key, sig);
                        if is_allowed_app(&app, &cfg.allowed_apps) {
                            if let Ok(mut guard) = last_target.lock() {
                                *guard = Some(PaneTarget {
                                    session: session.clone(),
                                    pane_id: pane.id,
                                    tab_name: tab.to_string(),
                                    app: app.clone(),
                                });
                            }
                        }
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
