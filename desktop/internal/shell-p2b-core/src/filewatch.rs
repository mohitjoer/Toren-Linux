//! Waits for a file to be written instead of looking at it twice a second.

use std::ffi::CString;
use std::fs::{self, File};
use std::os::unix::ffi::OsStrExt;
use std::os::unix::io::{AsRawFd, FromRawFd};
use std::path::{Path, PathBuf};
use std::thread;
use std::time::Duration;

/// How long to wait where the folder cannot be watched.
const LOOK_AGAIN: Duration = Duration::from_millis(500);
/// One save is several events: a temporary file, its close and the rename.
const SETTLE: Duration = Duration::from_millis(20);
const LONGEST_MS: libc::c_int = 5000;

/// Watches the folder of a file. Make it before looking at the file: a write
/// after that look ends `wait` at once.
pub(crate) struct FileWatch {
    notify: Option<File>,
}

impl FileWatch {
    pub(crate) fn new(path: &Path) -> Self {
        Self {
            notify: notify_on(path),
        }
    }

    /// Returns after a write in the folder, or after a few seconds.
    pub(crate) fn wait(self) {
        let Some(notify) = &self.notify else {
            thread::sleep(LOOK_AGAIN);
            return;
        };
        let mut poll = libc::pollfd {
            fd: notify.as_raw_fd(),
            events: libc::POLLIN,
            revents: 0,
        };
        let got = unsafe { libc::poll(&mut poll, 1, LONGEST_MS) };
        if got < 0 {
            thread::sleep(LOOK_AGAIN);
        } else if got > 0 {
            thread::sleep(SETTLE);
        }
    }
}

fn notify_on(path: &Path) -> Option<File> {
    let fd = unsafe { libc::inotify_init1(libc::IN_CLOEXEC | libc::IN_NONBLOCK) };
    if fd < 0 {
        return None;
    }
    let notify = unsafe { File::from_raw_fd(fd) };
    let mut dirs: Vec<PathBuf> = vec![path.parent()?.to_path_buf()];
    // The file may be a link into another folder.
    if let Some(dir) = fs::canonicalize(path).ok().as_deref().and_then(Path::parent) {
        dirs.push(dir.to_path_buf());
    }
    for dir in dirs {
        let dir = CString::new(dir.as_os_str().as_bytes()).ok()?;
        let mask = libc::IN_CLOSE_WRITE | libc::IN_MOVED_TO | libc::IN_CREATE;
        if unsafe { libc::inotify_add_watch(notify.as_raw_fd(), dir.as_ptr(), mask) } < 0 {
            return None;
        }
    }
    Some(notify)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::testutil::temp_dir;
    use std::time::Instant;

    #[test]
    fn a_write_ends_the_wait() {
        let real = temp_dir().join("real.json");
        let link = temp_dir().join("link.json");
        fs::write(&real, "{}").unwrap();
        std::os::unix::fs::symlink(&real, &link).unwrap();
        for path in [&real, &link] {
            let watch = FileWatch::new(path);
            assert!(watch.notify.is_some());
            fs::write(&real, "[]").unwrap();
            let start = Instant::now();
            watch.wait();
            assert!(start.elapsed() < Duration::from_secs(3), "{}", path.display());
        }
    }
}
