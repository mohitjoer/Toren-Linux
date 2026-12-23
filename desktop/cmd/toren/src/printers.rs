//! `toren printer`: find, add and look after printers, over CUPS's own tools.
//!
//! Printers made since about 2015 need no driver ("everywhere"). Finding them
//! on the network needs Avahi and one opening in the firewall, which
//! `discovery on` switches on together; neither is on until it is asked for.

use std::env;
use std::os::unix::fs::symlink;
use std::path::Path;
use std::process::{Command, Stdio};

use crate::firewall;
use crate::helpers::{EXIT_FAIL, EXIT_OK, EXIT_USAGE};
use crate::sys::{euid, sv_installed, SV_DEFINITIONS, SV_ENABLED};

pub const PRINTER_USAGE: &str = r#"Usage: toren printer [list] [--json]
       toren printer discovery on|off
       toren printer scan [--json]
       toren printer models TEXT
       toren printer add ADDRESS [--name TEXT] [--model MODEL]
       toren printer default NAME
       toren printer test NAME
       toren printer cancel NAME
       toren printer resume NAME
       toren printer remove NAME
       toren printer drivers

`scan` finds printers plugged in by USB, and on the network once `discovery` is
on. ADDRESS is what scan shows, or a network printer's IP address or host name.
Without --model the printer is used without a driver, as most made since 2015
can be. `drivers` installs drivers for older ones. `resume` starts a printer
that stopped after an error.

discovery, scan, add, resume, remove and drivers need root (sudo).

"#;

const DISCOVERY_PACKAGES: &[&str] = &["avahi", "nss-mdns", "ipp-usb"];
const DISCOVERY_SERVICES: &[&str] = &["avahi-daemon", "ipp-usb"];
const DRIVER_PACKAGES: &[&str] = &[
    "gutenprint",
    "brother-brlaser",
    "splix",
    "epson-inkjet-printer-escpr",
    "hplip",
];
const SCHEMES: &[&str] = &[
    "ipp", "ipps", "dnssd", "usb", "hp", "socket", "lpd", "http", "https",
];

fn output(prog: &str, args: &[&str]) -> Result<String, String> {
    let out = Command::new(prog)
        .args(args)
        .env("LC_ALL", "C")
        .stdin(Stdio::null())
        .output()
        .map_err(|e| format!("{prog}: {e}"))?;
    if out.status.success() {
        return Ok(String::from_utf8_lossy(&out.stdout).into_owned());
    }
    let said = String::from_utf8_lossy(&out.stderr);
    let last = said
        .lines()
        .map(str::trim)
        .rfind(|l| !l.is_empty())
        .unwrap_or("failed");
    Err(last.trim_start_matches(&format!("{prog}: ")).to_string())
}

#[derive(Debug, PartialEq, Clone)]
struct Found {
    uri: String,
    name: String,
    /// Prints without a driver.
    driverless: bool,
}

fn unescape(s: &str) -> String {
    let b = s.as_bytes();
    let mut out = Vec::new();
    let mut i = 0;
    while i < b.len() {
        let hex = (b[i] == b'%')
            .then(|| s.get(i + 1..i + 3))
            .flatten()
            .and_then(|h| u8::from_str_radix(h, 16).ok());
        match hex {
            Some(v) => {
                out.push(v);
                i += 3;
            }
            None => {
                out.push(b[i]);
                i += 1;
            }
        }
    }
    String::from_utf8_lossy(&out).into_owned()
}

/// `lpinfo -l -v`, one entry per printer. A network printer answers over
/// several protocols; the one that needs no driver is kept.
fn parse_found(text: &str) -> Vec<Found> {
    let mut all: Vec<(String, Found)> = Vec::new();
    let mut push = |uri: &str, info: &str, model: &str| {
        let Some((scheme, rest)) = uri.split_once("://") else {
            return;
        };
        if !SCHEMES.contains(&scheme) || rest.is_empty() {
            return;
        }
        // dnssd://HP%20Laser._ipp._tcp.local/?uuid=…
        let service = rest.split_once("._").map(|(n, _)| unescape(n));
        let driverless = matches!(scheme, "ipp" | "ipps")
            || uri.contains("._ipp._tcp")
            || uri.contains("._ipps._tcp");
        let label = [info, model]
            .into_iter()
            .find(|s| !s.is_empty() && *s != "Unknown")
            .unwrap_or(rest);
        let name = service.clone().unwrap_or_else(|| label.to_string());
        let key = service.unwrap_or_else(|| uri.to_string());
        let found = Found {
            uri: uri.into(),
            name,
            driverless,
        };
        match all.iter_mut().find(|(k, _)| *k == key) {
            Some((_, old)) if !old.driverless && driverless => *old = found,
            Some(_) => {}
            None => all.push((key, found)),
        }
    };
    let (mut uri, mut info, mut model) = ("", "", "");
    for line in text.lines() {
        let Some((k, v)) = line.split_once('=') else {
            continue;
        };
        let v = v.trim();
        match k.trim() {
            "Device: uri" => {
                push(uri, info, model);
                (uri, info, model) = (v, "", "");
            }
            "info" => info = v,
            "make-and-model" => model = v,
            _ => {}
        }
    }
    push(uri, info, model);
    all.into_iter().map(|(_, f)| f).collect()
}

/// `ID NAME` lines of `lpinfo -m`.
fn parse_models(text: &str) -> Vec<(String, String)> {
    text.lines()
        .filter_map(|l| l.split_once(' '))
        .filter(|(id, _)| !matches!(*id, "everywhere" | "raw" | "driverless"))
        .map(|(id, name)| (id.to_string(), name.trim().to_string()))
        .take(60)
        .collect()
}

fn models(text: &str) -> Vec<(String, String)> {
    output("lpinfo", &["--make-and-model", text, "-m"])
        .map(|t| parse_models(&t))
        .unwrap_or_default()
}

/// `lpstat` as one record per printer.
fn describe(devices: &str, states: &str, default: &str, jobs: &str) -> Vec<serde_json::Value> {
    devices
        .lines()
        .filter_map(|l| l.strip_prefix("device for ")?.split_once(": "))
        .map(|(name, uri)| {
            let mut lines = states
                .lines()
                .skip_while(|l| !l.starts_with(&format!("printer {name} ")));
            let state = lines.next().unwrap_or("");
            let below: Vec<&str> = lines
                .take_while(|l| l.starts_with('\t'))
                .map(str::trim)
                .collect();
            let label = below
                .iter()
                .find_map(|l| l.strip_prefix("Description: "))
                .filter(|l| !l.is_empty())
                .unwrap_or(name);
            // the reason a printer stopped comes first, before the fields
            let detail = below
                .first()
                .filter(|l| !l.contains(':') && **l != "reason unknown")
                .copied()
                .unwrap_or("");
            let state_id = if state.contains(" disabled ") {
                "stopped"
            } else if state.contains(" now printing ") {
                "printing"
            } else {
                "ready"
            };
            // jobs are NAME-NUMBER; the name may itself contain dashes
            let waiting = jobs
                .lines()
                .filter_map(|l| l.split_whitespace().next()?.rsplit_once('-'))
                .filter(|(n, _)| *n == name)
                .count();
            serde_json::json!({
                "name": name, "label": label, "address": uri, "state": state_id,
                "detail": if state_id == "stopped" { detail } else { "" },
                "default": default.trim().ends_with(&format!(": {name}")), "jobs": waiting,
            })
        })
        .collect()
}

fn linked(service: &str) -> bool {
    Path::new(SV_ENABLED)
        .join(service)
        .symlink_metadata()
        .is_ok()
}

fn list() -> Result<serde_json::Value, String> {
    let on = output("lpstat", &["-r"]).is_ok_and(|s| s.contains("is running"));
    // each of these fails when there is simply nothing to list
    let ask = |flag: &str| output("lpstat", &[flag]).unwrap_or_default();
    let printers = if on {
        describe(
            &ask("-v"),
            &output("lpstat", &["-l", "-p"]).unwrap_or_default(),
            &ask("-d"),
            &ask("-o"),
        )
    } else {
        Vec::new()
    };
    Ok(serde_json::json!({
        "service": on,
        "discovery": DISCOVERY_SERVICES.iter().all(|s| linked(s)),
        "drivers": DRIVER_PACKAGES.iter().all(|p| sv_installed(p)),
        "printers": printers,
    }))
}

/// What was typed or found, as an address CUPS takes.
fn address(text: &str) -> Result<String, String> {
    if text.is_empty()
        || text.starts_with('-')
        || text.chars().any(|c| c.is_whitespace() || c.is_control())
    {
        return Err(format!("{text:?} is not a printer address"));
    }
    match text.split_once("://") {
        Some((scheme, rest)) if SCHEMES.contains(&scheme) && !rest.is_empty() => Ok(text.into()),
        Some((scheme, _)) => Err(format!(
            "{scheme}:// is not a kind of printer address; use one of {}",
            SCHEMES.join(", ")
        )),
        None => Ok(format!("ipp://{text}/ipp/print")),
    }
}

/// A queue name: CUPS allows no spaces, `/` or `#`, and takes no leading dash.
fn queue_name(text: &str) -> String {
    let mut out = String::new();
    for c in text.chars() {
        let c = if c.is_ascii_alphanumeric() || c == '-' {
            c
        } else {
            '_'
        };
        if !(c == '_' && (out.is_empty() || out.ends_with('_'))) {
            out.push(c);
        }
    }
    let out: String = out
        .trim_matches(|c| c == '_' || c == '-')
        .chars()
        .take(60)
        .collect();
    if out.is_empty() {
        "Printer".into()
    } else {
        out
    }
}

fn printer_names() -> Vec<String> {
    describe(&output("lpstat", &["-v"]).unwrap_or_default(), "", "", "")
        .iter()
        .filter_map(|p| p["name"].as_str().map(String::from))
        .collect()
}

fn known(name: &str) -> Result<&str, String> {
    if printer_names().iter().any(|n| n == name) {
        Ok(name)
    } else {
        Err(format!("there is no printer {name:?}"))
    }
}

fn add(text: &str, name: Option<&str>, model: &str) -> Result<String, String> {
    let uri = address(text)?;
    if model.starts_with('-') || model.chars().any(char::is_control) {
        return Err(format!("{model:?} is not a printer model"));
    }
    let taken = printer_names();
    let base = queue_name(name.unwrap_or(text));
    let queue = std::iter::once(base.clone())
        .chain((2..).map(|n| format!("{base}_{n}")))
        .find(|n| !taken.contains(n))
        .unwrap_or(base);
    let label: String = name
        .unwrap_or(text)
        .chars()
        .filter(|c| !c.is_control())
        .collect();
    if let Err(e) = output(
        "lpadmin",
        &["-p", &queue, "-E", "-v", &uri, "-D", &label, "-m", model],
    ) {
        // lpadmin can leave a queue behind that never got its driver
        let _ = output("lpadmin", &["-x", &queue]);
        return Err(if model == "everywhere" {
            format!("the printer did not answer, or needs a driver ({e})")
        } else {
            e
        });
    }
    if taken.is_empty() {
        let _ = output("lpadmin", &["-d", &queue]);
    }
    Ok(format!("{queue} is ready to print"))
}

fn install(packages: &[&str]) -> Result<(), String> {
    let missing: Vec<&str> = packages
        .iter()
        .copied()
        .filter(|p| !sv_installed(p))
        .collect();
    if missing.is_empty() {
        return Ok(());
    }
    println!("installing {}...", missing.join(", "));
    let ok = Command::new("xbps-install")
        .arg("-Sy")
        .args(&missing)
        .status()
        .map_err(|e| format!("xbps-install: {e}"))?;
    if ok.success() {
        Ok(())
    } else {
        Err(format!("installing {} failed", missing.join(", ")))
    }
}

fn discovery(on: bool) -> Result<String, String> {
    if on {
        install(DISCOVERY_PACKAGES)?;
    }
    for name in DISCOVERY_SERVICES {
        let link = Path::new(SV_ENABLED).join(name);
        if on && !linked(name) {
            symlink(Path::new(SV_DEFINITIONS).join(name), &link)
                .map_err(|e| format!("{}: {e}", link.display()))?;
        } else if !on && linked(name) {
            std::fs::remove_file(&link).map_err(|e| format!("{}: {e}", link.display()))?;
        }
    }
    firewall::set_known("discovery", on).map_err(|e| format!("the firewall: {e}"))?;
    Ok(if on {
        "printers on your network can be found now".into()
    } else {
        "looking for printers on the network is off".into()
    })
}

pub fn toren_printer(args: &[String]) -> i32 {
    let a: Vec<&str> = args.iter().map(String::as_str).collect();
    if matches!(
        a.as_slice(),
        [
            "discovery" | "scan" | "add" | "resume" | "remove" | "drivers",
            ..
        ]
    ) && euid() != 0
    {
        eprintln!(
            "toren printer: run this with sudo: sudo toren printer {}",
            args.join(" ")
        );
        return EXIT_FAIL;
    }
    let quiet = |r: Result<String, String>, said: String| r.map(|_| said);
    let result = match a.as_slice() {
        ["-h" | "--help"] => {
            print!("{PRINTER_USAGE}");
            return EXIT_OK;
        }
        [] | ["list"] => list().map(|v| {
            if v["service"] != true {
                return "printing is off; `sudo toren enable printing` switches it on".into();
            }
            let rows: Vec<String> = v["printers"]
                .as_array()
                .into_iter()
                .flatten()
                .map(|p| {
                    let mark = if p["default"] == true { " (default)" } else { "" };
                    format!("{:<24} {:<9} {}{mark}", p["name"].as_str().unwrap_or(""), p["state"].as_str().unwrap_or(""), p["address"].as_str().unwrap_or(""))
                })
                .collect();
            if rows.is_empty() { "no printers yet; `sudo toren printer scan` looks for them".into() } else { rows.join("\n") }
        }),
        ["--json"] | ["list", "--json"] => list().map(|v| v.to_string()),
        ["discovery", state @ ("on" | "off")] => discovery(*state == "on"),
        ["scan"] | ["scan", "--json"] => output("lpinfo", &["--timeout", "8", "-l", "-v"]).map(|t| {
            let have = output("lpstat", &["-v"]).unwrap_or_default();
            let found: Vec<Found> = parse_found(&t).into_iter().filter(|f| !have.contains(&f.uri)).collect();
            if a.len() == 1 {
                if found.is_empty() {
                    return "no new printers found".into();
                }
                return found.iter().map(|f| format!("{}\n    {}", f.name, f.uri)).collect::<Vec<_>>().join("\n");
            }
            let rows: Vec<_> = found
                .iter()
                .map(|f| serde_json::json!({ "address": f.uri, "name": f.name, "driverless": f.driverless }))
                .collect();
            serde_json::Value::Array(rows).to_string()
        }),
        ["models", text] => Ok(serde_json::Value::Array(
            models(text).into_iter().map(|(id, name)| serde_json::json!({ "id": id, "name": name })).collect(),
        )
        .to_string()),
        ["add", uri, rest @ ..] => {
            let (mut name, mut model) = (None, "everywhere");
            for pair in rest.chunks(2) {
                match pair {
                    ["--name", v] => name = Some(*v),
                    ["--model", v] => model = v,
                    _ => {
                        eprint!("{PRINTER_USAGE}");
                        return EXIT_USAGE;
                    }
                }
            }
            add(uri, name, model)
        }
        // the person's own choice, so it needs no password
        ["default", name] => known(name).and_then(|n| quiet(output("lpoptions", &["-d", n]), format!("{n} is the default printer"))),
        ["test", name] => known(name).and_then(|n| {
            quiet(output("lp", &["-d", n, "-t", "Test page", "/usr/share/cups/data/default-testpage.pdf"]), format!("a test page is on its way to {n}"))
        }),
        ["cancel", name] => known(name).and_then(|n| {
            let me = env::var("USER").unwrap_or_default();
            quiet(output("cancel", &["-u", &me, n]), format!("your documents waiting for {n} are cancelled"))
        }),
        ["resume", name] => known(name).and_then(|n| quiet(output("cupsenable", &[n]), format!("{n} is printing again"))),
        ["remove", name] => known(name).and_then(|n| quiet(output("lpadmin", &["-x", n]), format!("{n} is removed"))),
        ["drivers"] => install(DRIVER_PACKAGES).map(|()| "the printer drivers are installed".into()),
        _ => {
            eprint!("{PRINTER_USAGE}");
            return EXIT_USAGE;
        }
    };
    match result {
        Ok(said) => {
            println!("{said}");
            EXIT_OK
        }
        Err(e) => {
            eprintln!("toren printer: {e}");
            EXIT_FAIL
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn found_printers_are_listed_once_by_the_driverless_address() {
        let text = "Device: uri = socket\n        class = network\n        info = AppSocket/HP JetDirect\n\
Device: uri = dnssd://HP%20Laser._pdl-datastream._tcp.local/?uuid=1\n        class = network\n        info = HP Laser\n        make-and-model = HP Laser\n\
Device: uri = dnssd://HP%20Laser._ipp._tcp.local/?uuid=1\n        class = network\n        info = HP Laser\n\
Device: uri = usb://Canon/MP250?serial=1\n        class = direct\n        info = Canon MP250\n        make-and-model = Canon MP250\n        device-id = MFG:Canon;MDL=MP;\n\
Device: uri = file://etc/passwd\n        info = no\n";
        let f = parse_found(text);
        assert_eq!(f.len(), 2, "{f:?}");
        assert_eq!((f[0].name.as_str(), f[0].driverless), ("HP Laser", true));
        assert!(f[0].uri.contains("_ipp._tcp"));
        assert_eq!(
            (f[1].name.as_str(), f[1].driverless),
            ("Canon MP250", false)
        );
    }

    #[test]
    fn states() {
        let devices = "device for Office: ipp://a/ipp/print\ndevice for Office-2: usb://x\n";
        let states = "printer Office is idle.  enabled since Mon\n\tForm mounted:\n\tDescription: The office\nprinter Office-2 disabled since Mon -\n\tOut of paper\n\tForm mounted:\n\tDescription: \n";
        let p = describe(
            devices,
            states,
            "system default destination: Office-2\n",
            "Office-2-14 ana 1024 Mon\nOffice-3 ana 1 Mon\n",
        );
        assert_eq!(
            (&p[0]["state"], &p[0]["label"], &p[0]["detail"]),
            (&"ready".into(), &"The office".into(), &"".into())
        );
        assert_eq!(p[1]["label"], "Office-2");
        assert_eq!(
            (&p[0]["default"], &p[0]["jobs"]),
            (&false.into(), &1.into())
        );
        assert_eq!(
            (&p[1]["state"], &p[1]["detail"]),
            (&"stopped".into(), &"Out of paper".into())
        );
        assert_eq!((&p[1]["default"], &p[1]["jobs"]), (&true.into(), &1.into()));
    }

    #[test]
    fn addresses_and_names() {
        assert_eq!(
            address("192.168.1.9").unwrap(),
            "ipp://192.168.1.9/ipp/print"
        );
        assert_eq!(
            address("socket://10.0.0.2:9100").unwrap(),
            "socket://10.0.0.2:9100"
        );
        for bad in ["", "-E", "file:///etc/shadow", "ipp://", "a b"] {
            assert!(address(bad).is_err(), "{bad:?}");
        }
        assert_eq!(
            queue_name("HP LaserJet (2nd floor)"),
            "HP_LaserJet_2nd_floor"
        );
        assert_eq!(queue_name("-x/#"), "x");
        assert_eq!(queue_name("打印机"), "Printer");
        assert_eq!(unescape("a%20b%zz%"), "a b%zz%");
    }
}
