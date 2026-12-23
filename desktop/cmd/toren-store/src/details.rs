//! `toren-store details apps ID`: everything the product page shows about one
//! app beyond its catalogue row. Read when the page opens, not with the
//! catalogue, which has to stay quick.
use crate::app_notes::note_for;
use crate::appstream;
use crate::helpers::{format_unix_utc, have, run_command, scan_lines, Context};
use crate::model::{Details, Link};
use crate::provider_flatpak::{fetch_flathub_list, is_flatpak_id};
use crate::provider_xbps::{xbps_pkg_name, SEED_APPS_XBPS};

/// app_details returns what this machine already knows about the app.
pub fn app_details(ctx: &Context, id: &str) -> Result<Details, String> {
    if is_flatpak_id(id) {
        let entry = appstream::load().and_then(|xml| appstream::find(&xml, id));
        return Ok(entry
            .map(|entry| {
                let mut out = from_entry(id, &entry);
                out.version = entry.version;
                out.license = entry.license;
                if entry.released > 0 {
                    out.released = format_unix_utc(entry.released)[..10].to_string();
                }
                out.verified = entry.verified;
                out
            })
            .unwrap_or_else(|| blank(id)));
    }
    if !xbps_pkg_name().is_match(id) {
        return Err(format!("invalid package name {:?}", id));
    }
    let mut package = blank(id);
    let mut homepage = String::new();
    let shown = run_command(ctx, "xbps-query", &["-R", "--show", id], true)
        .or_else(|_| run_command(ctx, "xbps-query", &["--show", id], true));
    if let Ok(out) = shown {
        for line in scan_lines(&out.stdout) {
            let Some((key, value)) = line.split_once(':') else {
                continue;
            };
            let value = value.trim();
            match key {
                "homepage" if value.starts_with("http") => homepage = value.to_string(),
                "changelog" if value.starts_with("http") => package.links.push(Link {
                    kind: "changelog".to_string(),
                    url: value.to_string(),
                }),
                "license" => package.license = value.to_string(),
                "installed_size" => package.size = readable_size(value),
                "filename-size" => package.download_size = readable_size(value),
                _ => {}
            }
        }
    }
    if !homepage.is_empty() {
        package.links.insert(
            0,
            Link {
                kind: "homepage".to_string(),
                url: homepage.clone(),
            },
        );
    }

    if let Some(note) = note_for(id) {
        package.description = note.description.to_string();
        package.author = note.developer.to_string();
        package.screenshots = note.screenshots.iter().map(|s| s.to_string()).collect();
        return Ok(package);
    }
    let shelf = SEED_APPS_XBPS
        .iter()
        .find(|seed| seed.pkg == id && !seed.flathub.is_empty());
    // The same app on Flathub describes itself; version, licence and sizes stay
    // the package's own.
    let entry = appstream::load().and_then(|xml| match shelf {
        Some(seed) => appstream::find(&xml, seed.flathub),
        None => appstream::find_package(&xml, id, &homepage),
    });
    if let Some(entry) = entry {
        let flathub = from_entry(id, &entry);
        // What is said about the flatpak is not true of the package.
        package.description = flathub
            .description
            .split("\n\n")
            .filter(|block| !block.to_lowercase().contains("flatpak"))
            .collect::<Vec<_>>()
            .join("\n\n");
        package.author = flathub.author;
        package.screenshots = flathub.screenshots;
        for link in flathub.links {
            if !link.url.contains("/flathub/") && !package.links.iter().any(|l| l.kind == link.kind)
            {
                package.links.push(link);
            }
        }
    }
    Ok(package)
}

/// fetch_missing_list gets Flathub's app list when this app's page is read from
/// it and the machine has none. True when the details are worth reading again.
pub fn fetch_missing_list(ctx: &Context, id: &str) -> bool {
    let wanted = is_flatpak_id(id)
        || SEED_APPS_XBPS
            .iter()
            .any(|seed| seed.pkg == id && !seed.flathub.is_empty());
    wanted && !appstream::on_disk() && fetch_flathub_list(ctx)
}

/// add_flatpak_sizes asks Flathub how big the app is, the one thing that is not
/// on disk. False when there was no answer.
pub fn add_flatpak_sizes(ctx: &Context, details: &mut Details) -> bool {
    if !is_flatpak_id(&details.id) || !have("flatpak") {
        return false;
    }
    let id = details.id.clone();
    let Ok(out) = run_command(
        ctx,
        "env",
        &[
            "LC_ALL=C",
            "flatpak",
            "remote-info",
            "--user",
            "flathub",
            &id,
        ],
        true,
    ) else {
        return false;
    };
    let mut found = false;
    for line in scan_lines(&out.stdout) {
        let Some((key, value)) = line.split_once(':') else {
            continue;
        };
        // flatpak writes a no-break space between number and unit.
        let value = value.replace('\u{a0}', " ").trim().to_string();
        match key.trim() {
            "Download Size" => details.download_size = value,
            "Installed Size" => details.size = value,
            _ => continue,
        }
        found = true;
    }
    found
}

fn blank(id: &str) -> Details {
    Details {
        id: id.to_string(),
        category: "apps".to_string(),
        ..Details::default()
    }
}

fn from_entry(id: &str, entry: &appstream::Entry) -> Details {
    Details {
        description: entry.description.clone(),
        author: entry.developer.clone(),
        screenshots: entry.screenshots.clone(),
        links: entry.links.clone(),
        ..blank(id)
    }
}

/// xbps writes sizes as "7438KB"; people read "7.3 MB".
pub fn readable_size(raw: &str) -> String {
    let digits = raw.trim_end_matches(|c: char| !c.is_ascii_digit());
    let factor = match &raw[digits.len()..] {
        "B" => 1.0,
        "KB" => 1024.0,
        "MB" => 1024.0 * 1024.0,
        "GB" => 1024.0 * 1024.0 * 1024.0,
        _ => return raw.to_string(),
    };
    let Ok(number) = digits.parse::<f64>() else {
        return raw.to_string();
    };
    let mut size = number * factor;
    for unit in ["B", "KB", "MB"] {
        if size < 1024.0 {
            return if unit == "B" || size >= 100.0 {
                format!("{:.0} {}", size, unit)
            } else {
                format!("{:.1} {}", size, unit)
            };
        }
        size /= 1024.0;
    }
    format!("{:.1} GB", size)
}
