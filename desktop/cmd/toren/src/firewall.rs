//! `toren firewall`: what the inbound firewall lets in.
//!
//! `/etc/nftables.conf` stays Toren's and is replaced by updates. The choices
//! live in `/etc/toren/firewall.json` (readable by everyone, for Settings) and
//! are written as rules to `/etc/toren/firewall.d/allowed.nft`, which the
//! shipped ruleset includes inside its input chain.

use std::collections::BTreeSet;
use std::fs;
use std::path::{Path, PathBuf};
use std::process::Command;

use serde::{Deserialize, Serialize};

use crate::helpers::{write_file, EXIT_FAIL, EXIT_OK, EXIT_USAGE};
use crate::sys::euid;

pub const FIREWALL_USAGE: &str = r#"Usage: toren firewall [list] [--json]
       toren firewall allow NAME
       toren firewall allow PORT[-PORT][/tcp|/udp] [--name TEXT] [--anywhere]
       toren firewall block NAME | PORT[-PORT][/tcp|/udp]

Incoming connections are blocked unless they are allowed here. NAME is one of
the known services `list` shows. A port without /tcp or /udp opens both.

  --anywhere   also accept connections from outside the local network
  --name TEXT  what the port is for

allow and block need root (sudo).

"#;

const RULESET: &str = "etc/nftables.conf";
const CHOICES: &str = "etc/toren/firewall.json";
const RULES: &str = "etc/toren/firewall.d/allowed.nft";
const LOCAL_V4: &str = "{ 10.0.0.0/8, 172.16.0.0/12, 192.168.0.0/16, 169.254.0.0/16 }";
const LOCAL_V6: &str = "{ fe80::/10, fc00::/7 }";

struct Known {
    id: &'static str,
    name: &'static str,
    about: &'static str,
    tcp: &'static str,
    udp: &'static str,
    anywhere: bool,
}

const KNOWN: &[Known] = &[
    Known {
        id: "file-sharing",
        name: "File sharing",
        about: "Shared folders on this computer (Samba, Windows networks)",
        tcp: "139, 445",
        udp: "137, 138",
        anywhere: false,
    },
    Known {
        id: "localsend",
        name: "LocalSend",
        about: "Receive files from phones and computers nearby",
        tcp: "53317",
        udp: "53317",
        anywhere: false,
    },
    Known {
        id: "discovery",
        name: "Printers and nearby devices",
        about: "Find printers, and be found, by name on your network",
        tcp: "",
        udp: "5353",
        anywhere: false,
    },
    Known {
        id: "kdeconnect",
        name: "Phone link",
        about: "Link your phone to this computer",
        tcp: "1714-1764",
        udp: "1714-1764",
        anywhere: false,
    },
    Known {
        id: "ssh",
        name: "Remote login (SSH)",
        about: "Sign in to this computer from another one",
        tcp: "22",
        udp: "",
        anywhere: false,
    },
    Known {
        id: "syncthing",
        name: "Syncthing",
        about: "Keep folders in sync between your devices",
        tcp: "22000",
        udp: "21027, 22000",
        anywhere: false,
    },
    Known {
        id: "steam",
        name: "Steam Remote Play",
        about: "Stream games to other devices, and share game downloads",
        tcp: "27036, 27037, 27040",
        udp: "27031-27036",
        anywhere: false,
    },
    Known {
        id: "minecraft",
        name: "Minecraft server",
        about: "Let friends join a world you host, from the internet too",
        tcp: "25565",
        udp: "19132, 25565",
        anywhere: true,
    },
];

#[derive(Clone, Debug, Default, PartialEq, Serialize, Deserialize)]
struct Choices {
    #[serde(default)]
    services: BTreeSet<String>,
    #[serde(default)]
    ports: Vec<Port>,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
struct Port {
    /// `8080` or `8000-8010`.
    ports: String,
    /// `tcp`, `udp` or `both`.
    proto: String,
    #[serde(default)]
    name: String,
    #[serde(default)]
    anywhere: bool,
}

/// A port or range from the command line. Everything written into the ruleset
/// passes through here, so only digits and one dash can reach it.
fn parse_port(text: &str) -> Result<Port, String> {
    let (range, proto) = match text.split_once('/') {
        Some((r, p @ ("tcp" | "udp"))) => (r, p),
        Some((_, p)) => return Err(format!("{p:?} is not tcp or udp")),
        None => (text, "both"),
    };
    let one = |s: &str| {
        s.parse::<u16>()
            .ok()
            .filter(|n| *n > 0 && s.bytes().all(|b| b.is_ascii_digit()))
            .ok_or_else(|| format!("{text:?} is not a service `toren firewall list` shows, or a port from 1 to 65535"))
    };
    let ports = match range.split_once('-') {
        None => one(range)?.to_string(),
        Some((a, b)) => {
            let (a, b) = (one(a)?, one(b)?);
            if a >= b {
                return Err(format!(
                    "{range}: the first port must be lower than the last"
                ));
            }
            format!("{a}-{b}")
        }
    };
    Ok(Port {
        ports,
        proto: proto.into(),
        name: String::new(),
        anywhere: false,
    })
}

fn accept(out: &mut String, proto: &str, ports: &str, anywhere: bool) {
    if ports.is_empty() {
        return;
    }
    if anywhere {
        out.push_str(&format!("{proto} dport {{ {ports} }} accept\n"));
    } else {
        out.push_str(&format!(
            "ip saddr {LOCAL_V4} {proto} dport {{ {ports} }} accept\n"
        ));
        out.push_str(&format!(
            "ip6 saddr {LOCAL_V6} {proto} dport {{ {ports} }} accept\n"
        ));
    }
}

fn rules(choices: &Choices) -> String {
    let mut out = String::from(
        "# Written by `toren firewall` from /etc/toren/firewall.json; edits here are lost.\n",
    );
    for k in KNOWN.iter().filter(|k| choices.services.contains(k.id)) {
        out.push_str(&format!("# {}\n", k.name));
        accept(&mut out, "tcp", k.tcp, k.anywhere);
        accept(&mut out, "udp", k.udp, k.anywhere);
    }
    for p in &choices.ports {
        // checked again: the file is root's, but may have been edited by hand
        let Ok(clean) = parse_port(&p.ports) else {
            continue;
        };
        out.push_str("# a port you opened\n");
        for proto in ["tcp", "udp"] {
            if p.proto == proto || p.proto == "both" {
                accept(&mut out, proto, &clean.ports, p.anywhere);
            }
        }
    }
    out
}

fn read_choices(root: &Path) -> Result<Choices, String> {
    match fs::read_to_string(root.join(CHOICES)) {
        Ok(text) => serde_json::from_str(&text).map_err(|e| format!("/{CHOICES}: {e}")),
        Err(e) if e.kind() == std::io::ErrorKind::NotFound => Ok(Choices::default()),
        Err(e) => Err(format!("/{CHOICES}: {e}")),
    }
}

fn nft(args: &[&str]) -> Result<(), String> {
    let out = Command::new("nft")
        .args(args)
        .output()
        .map_err(|e| format!("nft: {e}"))?;
    if out.status.success() {
        Ok(())
    } else {
        Err(String::from_utf8_lossy(&out.stderr).trim().to_string())
    }
}

/// Whether the firewall runs, and so starts at boot.
fn is_on(root: &Path) -> bool {
    fs::symlink_metadata(root.join("var/service/nftables")).is_ok() && root.join(RULESET).exists()
}

/// What nft does with the ruleset. Loading it would switch the firewall on, so
/// while that is off the rules are only checked.
fn nft_args(on: bool, conf: &str) -> Vec<&str> {
    if on {
        vec!["-f", conf]
    } else {
        vec!["-c", "-f", conf]
    }
}

/// Writes the choices and loads them, if the firewall is on. Anything that fails
/// leaves the files, and so the next boot, as they were.
fn apply(root: &Path, choices: &Choices) -> Result<(), String> {
    let ruleset = root.join(RULESET);
    if !fs::read_to_string(&ruleset)
        .unwrap_or_default()
        .contains("/etc/toren/firewall.d/")
    {
        return Err("/etc/nftables.conf is not Toren's current one, so nothing was changed; `sudo toren update` brings it".into());
    }
    let files: [(PathBuf, String); 2] = [
        (root.join(RULES), rules(choices)),
        (
            root.join(CHOICES),
            serde_json::to_string_pretty(choices).map_err(|e| e.to_string())? + "\n",
        ),
    ];
    let before: Vec<_> = files.iter().map(|(p, _)| fs::read(p).ok()).collect();
    let conf = ruleset.to_string_lossy().into_owned();
    let result = files
        .iter()
        .try_for_each(|(path, body)| {
            if let Some(dir) = path.parent() {
                fs::create_dir_all(dir).map_err(|e| format!("{}: {e}", dir.display()))?;
            }
            write_file(path, body.as_bytes(), 0o644).map_err(|e| format!("{}: {e}", path.display()))
        })
        .and_then(|()| nft(&nft_args(is_on(root), &conf)));
    if result.is_err() {
        for ((path, _), old) in files.iter().zip(before) {
            let _ = match old {
                Some(body) => write_file(path, &body, 0o644),
                None => fs::remove_file(path),
            };
        }
    }
    result
}

fn describe(root: &Path) -> Result<serde_json::Value, String> {
    let choices = read_choices(root)?;
    let services: Vec<_> = KNOWN
        .iter()
        .map(|k| {
            let ports: Vec<String> = [("TCP", k.tcp), ("UDP", k.udp)]
                .iter()
                .filter(|(_, p)| !p.is_empty())
                .map(|(proto, p)| format!("{proto} {p}"))
                .collect();
            serde_json::json!({
                "id": k.id, "name": k.name, "about": k.about, "ports": ports.join(" · "),
                "anywhere": k.anywhere, "on": choices.services.contains(k.id),
            })
        })
        .collect();
    Ok(serde_json::json!({ "on": is_on(root), "services": services, "ports": choices.ports }))
}

/// Opens or closes one known service; for the commands that need a port open
/// to do their work.
pub fn set_known(id: &str, on: bool) -> Result<(), String> {
    let root = Path::new("/");
    let mut choices = read_choices(root)?;
    let changed = if on {
        choices.services.insert(id.into())
    } else {
        choices.services.remove(id)
    };
    if changed {
        apply(root, &choices)
    } else {
        Ok(())
    }
}

fn change(choices: &mut Choices, verb: &str, args: &[String]) -> Result<String, String> {
    let mut what = None;
    let (mut name, mut anywhere) = (String::new(), false);
    let mut it = args.iter();
    while let Some(a) = it.next() {
        match a.as_str() {
            "--anywhere" if verb == "allow" => anywhere = true,
            "--name" if verb == "allow" => {
                name = it
                    .next()
                    .ok_or("--name needs a text")?
                    .chars()
                    .filter(|c| !c.is_control())
                    .take(60)
                    .collect();
            }
            s if what.is_none() && !s.starts_with('-') => what = Some(s.to_string()),
            s => return Err(format!("unexpected {s:?}")),
        }
    }
    let what = what.ok_or("name a service or a port")?;
    if let Some(k) = KNOWN.iter().find(|k| k.id == what) {
        if anywhere || !name.is_empty() {
            return Err(format!("--anywhere and --name are for ports, not {}", k.id));
        }
        if verb == "allow" {
            choices.services.insert(what);
            return Ok(format!("{} is allowed in", k.name));
        }
        choices.services.remove(&what);
        return Ok(format!("{} is blocked", k.name));
    }
    let port = parse_port(&what)?;
    let same = |p: &Port| p.ports == port.ports && p.proto == port.proto;
    let had = choices.ports.iter().any(same);
    choices.ports.retain(|p| !same(p));
    if verb == "block" {
        return if had {
            Ok(format!("{what} is blocked"))
        } else {
            Err(format!("{what} was not open"))
        };
    }
    choices.ports.push(Port {
        name: name.trim().into(),
        anywhere,
        ..port
    });
    Ok(format!(
        "{what} is open {}",
        if anywhere {
            "to everyone"
        } else {
            "to your local network"
        }
    ))
}

pub fn toren_firewall(args: &[String]) -> i32 {
    let root = Path::new("/");
    let fail = |e: String| {
        eprintln!("toren firewall: {e}");
        EXIT_FAIL
    };
    match args.first().map(String::as_str) {
        None | Some("list" | "--json") => {
            let info = match describe(root) {
                Ok(v) => v,
                Err(e) => return fail(e),
            };
            if args.iter().any(|a| a == "--json") {
                println!("{info}");
                return EXIT_OK;
            }
            println!(
                "Firewall: {}",
                if info["on"] == true {
                    "on, blocking what is not allowed below"
                } else {
                    "OFF"
                }
            );
            for s in info["services"].as_array().into_iter().flatten() {
                println!(
                    "  {:<13} {:<8} {} ({})",
                    s["id"].as_str().unwrap_or(""),
                    if s["on"] == true {
                        "allowed"
                    } else {
                        "blocked"
                    },
                    s["about"].as_str().unwrap_or(""),
                    s["ports"].as_str().unwrap_or("")
                );
            }
            for p in read_choices(root).unwrap_or_default().ports {
                let proto = if p.proto == "both" {
                    String::new()
                } else {
                    format!("/{}", p.proto)
                };
                println!(
                    "  {:<13} allowed  {}{}",
                    p.ports + &proto,
                    p.name,
                    if p.anywhere { " (from anywhere)" } else { "" }
                );
            }
            EXIT_OK
        }
        Some("-h" | "--help") => {
            print!("{FIREWALL_USAGE}");
            EXIT_OK
        }
        Some(verb @ ("allow" | "block")) => {
            let mut choices = match read_choices(root) {
                Ok(c) => c,
                Err(e) => return fail(e),
            };
            let said = match change(&mut choices, verb, &args[1..]) {
                Ok(s) => s,
                Err(e) => {
                    eprintln!("toren firewall {verb}: {e}");
                    return EXIT_USAGE;
                }
            };
            if euid() != 0 {
                return fail(format!(
                    "run this with sudo: sudo toren firewall {}",
                    args.join(" ")
                ));
            }
            match apply(root, &choices) {
                Ok(()) => {
                    println!("{said}");
                    if !is_on(root) {
                        println!("The firewall is off now; this counts once it is on.");
                    }
                    EXIT_OK
                }
                Err(e) => fail(e),
            }
        }
        Some(other) => {
            eprintln!("toren firewall: unknown command {other:?}\n\n{FIREWALL_USAGE}");
            EXIT_USAGE
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn args(s: &str) -> Vec<String> {
        s.split(' ').map(String::from).collect()
    }

    #[test]
    fn ports_are_checked() {
        for bad in [
            "0",
            "65536",
            "+80",
            "80;",
            "90-80",
            "80-80",
            "80/icmp",
            "",
            "8 0",
            "a",
            "1-2-3",
            "80 } accept",
        ] {
            assert!(parse_port(bad).is_err(), "{bad:?} was accepted");
        }
        assert_eq!(parse_port("8000-8010/udp").unwrap().ports, "8000-8010");
        assert_eq!(parse_port("0080").unwrap().ports, "80");
        assert_eq!(parse_port("80").unwrap().proto, "both");
    }

    #[test]
    fn rules_are_only_checked_while_the_firewall_is_off() {
        let root = std::env::temp_dir().join(format!("toren-firewall-{}", std::process::id()));
        fs::create_dir_all(root.join("var/service")).unwrap();
        write_file(&root.join(RULESET), b"x", 0o644).unwrap();
        let off = is_on(&root);
        // as runit has it: a link, here to nowhere
        std::os::unix::fs::symlink("/nowhere/nftables", root.join("var/service/nftables")).unwrap();
        let on = is_on(&root);
        let _ = fs::remove_dir_all(&root);
        assert!(!off && on);
        assert_eq!(nft_args(off, "conf"), ["-c", "-f", "conf"]);
        assert_eq!(nft_args(on, "conf"), ["-f", "conf"]);
    }

    #[test]
    fn allow_and_block() {
        let mut c = Choices::default();
        change(&mut c, "allow", &args("ssh")).unwrap();
        change(&mut c, "allow", &args("8080/tcp --name web")).unwrap();
        change(&mut c, "allow", &args("8080/tcp --anywhere")).unwrap();
        assert_eq!(c.ports.len(), 1, "a port opened twice is one entry");
        let text = rules(&c);
        assert!(text.contains("\ntcp dport { 8080 } accept"), "{text}");
        assert!(text.contains("ip saddr { 10.0.0.0/8, 172.16.0.0/12, 192.168.0.0/16, 169.254.0.0/16 } tcp dport { 22 } accept"));
        assert!(!text.contains("udp"));
        change(&mut c, "block", &args("ssh")).unwrap();
        change(&mut c, "block", &args("8080/tcp")).unwrap();
        assert!(change(&mut c, "block", &args("8080/tcp")).is_err());
        assert_eq!(c, Choices::default());
        assert!(!rules(&c).contains("accept"));
    }

    #[test]
    fn a_hand_edited_port_cannot_add_a_rule() {
        let c = Choices {
            ports: vec![Port {
                ports: "1 } accept; accept #".into(),
                proto: "tcp".into(),
                name: "x\naccept".into(),
                anywhere: true,
            }],
            ..Choices::default()
        };
        assert!(!rules(&c).contains("accept"));
    }
}
