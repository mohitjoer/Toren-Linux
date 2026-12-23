//! The look of `toren update`: on a terminal, one live line per step with the
//! output of every program in a log; otherwise plain `==> Step` lines.

use std::env;
use std::fs::{self, File};
use std::io::{self, Read, Write};
use std::os::fd::{AsRawFd, FromRawFd};
use std::path::Path;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};
use std::thread::JoinHandle;
use std::time::{Duration, Instant};

use crate::helpers::home_dir;

pub const UI_RESET: &str = "\x1b[0m";
pub const UI_BOLD: &str = "\x1b[1m";
pub const UI_DIM: &str = "\x1b[2m";
pub const UI_RED: &str = "\x1b[31m";
pub const UI_GREEN: &str = "\x1b[32m";
pub const UI_YELLOW: &str = "\x1b[33m";
pub const UI_CYAN: &str = "\x1b[36m";

const TITLE_WIDTH: usize = 24;
const SPINNER: [&str; 10] = ["⠋", "⠙", "⠹", "⠸", "⠼", "⠴", "⠦", "⠧", "⠇", "⠏"];
/// Log lines shown under a step that failed.
const FAILURE_LINES: usize = 12;

/// What the running step wants shown when it ends (see `tell` and `summarize`).
struct Report {
    active: bool,
    summary: String,
    notes: Vec<String>,
}

static REPORT: Mutex<Report> = Mutex::new(Report {
    active: false,
    summary: String::new(),
    notes: Vec::new(),
});

fn report() -> std::sync::MutexGuard<'static, Report> {
    REPORT.lock().unwrap_or_else(|e| e.into_inner())
}

/// Print a line the user should see. While a step's output goes to the log, it
/// is also kept and shown under the step.
pub fn tell(line: &str) {
    println!("{line}");
    let mut r = report();
    if r.active {
        r.notes.push(line.trim().to_string());
    }
}

/// The few words shown beside the running step once it is done.
pub fn summarize(text: &str) {
    let mut r = report();
    if r.active {
        r.summary = text.to_string();
    }
}

/// Stdout and stderr, pointed at the log while a step runs. Children inherit
/// that. A file and not a pipe: a program the refresh leaves running keeps a
/// valid stdout after this process exits.
struct Capture {
    log_start: u64,
    saved_out: File,
    saved_err: File,
    stop: Arc<AtomicBool>,
    painter: Option<JoinHandle<()>>,
}

pub struct UpdateUi {
    pub fancy: bool,
    total: usize,
    done: usize,
    failed: usize,
    title: String,
    started: Instant,
    step_start: Instant,
    capture: Option<Capture>,
}

fn is_terminal_stdout() -> bool {
    unsafe { libc::isatty(libc::STDOUT_FILENO) == 1 }
}

pub fn update_log_path() -> String {
    let mut base = env::var("XDG_CACHE_HOME").unwrap_or_default();
    if base.is_empty() {
        base = Path::new(&home_dir())
            .join(".cache")
            .to_string_lossy()
            .into();
    }
    Path::new(&base)
        .join("toren/update.log")
        .to_string_lossy()
        .into()
}

/// Start the log afresh. The old one is unlinked, not written through: it may be
/// root's from a `sudo toren update`, or a link someone else put there.
fn create_log(path: &str) -> io::Result<()> {
    if let Some(parent) = Path::new(path).parent() {
        fs::create_dir_all(parent)?;
    }
    match fs::remove_file(path) {
        Err(e) if e.kind() != io::ErrorKind::NotFound => return Err(e),
        _ => {}
    }
    let mut f = fs::OpenOptions::new()
        .write(true)
        .create_new(true)
        .open(path)?;
    writeln!(f, "toren update, {}", rfc1123())
}

fn dup_cloexec(fd: i32) -> io::Result<File> {
    let new = unsafe { libc::fcntl(fd, libc::F_DUPFD_CLOEXEC, 3) };
    if new < 0 {
        return Err(io::Error::last_os_error());
    }
    Ok(unsafe { File::from_raw_fd(new) })
}

fn redirect(to: &File, fd: i32) -> io::Result<()> {
    if unsafe { libc::dup2(to.as_raw_fd(), fd) } < 0 {
        return Err(io::Error::last_os_error());
    }
    Ok(())
}

fn terminal_width(tty: &File) -> usize {
    let mut size: libc::winsize = unsafe { std::mem::zeroed() };
    let ok = unsafe { libc::ioctl(tty.as_raw_fd(), libc::TIOCGWINSZ, &mut size) } == 0;
    if ok && size.ws_col > 0 {
        size.ws_col as usize
    } else {
        80
    }
}

/// One line of program output as plain text: what a terminal would be left
/// showing after carriage returns, without escape sequences.
pub fn plain_line(raw: &str) -> String {
    let raw = raw.trim_end_matches(['\r', '\n']);
    let raw = raw.rsplit('\r').next().unwrap_or("");
    let mut out = String::new();
    let mut chars = raw.chars().peekable();
    while let Some(c) = chars.next() {
        if c == '\x1b' {
            if chars.peek() == Some(&'[') {
                chars.next();
                for c in chars.by_ref() {
                    if ('@'..='~').contains(&c) {
                        break;
                    }
                }
            } else {
                chars.next();
            }
        } else if c == '\t' {
            out.push(' ');
        } else if !c.is_control() {
            out.push(c);
        }
    }
    out.trim().to_string()
}

pub fn clip(text: &str, width: usize) -> String {
    if text.chars().count() <= width {
        return text.to_string();
    }
    if width == 0 {
        return String::new();
    }
    let mut out: String = text.chars().take(width - 1).collect();
    out.push('…');
    out
}

/// The line of a running step, never wider than the terminal: a wrapped line
/// could not be redrawn in place.
pub fn live_line(
    spinner: &str,
    title: &str,
    took: &str,
    step: usize,
    total: usize,
    activity: &str,
    width: usize,
) -> String {
    let title = clip(title, TITLE_WIDTH);
    let count = format!("{step}/{total}");
    // The bar is the first thing to go when there is little room.
    let bar = if width >= 100 {
        format!("{} ", progress_bar(step - 1, total, 10))
    } else {
        String::new()
    };
    // "  s " title "  " time "  " bar count "  "
    let fixed = 4 + TITLE_WIDTH + 2 + 6 + 2 + if bar.is_empty() { 0 } else { 11 } + count.len() + 2;
    if width <= fixed {
        let text = clip(&format!("{title} {count}"), width.saturating_sub(5));
        return format!("  {UI_CYAN}{spinner}{UI_RESET} {UI_BOLD}{text}{UI_RESET}");
    }
    let activity = clip(activity, width - fixed - 1);
    format!(
        "  {UI_CYAN}{spinner}{UI_RESET} {UI_BOLD}{title:<TITLE_WIDTH$}{UI_RESET}  {UI_DIM}{took:>6}{UI_RESET}  {bar}{UI_DIM}{count}  {activity}{UI_RESET}"
    )
}

fn paint(
    mut tty: File,
    mut log: File,
    stop: Arc<AtomicBool>,
    title: String,
    step: usize,
    total: usize,
) {
    let started = Instant::now();
    let mut partial: Vec<u8> = Vec::new();
    let mut activity = String::new();
    let mut frame = 0;
    while !stop.load(Ordering::Relaxed) {
        let mut buf = [0u8; 16384];
        while let Ok(n) = log.read(&mut buf) {
            if n == 0 {
                break;
            }
            partial.extend_from_slice(&buf[..n]);
            while let Some(end) = partial.iter().position(|b| *b == b'\n') {
                let line: Vec<u8> = partial.drain(..=end).collect();
                let line = plain_line(&String::from_utf8_lossy(&line));
                if !line.is_empty() {
                    activity = line;
                }
            }
        }
        let line = live_line(
            SPINNER[frame % SPINNER.len()],
            &title,
            &elapsed(started.elapsed()),
            step,
            total,
            &activity,
            terminal_width(&tty),
        );
        let _ = write!(tty, "\r{line}\x1b[K");
        frame += 1;
        std::thread::sleep(Duration::from_millis(100));
    }
    let _ = write!(tty, "\r\x1b[K");
}

impl Capture {
    fn start(title: &str, step: usize, total: usize) -> io::Result<Self> {
        let path = update_log_path();
        let log = fs::OpenOptions::new().append(true).open(&path)?;
        let log_start = log.metadata()?.len();
        let mut reader = File::open(&path)?;
        io::Seek::seek(&mut reader, io::SeekFrom::Start(log_start))?;
        let _ = io::stdout().flush();
        let saved_out = dup_cloexec(libc::STDOUT_FILENO)?;
        let saved_err = dup_cloexec(libc::STDERR_FILENO)?;
        let tty = saved_out.try_clone()?;
        redirect(&log, libc::STDOUT_FILENO)?;
        if let Err(e) = redirect(&log, libc::STDERR_FILENO) {
            let _ = redirect(&saved_out, libc::STDOUT_FILENO);
            return Err(e);
        }
        let stop = Arc::new(AtomicBool::new(false));
        let (flag, title) = (stop.clone(), title.to_string());
        let painter = std::thread::spawn(move || paint(tty, reader, flag, title, step, total));
        Ok(Self {
            log_start,
            saved_out,
            saved_err,
            stop,
            painter: Some(painter),
        })
    }

    /// What the step logged, as plain lines.
    fn logged(&self) -> Vec<String> {
        let Ok(data) = fs::read(update_log_path()) else {
            return Vec::new();
        };
        let from = (self.log_start as usize).min(data.len());
        let text = String::from_utf8_lossy(&data[from..]);
        text.lines()
            .map(plain_line)
            .filter(|l| !l.is_empty())
            .collect()
    }
}

impl Drop for Capture {
    fn drop(&mut self) {
        self.stop.store(true, Ordering::Relaxed);
        if let Some(painter) = self.painter.take() {
            let _ = painter.join();
        }
        let _ = io::stdout().flush();
        let _ = redirect(&self.saved_out, libc::STDOUT_FILENO);
        let _ = redirect(&self.saved_err, libc::STDERR_FILENO);
    }
}

impl UpdateUi {
    pub fn new(total: usize, what: &str) -> Self {
        let mut fancy = is_terminal_stdout()
            && env::var("TERM").ok().as_deref() != Some("dumb")
            && env::var("TOREN_UPDATE_PLAIN")
                .ok()
                .filter(|s| !s.is_empty())
                .is_none();
        if fancy {
            if let Err(err) = create_log(&update_log_path()) {
                eprintln!("toren update: no log ({err}); showing everything here");
                fancy = false;
            }
        }
        if fancy {
            println!();
            println!("  {UI_CYAN}{UI_BOLD}◆{UI_RESET} {UI_BOLD}Toren Update{UI_RESET}  {UI_DIM}{what}{UI_RESET}");
            println!();
        }
        Self {
            fancy,
            total: total.max(1),
            done: 0,
            failed: 0,
            title: String::new(),
            started: Instant::now(),
            step_start: Instant::now(),
            capture: None,
        }
    }

    pub fn begin(&mut self, title: &str) {
        if !self.fancy {
            println!("==> {title}...");
            return;
        }
        self.title = title.to_string();
        self.step_start = Instant::now();
        *report() = Report {
            active: true,
            summary: String::new(),
            notes: Vec::new(),
        };
        if let Ok(mut f) = fs::OpenOptions::new().append(true).open(update_log_path()) {
            let _ = writeln!(f, "\n==> {title}");
        }
        let step = (self.done + 1).min(self.total);
        match Capture::start(title, step, self.total) {
            Ok(c) => self.capture = Some(c),
            Err(_) => println!("  {UI_CYAN}▸{UI_RESET} {UI_BOLD}{title}{UI_RESET}"),
        }
    }

    pub fn end(&mut self, err: Option<&str>, note: &str) {
        if !self.fancy {
            if let Some(err) = err {
                eprintln!("toren update: {err}");
            }
            return;
        }
        self.done += 1;
        let _ = io::stdout().flush();
        let logged = self
            .capture
            .as_ref()
            .map(Capture::logged)
            .unwrap_or_default();
        self.capture = None;
        let (summary, notes) = {
            let mut r = report();
            r.active = false;
            (std::mem::take(&mut r.summary), std::mem::take(&mut r.notes))
        };
        let summary = match (err, note) {
            (Some(_), _) => "",
            (None, "") => summary.as_str(),
            (None, note) => note,
        };
        let took = elapsed(self.step_start.elapsed());
        let mark = if err.is_some() {
            format!("{UI_RED}✗{UI_RESET}")
        } else {
            format!("{UI_GREEN}✓{UI_RESET}")
        };
        println!(
            "  {mark} {:<TITLE_WIDTH$}  {UI_DIM}{took:>6}  {summary}{UI_RESET}",
            self.title
        );
        for line in notes {
            println!("      {UI_DIM}{line}{UI_RESET}");
        }
        for line in &logged {
            if let Some(warning) = line.strip_prefix("apply-repo: warning: ") {
                println!("      {UI_YELLOW}! {warning}{UI_RESET}");
            }
        }
        if let Some(err) = err {
            self.failed += 1;
            println!("      {UI_RED}{err}{UI_RESET}");
            for line in &logged[logged.len().saturating_sub(FAILURE_LINES)..] {
                println!("      {UI_DIM}│ {line}{UI_RESET}");
            }
        }
        self.title.clear();
    }

    pub fn skip(&mut self, title: &str, why: &str) {
        if !self.fancy {
            println!("==> {title}: skipped ({why})");
            return;
        }
        self.done += 1;
        println!(
            "  {UI_DIM}– {title:<TITLE_WIDTH$}  {:>6}  {why}{UI_RESET}",
            "–"
        );
    }

    /// A detail for the log; printed when there is none.
    pub fn detail(&self, line: &str) {
        if !self.fancy {
            println!("{line}");
        } else if let Ok(mut f) = fs::OpenOptions::new().append(true).open(update_log_path()) {
            let _ = writeln!(f, "{line}");
        }
    }

    pub fn finish(&mut self, ok: bool, headline: &str) {
        if !self.fancy {
            return;
        }
        let took = elapsed(self.started.elapsed());
        println!();
        if ok && self.failed > 0 {
            let steps = if self.failed > 1 { "steps" } else { "step" };
            println!(
                "  {UI_YELLOW}{UI_BOLD}!  {headline}, but {} {steps} had a problem (above){UI_RESET}  {UI_DIM}{took}{UI_RESET}",
                self.failed
            );
        } else if ok {
            println!("  {UI_GREEN}{UI_BOLD}✓ {headline}{UI_RESET}  {UI_DIM}{took}{UI_RESET}");
        } else {
            println!("  {UI_RED}{UI_BOLD}✗ {headline}{UI_RESET}  {UI_DIM}{took}{UI_RESET}");
        }
        let mut display = update_log_path();
        let home = home_dir();
        if !home.is_empty() && display.starts_with(&format!("{home}/")) {
            display = format!("~{}", display.trim_start_matches(&home));
        }
        println!("    {UI_DIM}Full log: {display}{UI_RESET}");
        println!();
        let _ = io::stdout().flush();
    }
}

fn progress_bar(done: usize, total: usize, width: usize) -> String {
    let total = total.max(1);
    let filled = ((done.min(total) * width) + total / 2) / total;
    let empty = width.saturating_sub(filled);
    format!(
        "{UI_CYAN}{}{UI_RESET}{UI_DIM}{}{UI_RESET}",
        "━".repeat(filled),
        "─".repeat(empty)
    )
}

fn elapsed(d: Duration) -> String {
    if d.as_secs() < 60 {
        format!("{}s", (d.as_secs_f64() + 0.5) as u64)
    } else {
        format!("{}m{:02}s", d.as_secs() / 60, d.as_secs() % 60)
    }
}

fn rfc1123() -> String {
    let secs = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map(|d| d.as_secs())
        .unwrap_or(0) as libc::time_t;
    let mut tm: libc::tm = unsafe { std::mem::zeroed() };
    unsafe { libc::gmtime_r(&secs, &mut tm) };
    format!(
        "{:04}-{:02}-{:02} {:02}:{:02}:{:02} GMT",
        tm.tm_year + 1900,
        tm.tm_mon + 1,
        tm.tm_mday,
        tm.tm_hour,
        tm.tm_min,
        tm.tm_sec
    )
}

#[cfg(test)]
mod tests {
    use super::*;

    fn visible(s: &str) -> usize {
        plain_line(&format!("x{s}x")).chars().count() - 2
    }

    #[test]
    fn plain_line_drops_escapes_and_overwritten_text() {
        assert_eq!(
            plain_line("\x1b[1m\x1b[32m   Compiling\x1b[0m regex v1\n"),
            "Compiling regex v1"
        );
        assert_eq!(plain_line("a.xbps: 3%\ra.xbps: 96%\r\n"), "a.xbps: 96%");
        assert_eq!(plain_line("\r\n"), "");
    }

    #[test]
    fn live_line_fits_the_terminal() {
        let long = "x".repeat(300);
        for width in [10, 20, 40, 41, 42, 43, 44, 60, 80, 99, 100, 200] {
            let line = live_line("⠋", "Toren (dev-unstable)", "12m34s", 3, 7, &long, width);
            assert!(visible(&line) < width, "{width}: {}", visible(&line));
        }
    }

    #[test]
    fn a_new_log_replaces_a_link_without_writing_through_it() {
        let dir = env::temp_dir().join(format!("toren-update-log-{}", std::process::id()));
        fs::create_dir_all(&dir).unwrap();
        let (target, log) = (dir.join("target"), dir.join("update.log"));
        fs::write(&target, "untouched").unwrap();
        std::os::unix::fs::symlink(&target, &log).unwrap();
        create_log(log.to_str().unwrap()).unwrap();
        assert_eq!(fs::read_to_string(&target).unwrap(), "untouched");
        assert!(fs::read_to_string(&log)
            .unwrap()
            .starts_with("toren update, "));
        fs::remove_dir_all(&dir).unwrap();
    }
}
