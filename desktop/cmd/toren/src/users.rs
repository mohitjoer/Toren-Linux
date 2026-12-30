//! `toren user`: the people who can sign in to this computer.
//!
//! The shadow tools do the changes; this names the few that matter, with the
//! groups Toren's desktop needs and the login screen's picture. Passwords are
//! read from standard input, never from the command line.

use std::env;
use std::fs;
use std::io::{BufRead, IsTerminal, Read, Write};
use std::os::unix::fs::{OpenOptionsExt, PermissionsExt};
use std::path::Path;
use std::process::{Command, Stdio};

use crate::greeter::{greeter_accounts, greeter_face};
use crate::helpers::{look_path, write_file, EXIT_FAIL, EXIT_OK, EXIT_USAGE};
use crate::sys::{euid, uid};

pub const USER_USAGE: &str = r#"Usage: toren user [list] [--json]
       toren user add NAME [--full-name TEXT] [--admin]
       toren user password NAME
       toren user full-name NAME TEXT
       toren user admin NAME on|off
       toren user picture NAME FILE | --remove
       toren user remove NAME [--delete-files]

The people who can sign in to this computer. An administrator can install
software and change the system. `remove` keeps the person's files unless
--delete-files is given.

`add` and `password` read the new password from standard input when it is not a
terminal. Changing your own password asks for the current one first and needs no
root; the rest, except list, need root (sudo).

"#;

const PICTURES: &str = "/var/lib/AccountsService/icons";
/// What the desktop needs: the seat, graphics, sound, disks and the network.
/// Nobody is put in `input` (any program of theirs could read every key typed)
/// or `docker` (root without a password; `toren enable docker` adds it).
const GROUPS: &[&str] = &[
    "_seatd",
    "video",
    "audio",
    "storage",
    "network",
    "bluetooth",
    "toren-hw",
];
const ADMIN_GROUPS: &[&str] = &["wheel"];
/// Taken away with the administrator's rights, whoever gave them.
const POWERFUL_GROUPS: &[&str] = &["wheel", "input", "docker"];
const PICTURE_SIDE: u32 = 512;

fn valid_name(name: &str) -> Result<(), String> {
    let mut b = name.bytes();
    let ok = name.len() <= 31
        && b.next()
            .is_some_and(|c| c.is_ascii_lowercase() || c == b'_')
        && b.all(|c| c.is_ascii_lowercase() || c.is_ascii_digit() || c == b'_' || c == b'-');
    if ok {
        Ok(())
    } else {
        Err("a user name is small letters, digits, - and _, starts with a letter, and has at most 31".into())
    }
}

fn valid_full_name(text: &str) -> Result<(), String> {
    if text.len() <= 100
        && !text
            .chars()
            .any(|c| c.is_control() || matches!(c, ':' | ',' | '='))
    {
        Ok(())
    } else {
        Err("a full name cannot contain : , or = and has at most 100 letters".into())
    }
}

fn valid_password(text: &str) -> Result<(), String> {
    if text.chars().count() < 6 {
        Err("a password needs at least 6 characters".into())
    } else if text.chars().any(char::is_control) {
        Err("the password contains a character that cannot be typed".into())
    } else {
        Ok(())
    }
}

/// An account this command may touch: one a person signs in with, never a
/// system one.
fn existing(name: &str) -> Result<i32, String> {
    greeter_accounts()?
        .into_iter()
        .find(|a| a.name == name)
        .map(|a| a.uid)
        .ok_or_else(|| format!("there is no user {name:?}"))
}

fn members(group_file: &str, group: &str) -> Vec<String> {
    group_file
        .lines()
        .filter_map(|l| {
            let f: Vec<&str> = l.split(':').collect();
            (f.len() >= 4 && f[0] == group).then(|| {
                f[3].split(',')
                    .filter(|m| !m.is_empty())
                    .map(String::from)
                    .collect()
            })
        })
        .next()
        .unwrap_or_default()
}

fn group_file() -> String {
    fs::read_to_string("/etc/group").unwrap_or_default()
}

fn admins() -> Result<Vec<String>, String> {
    let wheel = members(&group_file(), "wheel");
    Ok(greeter_accounts()?
        .into_iter()
        .map(|a| a.name)
        .filter(|n| wheel.contains(n))
        .collect())
}

/// Who asked: under sudo or pkexec that is not root.
fn caller() -> u32 {
    for key in ["PKEXEC_UID", "SUDO_UID"] {
        if euid() == 0 {
            if let Some(id) = env::var(key).ok().and_then(|v| v.parse().ok()) {
                return id;
            }
        }
    }
    uid()
}

fn run(prog: &str, args: &[&str], input: Option<&str>) -> Result<(), String> {
    let mut child = Command::new(prog)
        .args(args)
        .env("LC_ALL", "C")
        .stdin(if input.is_some() {
            Stdio::piped()
        } else {
            Stdio::null()
        })
        .stdout(Stdio::null())
        .stderr(Stdio::piped())
        .spawn()
        .map_err(|e| format!("{prog}: {e}"))?;
    if let (Some(text), Some(mut pipe)) = (input, child.stdin.take()) {
        // a tool that already refused has closed its end; its message says why
        let _ = pipe.write_all(text.as_bytes());
    }
    let out = child
        .wait_with_output()
        .map_err(|e| format!("{prog}: {e}"))?;
    if out.status.success() {
        return Ok(());
    }
    let said = String::from_utf8_lossy(&out.stderr);
    let last = said
        .lines()
        .map(str::trim)
        .rfind(|l| !l.is_empty())
        .unwrap_or("failed");
    Err(format!("{prog}: {last}"))
}

fn lines_from_stdin(count: usize) -> Result<Vec<String>, String> {
    let mut lines = Vec::new();
    for line in std::io::stdin().lock().take(8192).lines().take(count) {
        lines.push(line.map_err(|e| e.to_string())?);
    }
    if lines.len() == count {
        Ok(lines)
    } else {
        Err("no password was given on standard input".into())
    }
}

fn set_password(name: &str, password: &str) -> Result<(), String> {
    valid_password(password)?;
    run("chpasswd", &[], Some(&format!("{name}:{password}\n")))
}

fn password(name: &str) -> Result<String, String> {
    let id = existing(name)?;
    if std::io::stdin().is_terminal() {
        let ok = Command::new("passwd")
            .arg(name)
            .status()
            .map_err(|e| format!("passwd: {e}"))?
            .success();
        return if ok {
            Ok(format!("{name} has a new password"))
        } else {
            Err("the password was not changed".into())
        };
    }
    if euid() == 0 {
        set_password(name, &lines_from_stdin(1)?[0])?;
    } else if id as u32 == uid() {
        // current, then new; passwd itself checks the current one
        let given = lines_from_stdin(2)?;
        valid_password(&given[1])?;
        if given[0] == given[1] {
            return Err("the new password is the same as the current one".into());
        }
        run("passwd", &[], Some(&format!("{}\n{}\n{}\n", given[0], given[1], given[1]))).map_err(|e| {
            if e.contains("unchanged") || e.contains("manipulation") {
                "the password was not changed: the current password is wrong, or the new one is too simple".to_string()
            } else {
                e
            }
        })?;
    } else {
        return Err("another person's password needs root (sudo)".into());
    }
    Ok(format!("{name} has a new password"))
}

fn add(name: &str, full_name: &str, admin: bool) -> Result<String, String> {
    valid_name(name)?;
    valid_full_name(full_name)?;
    let taken = |file: &str| {
        fs::read_to_string(file)
            .unwrap_or_default()
            .lines()
            .any(|l| l.split(':').next() == Some(name))
    };
    if taken("/etc/passwd") || taken("/etc/group") {
        return Err(format!("the name {name:?} is already in use"));
    }
    // Kept files of an earlier person must not silently go to a new one.
    let home = format!("/home/{name}");
    if fs::symlink_metadata(&home).is_ok() {
        return Err(format!("{home} already exists, from someone who was here before; move it away or pick another name"));
    }
    let secret = if std::io::stdin().is_terminal() {
        None
    } else {
        Some(lines_from_stdin(1)?.remove(0))
    };
    if let Some(s) = &secret {
        valid_password(s)?;
    }
    let have = group_file();
    let exists = |g: &&&str| have.lines().any(|l| l.split(':').next() == Some(**g));
    let groups: Vec<&str> = GROUPS
        .iter()
        .chain(if admin { ADMIN_GROUPS } else { &[] })
        .filter(exists)
        .copied()
        .collect();
    let shell = if Path::new("/bin/zsh").exists() {
        "/bin/zsh"
    } else {
        "/bin/bash"
    };
    run(
        "useradd",
        &[
            "-m",
            "-U",
            "-s",
            shell,
            "-c",
            full_name,
            "-G",
            &groups.join(","),
            name,
        ],
        None,
    )?;
    let done = match &secret {
        Some(s) => set_password(name, s),
        None => Command::new("passwd")
            .arg(name)
            .status()
            .map_err(|e| e.to_string())
            .and_then(|s| {
                if s.success() {
                    Ok(())
                } else {
                    Err("no password was set".into())
                }
            }),
    };
    if let Err(e) = done {
        // made a moment ago by this command, so there is nothing in it to lose
        let _ = run("userdel", &["-r", name], None);
        return Err(e);
    }
    if let Err(e) = run("su", &["-", name, "-c", "toren materialize"], None) {
        eprintln!("toren user: {name} was added, but Toren's settings could not be copied for them; `toren materialize`, run as {name}, does it ({e})");
    }
    Ok(format!("{name} can sign in now"))
}

fn set_admin(name: &str, on: bool) -> Result<String, String> {
    existing(name)?;
    let have = group_file();
    if on {
        let groups: Vec<&str> = ADMIN_GROUPS
            .iter()
            .filter(|g| have.lines().any(|l| l.split(':').next() == Some(**g)))
            .copied()
            .collect();
        run("usermod", &["-aG", &groups.join(","), name], None)?;
        return Ok(format!("{name} is an administrator from the next sign-in"));
    }
    if admins()? == [name.to_string()] {
        return Err(format!(
            "{name} is the only administrator; make someone else one first"
        ));
    }
    for g in POWERFUL_GROUPS {
        if members(&have, g).iter().any(|m| m == name) {
            run("gpasswd", &["-d", name, g], None)?;
        }
    }
    Ok(format!(
        "{name} is no longer an administrator from the next sign-in"
    ))
}

fn signed_in(id: i32) -> bool {
    Path::new(&format!("/run/user/{id}")).exists()
}

fn remove(name: &str, delete_files: bool) -> Result<String, String> {
    let id = existing(name)?;
    if id as u32 == caller() {
        return Err("you cannot remove yourself".into());
    }
    if admins()? == [name.to_string()] {
        return Err(format!(
            "{name} is the only administrator; make someone else one first"
        ));
    }
    if signed_in(id) {
        return Err(format!("{name} is signed in; they have to sign out first"));
    }
    let args = ["-r", name];
    run(
        "userdel",
        if delete_files { &args } else { &args[1..] },
        None,
    )?;
    let _ = fs::remove_file(Path::new(PICTURES).join(name));
    if !delete_files {
        // The next account made may get this one's number, and with it these files.
        let _ = run("chown", &["-R", "-h", "root:root", &format!("/home/{name}")], None);
        let _ = run("chmod", &["0700", &format!("/home/{name}")], None);
    }
    Ok(if delete_files {
        format!("{name} and their files are gone")
    } else {
        format!("{name} is removed; their files are still in /home/{name}, for administrators only")
    })
}

/// Any picture as a square PNG, made as the person who chose it: a decoder is
/// the last thing to run as root on a file from anywhere.
fn crop_picture(file: &str) -> Result<String, String> {
    if !Path::new(file).is_file() {
        return Err(format!("{file} is not a file"));
    }
    let magick = look_path("magick")
        .or_else(|| look_path("convert"))
        .ok_or("ImageMagick is not installed")?;
    let dir = env::var("XDG_RUNTIME_DIR")
        .unwrap_or_else(|_| env::temp_dir().to_string_lossy().into_owned());
    let out = format!("{dir}/toren-picture.png");
    let input = fs::canonicalize(file).map_err(|e| e.to_string())?;
    let size = format!("{PICTURE_SIDE}x{PICTURE_SIDE}");
    run(
        &magick.to_string_lossy(),
        &[
            &format!("{}[0]", input.display()),
            "-auto-orient",
            "-thumbnail",
            &format!("{size}^"),
            "-gravity",
            "center",
            "-extent",
            &size,
            "-strip",
            &format!("png:{out}"),
        ],
        None,
    )
    .map_err(|_| "that file is not a picture Toren can read".to_string())?;
    Ok(out)
}

fn set_picture(name: &str, file: &str) -> Result<String, String> {
    existing(name)?;
    let place = Path::new(PICTURES).join(name);
    if file == "--remove" {
        return match fs::remove_file(&place) {
            Err(e) if e.kind() != std::io::ErrorKind::NotFound => Err(e.to_string()),
            _ => Ok(format!("{name} has no picture now")),
        };
    }
    let mut body = Vec::new();
    fs::OpenOptions::new()
        .read(true)
        .custom_flags(libc::O_NOFOLLOW | libc::O_NONBLOCK)
        .open(file)
        .and_then(|f| f.take(4 << 20).read_to_end(&mut body))
        .map_err(|e| format!("{file}: {e}"))?;
    let not_square = || {
        format!("{file} is not a square PNG of at most {PICTURE_SIDE} pixels; `toren user crop-picture FILE` makes one")
    };
    let head = png::Decoder::new(std::io::Cursor::new(&body))
        .read_info()
        .map_err(|_| not_square())?;
    let (w, h) = (head.info().width, head.info().height);
    if w != h || w > PICTURE_SIDE {
        return Err(not_square());
    }
    fs::create_dir_all(PICTURES).map_err(|e| e.to_string())?;
    for dir in [PICTURES, "/var/lib/AccountsService"] {
        let _ = fs::set_permissions(dir, fs::Permissions::from_mode(0o755));
    }
    write_file(&place, &body, 0o644).map_err(|e| e.to_string())?;
    Ok(format!("{name} has a new picture"))
}

fn list(json: bool) -> Result<(), String> {
    let wheel = members(&group_file(), "wheel");
    let rows: Vec<_> = greeter_accounts()?
        .into_iter()
        .map(|a| {
            serde_json::json!({
                "name": a.name, "full_name": if a.label == a.name { "" } else { &a.label },
                "admin": wheel.contains(&a.name), "current": a.uid as u32 == caller(),
                "signed_in": signed_in(a.uid), "picture": greeter_face(&a.name),
            })
        })
        .collect();
    if json {
        println!("{}", serde_json::Value::Array(rows));
        return Ok(());
    }
    for r in rows {
        println!(
            "{:<16} {:<14} {}{}",
            r["name"].as_str().unwrap_or(""),
            if r["admin"] == true {
                "administrator"
            } else {
                "standard"
            },
            r["full_name"].as_str().unwrap_or(""),
            if r["current"] == true { " (you)" } else { "" }
        );
    }
    Ok(())
}

pub fn toren_user(args: &[String]) -> i32 {
    let a: Vec<&str> = args.iter().map(String::as_str).collect();
    let needs_root = |r: &dyn Fn() -> Result<String, String>| {
        if euid() == 0 {
            r()
        } else {
            Err(format!(
                "run this with sudo: sudo toren user {}",
                args.join(" ")
            ))
        }
    };
    let result = match a.as_slice() {
        [] | ["list"] => list(false).map(|()| String::new()),
        ["--json"] | ["list", "--json"] => list(true).map(|()| String::new()),
        ["-h" | "--help"] => {
            print!("{USER_USAGE}");
            return EXIT_OK;
        }
        ["add", name, rest @ ..] => {
            let (mut full, mut admin, mut it) = ("", false, rest.iter());
            while let Some(f) = it.next() {
                match (*f, it.as_slice().first()) {
                    ("--admin", _) => admin = true,
                    ("--full-name", Some(v)) => {
                        full = v;
                        it.next();
                    }
                    _ => {
                        eprint!("{USER_USAGE}");
                        return EXIT_USAGE;
                    }
                }
            }
            needs_root(&|| add(name, full, admin))
        }
        ["password", name] => password(name),
        ["full-name", name, text] => needs_root(&|| {
            existing(name)?;
            valid_full_name(text)?;
            run("usermod", &["-c", text, name], None)?;
            Ok(format!("{name} is now called {text:?}"))
        }),
        ["admin", name, state @ ("on" | "off")] => needs_root(&|| set_admin(name, *state == "on")),
        ["crop-picture", file] => crop_picture(file),
        ["picture", name, file] => needs_root(&|| set_picture(name, file)),
        ["remove", name] => needs_root(&|| remove(name, false)),
        ["remove", name, "--delete-files"] => needs_root(&|| remove(name, true)),
        _ => {
            eprint!("{USER_USAGE}");
            return EXIT_USAGE;
        }
    };
    match result {
        Ok(said) => {
            if !said.is_empty() {
                println!("{said}");
            }
            EXIT_OK
        }
        Err(e) => {
            eprintln!("toren user: {e}");
            EXIT_FAIL
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn names() {
        for ok in ["ana", "ana-2", "_svc", "a"] {
            assert!(valid_name(ok).is_ok(), "{ok}");
        }
        for bad in [
            "",
            "Ana",
            "2ana",
            "-r",
            "a b",
            "a:b",
            "ana$",
            "../x",
            &"a".repeat(32),
        ] {
            assert!(valid_name(bad).is_err(), "{bad}");
        }
        assert!(valid_full_name("Ana María").is_ok());
        for bad in ["a:0:0", "a,b", "a\nroot::0:0", "umask=0"] {
            assert!(valid_full_name(bad).is_err(), "{bad}");
        }
        assert!(valid_password("a\nroot:x").is_err());
        assert!(valid_password("").is_err() && valid_password("abcde").is_err());
        assert!(valid_password("pässword: 1").is_ok());
    }

    #[test]
    fn group_members() {
        let f = "root:x:0:\nwheel:x:4:ana,bo\nwheelie:x:5:cy\n";
        assert_eq!(members(f, "wheel"), ["ana", "bo"]);
        assert!(members(f, "root").is_empty());
        assert!(members(f, "none").is_empty());
    }
}
