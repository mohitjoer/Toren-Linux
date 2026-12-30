use std::fs::{self, File, OpenOptions};
use std::io::{Read, Seek, SeekFrom, Write};
use std::os::unix::fs::MetadataExt;
use std::os::unix::io::AsRawFd;
use std::path::{Path, PathBuf};
use std::sync::Arc;
use std::thread;
use std::time::Duration;

pub const QS_LOG_CAP: u64 = 32 << 20;
/// The logs in ~/.local/state/toren: how big one may get, and what is kept then.
pub const LOG_CAP: u64 = 2 << 20;
const LOG_KEEP: u64 = 512 << 10;
pub const QS_PRUNE_EVERY: Duration = Duration::from_secs(5 * 60);
const QUIT_LOOK: Duration = Duration::from_secs(5);
pub const QS_INSTANCE_LOCK: &str = "instance.lock";

pub fn quickshell_runtime_dir() -> Option<PathBuf> {
    let rt = std::env::var("XDG_RUNTIME_DIR").ok().filter(|s| !s.is_empty())?;
    Some(PathBuf::from(rt).join("quickshell").join("by-id"))
}

pub fn prune_quickshell_runtime() {
    let Some(root) = quickshell_runtime_dir() else {
        return;
    };
    let Ok(entries) = fs::read_dir(&root) else {
        return;
    };
    for e in entries.flatten() {
        if !e.path().is_dir() {
            continue;
        }
        let dir = e.path();
        if instance_alive(&dir.join(QS_INSTANCE_LOCK)) {
            for name in ["log.log", "log.qslog"] {
                cap_file(&dir.join(name));
            }
            continue;
        }
        let _ = fs::remove_dir_all(&dir);
    }
    prune_quickshell_links();
}

pub fn prune_quickshell_links() {
    let Ok(rt) = std::env::var("XDG_RUNTIME_DIR") else {
        return;
    };
    if rt.is_empty() {
        return;
    }
    for index in ["by-pid", "by-path", "by-shell", "vfs"] {
        let dir = PathBuf::from(&rt).join("quickshell").join(index);
        let Ok(entries) = fs::read_dir(&dir) else {
            continue;
        };
        for e in entries.flatten() {
            let path = dir.join(e.file_name());
            if fs::metadata(&path).is_err() {
                let _ = fs::remove_file(&path);
            }
        }
    }
}

pub fn instance_alive(lock: &Path) -> bool {
    let f = OpenOptions::new().read(true).write(true).open(lock);
    let Ok(f) = f else {
        return pid_claims(lock.parent().unwrap_or(lock));
    };
    let fd = f.as_raw_fd();
    unsafe {
        let mut rec: libc::flock = std::mem::zeroed();
        rec.l_type = libc::F_WRLCK as i16;
        rec.l_whence = libc::SEEK_SET as i16;
        rec.l_start = 0;
        rec.l_len = 0;
        if libc::fcntl(fd, libc::F_SETLK, &rec) != 0 {
            return true;
        }
        rec.l_type = libc::F_UNLCK as i16;
        let _ = libc::fcntl(fd, libc::F_SETLK, &rec);
        if libc::flock(fd, libc::LOCK_EX | libc::LOCK_NB) != 0 {
            return true;
        }
        let _ = libc::flock(fd, libc::LOCK_UN);
    }
    pid_claims(lock.parent().unwrap_or(lock))
}

pub fn pid_claims(dir: &Path) -> bool {
    let Ok(rt) = std::env::var("XDG_RUNTIME_DIR") else {
        return false;
    };
    if rt.is_empty() {
        return false;
    }
    let by_pid = PathBuf::from(rt).join("quickshell").join("by-pid");
    let Ok(entries) = fs::read_dir(&by_pid) else {
        return false;
    };
    let want = fs::canonicalize(dir).unwrap_or_else(|_| dir.to_path_buf());
    for e in entries.flatten() {
        let name = e.file_name();
        let Some(pid) = name.to_str().and_then(|s| s.parse::<i32>().ok()) else {
            continue;
        };
        let target = match fs::canonicalize(by_pid.join(&name)) {
            Ok(t) => t,
            Err(_) => continue,
        };
        if target != want {
            continue;
        }
        if unsafe { libc::kill(pid, 0) } == 0 {
            return true;
        }
    }
    false
}

pub fn cap_file(path: &Path) {
    let Ok(st) = fs::metadata(path) else {
        return;
    };
    if st.size() <= QS_LOG_CAP {
        return;
    }
    let _ = File::create(path);
}

/// Keeps the logs of the desktop and its services small: one over the cap is cut
/// to its newest part. It is cut in place, as the programs keep it open; they all
/// append, so what they write next lands after what was kept.
pub fn cap_logs(dir: &Path) {
    let Ok(entries) = fs::read_dir(dir) else {
        return;
    };
    for e in entries.flatten() {
        let path = e.path();
        // file_type does not follow links
        let plain = e.file_type().is_ok_and(|t| t.is_file());
        if plain && path.extension().is_some_and(|x| x == "log") {
            if let Err(err) = keep_log_end(&path) {
                eprintln!("toren-shell: {}: {err}", path.display());
            }
        }
    }
}

fn keep_log_end(path: &Path) -> std::io::Result<()> {
    let size = fs::metadata(path)?.len();
    if size <= LOG_CAP {
        return Ok(());
    }
    let mut end = Vec::new();
    let mut f = File::open(path)?;
    f.seek(SeekFrom::Start(size - LOG_KEEP))?;
    f.read_to_end(&mut end)?;
    // from the first whole line
    let from = end.iter().position(|b| *b == b'\n').map_or(0, |i| i + 1);
    let mut out = OpenOptions::new().append(true).open(path)?;
    out.set_len(0)?;
    out.write_all(b"(older lines were removed to keep this log small)\n")?;
    out.write_all(&end[from..])
}

pub fn runtime_janitor(quit: Arc<std::sync::atomic::AtomicBool>) {
    let logs = crate::paths::state_dir().join("toren");
    prune_quickshell_runtime();
    cap_logs(&logs);
    loop {
        for _ in 0..QS_PRUNE_EVERY.as_secs() / QUIT_LOOK.as_secs() {
            if quit.load(std::sync::atomic::Ordering::SeqCst) {
                return;
            }
            thread::sleep(QUIT_LOOK);
        }
        prune_quickshell_runtime();
        cap_logs(&logs);
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::testutil::{temp_dir, test_lock};
    use std::process::{Command, Stdio};

    fn start_lock_holder(path: &Path) -> std::process::Child {
        let script = r#"
import fcntl, os, sys, time
path = sys.argv[1]
fd = os.open(path, os.O_CREAT | os.O_RDWR, 0o644)
lk = fcntl.fcntl(fd, fcntl.F_GETLK, b'\0'*32)
fcntl.lockf(fd, fcntl.LOCK_EX)
sys.stdout.write("locked\n")
sys.stdout.flush()
time.sleep(60)
"#;
        let mut child = Command::new("/usr/bin/python3")
            .args(["-c", script, path.to_str().unwrap()])
            .stdout(Stdio::piped())
            .spawn()
            .expect("python3 lock holder");
        let mut buf = [0u8; 7];
        child
            .stdout
            .as_mut()
            .unwrap()
            .read_exact(&mut buf)
            .expect("lock holder never took the lock");
        child
    }

    #[test]
    fn a_big_log_keeps_its_newest_lines_and_its_writer() {
        let dir = temp_dir();
        let big = dir.join("torend.log");
        let mut writer = OpenOptions::new().create(true).append(true).open(&big).unwrap();
        for i in 0..300_000 {
            writeln!(writer, "line {i}").unwrap();
        }
        fs::write(dir.join("small.log"), "one\n").unwrap();
        fs::write(dir.join("state.json"), vec![b'x'; LOG_CAP as usize + 1]).unwrap();
        cap_logs(&dir);
        writeln!(writer, "after").unwrap();
        let text = fs::read_to_string(&big).unwrap();
        assert!(text.len() as u64 <= LOG_KEEP + 100, "{}", text.len());
        assert!(text.starts_with("(older lines"));
        assert!(text.lines().nth(1).unwrap().starts_with("line "), "a whole line");
        assert!(text.ends_with("line 299999\nafter\n"));
        assert_eq!(fs::read_to_string(dir.join("small.log")).unwrap(), "one\n");
        assert_eq!(fs::metadata(dir.join("state.json")).unwrap().len(), LOG_CAP + 1);
    }

    #[test]
    fn prune_keeps_an_instance_holding_a_record_lock() {
        let _g = test_lock();
        let rt = temp_dir();
        std::env::set_var("XDG_RUNTIME_DIR", &rt);
        let live = rt.join("quickshell/by-id/live");
        fs::create_dir_all(&live).unwrap();
        let mut holder = start_lock_holder(&live.join(QS_INSTANCE_LOCK));
        fs::write(live.join("ipc.sock"), []).unwrap();
        fs::write(live.join("log.log"), vec![0u8; (QS_LOG_CAP + 1) as usize]).unwrap();
        fs::write(live.join("log.qslog"), b"keep").unwrap();
        prune_quickshell_runtime();
        assert!(live.join("ipc.sock").exists(), "live instance keeps its socket");
        assert_eq!(fs::metadata(live.join("log.log")).unwrap().len(), 0);
        assert_eq!(fs::read(live.join("log.qslog")).unwrap(), b"keep");
        let _ = holder.kill();
        let _ = holder.wait();
    }

    #[test]
    fn prune_removes_an_instance_nobody_holds() {
        let _g = test_lock();
        let rt = temp_dir();
        std::env::set_var("XDG_RUNTIME_DIR", &rt);
        let dead = rt.join("quickshell/by-id/dead");
        fs::create_dir_all(&dead).unwrap();
        fs::write(dead.join(QS_INSTANCE_LOCK), []).unwrap();
        fs::write(dead.join("log.log"), b"x").unwrap();
        prune_quickshell_runtime();
        assert!(!dead.exists(), "a dead instance dir must be removed");
    }

    #[test]
    fn prune_keeps_a_starting_instance_a_live_pid_claims() {
        let _g = test_lock();
        let rt = temp_dir();
        std::env::set_var("XDG_RUNTIME_DIR", &rt);
        let starting = rt.join("quickshell/by-id/starting");
        let by_pid = rt.join("quickshell/by-pid");
        fs::create_dir_all(&starting).unwrap();
        fs::create_dir_all(&by_pid).unwrap();
        std::os::unix::fs::symlink(&starting, by_pid.join(std::process::id().to_string())).unwrap();
        prune_quickshell_runtime();
        assert!(starting.exists());
    }

    #[test]
    fn prune_clears_dangling_index_links() {
        let _g = test_lock();
        let rt = temp_dir();
        std::env::set_var("XDG_RUNTIME_DIR", &rt);
        let root = rt.join("quickshell/by-id");
        fs::create_dir_all(&root).unwrap();
        let live = root.join("live");
        fs::create_dir_all(&live).unwrap();
        let mut holder = start_lock_holder(&live.join(QS_INSTANCE_LOCK));
        let by_pid = rt.join("quickshell/by-pid");
        fs::create_dir_all(&by_pid).unwrap();
        let stale = by_pid.join("4242");
        std::os::unix::fs::symlink(root.join("gone"), &stale).unwrap();
        let kept = by_pid.join("4243");
        std::os::unix::fs::symlink(&live, &kept).unwrap();
        prune_quickshell_runtime();
        assert!(fs::symlink_metadata(&stale).is_err());
        assert!(fs::symlink_metadata(&kept).is_ok());
        let _ = holder.kill();
        let _ = holder.wait();
    }
}
