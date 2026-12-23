use crate::catalog::{build_catalog, provider_for, providers, Provider};
use crate::catalog_revision::{catalog_revision, read_seen_revision, write_seen_revision};
use crate::context::transaction_context;
use crate::details::{add_flatpak_sizes, app_details, fetch_missing_list};
use crate::helpers::{write_all_flush, Context};
use crate::model::{Catalog, Item};
use crate::provider_xbps::XbpsProvider;
use crate::window_manager::product_window_manager_gate;
use serde::Serialize;
use std::io::{self, Write};
use std::time::Duration;

pub const SEARCH_TIMEOUT: Duration = Duration::from_secs(20);

/// How long Flathub gets to say how big an app is.
const SIZE_TIMEOUT: Duration = Duration::from_secs(10);
/// How long a new machine gets to download Flathub's app list.
const LIST_TIMEOUT: Duration = Duration::from_secs(120);

pub fn search_timeout() -> Duration {
    SEARCH_TIMEOUT
}

pub fn usage() -> &'static str {
    "Usage: toren-store <command> [args]

  catalog            the catalog as JSON
  search QUERY       search the catalog and the package sources
  details apps ID    everything known about one app
  check              which providers (xbps, flatpak) are available
  install ID         install an app
  remove ID          remove an app
  open               open the Store window
  settings           open the Store's settings
  --version          the Store's version
"
}

/// The About page reads the last word of this line.
pub fn version() -> &'static str {
    concat!("toren-store ", env!("CARGO_PKG_VERSION"), "\n")
}

/// dispatch routes one command. It returns an error for every bad invocation so
/// the caller reports one useful line and exits nonzero.
pub fn dispatch<S: AsRef<str>>(args: &[S]) -> Result<(), String> {
    if args.is_empty() {
        return Err(
            "no command; expected catalog, search, details, check, install, remove, open, or settings"
                .to_string(),
        );
    }
    match args[0].as_ref() {
        "-h" | "--help" | "help" => {
            let stdout = io::stdout();
            let mut out = stdout.lock();
            write_all_flush(&mut out, usage()).map_err(|err| err.to_string())?;
            Ok(())
        }
        "-V" | "--version" | "version" => {
            let stdout = io::stdout();
            let mut out = stdout.lock();
            write_all_flush(&mut out, version()).map_err(|err| err.to_string())?;
            Ok(())
        }
        "catalog" => {
            let provs = providers();
            let stdout = io::stdout();
            let mut out = stdout.lock();
            run_catalog(&mut out, &provs, &args[1..])
        }
        "search" => run_search(&args[1..]),
        "details" => {
            let stdout = io::stdout();
            let mut out = stdout.lock();
            run_details(&mut out, &args[1..])
        }
        "check" => {
            let provs = providers();
            let stdout = io::stdout();
            let mut out = stdout.lock();
            run_check(&mut out, &provs)
        }
        "install" => {
            let provs = providers();
            run_install(&provs, &args[1..])
        }
        "remove" => {
            let provs = providers();
            run_remove(&provs, &args[1..])
        }
        "open" => crate::routing::run_open(&args[1..]),
        "settings" => crate::routing::run_settings(&args[1..]),
        other => Err(format!(
            "unknown command {:?}; expected catalog, search, details, check, install, remove, open, or settings",
            other
        )),
    }
}

fn write_json<T: Serialize, W: Write + ?Sized>(w: &mut W, value: &T) -> Result<(), String> {
    let text = serde_json::to_string(value).map_err(|err| err.to_string())?;
    write!(w, "{}\n", text).map_err(|err| err.to_string())
}

pub fn run_catalog<P: Provider, W: Write + ?Sized, S: AsRef<str>>(
    w: &mut W,
    provs: &[P],
    args: &[S],
) -> Result<(), String> {
    let mut refresh = false;
    let mut category = String::new();
    let mut index = 0usize;
    while index < args.len() {
        match args[index].as_ref() {
            "--refresh" => {
                refresh = true;
                index += 1;
            }
            "--category" => {
                if index + 1 >= args.len() || args[index + 1].as_ref().is_empty() {
                    return Err("--category needs a non-empty category id".to_string());
                }
                category = args[index + 1].as_ref().to_string();
                index += 2;
            }
            other => return Err(format!("unknown catalog flag {:?}", other)),
        }
    }
    if !category.is_empty() {
        let Some(p) = provider_for(provs, &category) else {
            return Err(format!("unknown category {:?}", category));
        };
        let ctx = Context::new();
        let mut cat = build_catalog(&ctx, std::slice::from_ref(p), refresh);
        cat.revision = catalog_revision(&cat);
        return write_json(w, &cat);
    }
    let ctx = Context::new();
    let mut cat = build_catalog(&ctx, provs, refresh);
    cat.revision = catalog_revision(&cat);
    write_json(w, &cat)?;
    // A freshly built catalogue is the baseline the user is now looking at,
    // so acknowledge it: `check` stays quiet until upstream advances.
    if !cat.items.is_empty() {
        write_seen_revision(&cat.revision);
    }
    Ok(())
}

#[derive(Serialize)]
struct SearchOutput {
    items: Vec<Item>,
}

pub fn run_search<S: AsRef<str>>(args: &[S]) -> Result<(), String> {
    if args.len() != 1 {
        return Err("search needs one query".to_string());
    }
    let ctx = Context::with_timeout(SEARCH_TIMEOUT);
    let items = XbpsProvider::new().search(&ctx, args[0].as_ref())?;
    let out = SearchOutput { items };
    let stdout = io::stdout();
    let mut lock = stdout.lock();
    write_json(&mut lock, &out)?;
    lock.flush().map_err(|err| err.to_string())
}

/// run_details prints what is on disk at once, so the page fills without a wait,
/// and a fuller line each time Flathub has added something: its app list on a
/// machine that had none, then the sizes.
pub fn run_details<W: Write + ?Sized, S: AsRef<str>>(w: &mut W, args: &[S]) -> Result<(), String> {
    if args.len() != 2 {
        return Err("details needs <category> <id>".to_string());
    }
    if args[0].as_ref() != "apps" {
        return Err(format!(
            "no details for category {:?}; only apps have them",
            args[0].as_ref()
        ));
    }
    let id = args[1].as_ref();
    let mut details = app_details(&Context::new(), id)?;
    write_json(w, &details)?;
    w.flush().map_err(|err| err.to_string())?;
    if fetch_missing_list(&Context::with_timeout(LIST_TIMEOUT), id) {
        details = app_details(&Context::new(), id)?;
        write_json(w, &details)?;
        w.flush().map_err(|err| err.to_string())?;
    }
    if add_flatpak_sizes(&Context::with_timeout(SIZE_TIMEOUT), &mut details) {
        write_json(w, &details)?;
    }
    Ok(())
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct CheckOutput {
    revision: String,
    update_available: bool,
    offline: bool,
}

/// runCheck probes the live catalogue (no downloads) and reports whether it has
/// advanced past the last acknowledged revision, so the store lights its
/// update flag only on a real change. It never writes the seen revision: only
/// viewing the catalogue (runCatalog) acknowledges it.
pub fn run_check<P: Provider, W: Write + ?Sized>(w: &mut W, provs: &[P]) -> Result<(), String> {
    let ctx = Context::new();
    let mut cat = build_catalog(&ctx, provs, true);
    cat.revision = catalog_revision(&cat);
    let revision = cat.revision.clone();
    let seen = read_seen_revision();
    let out = CheckOutput {
        revision,
        update_available: !seen.is_empty() && !cat.offline && cat.revision != seen,
        offline: cat.offline,
    };
    write_json(w, &out)
}

pub fn run_install<P: Provider, S: AsRef<str>>(provs: &[P], args: &[S]) -> Result<(), String> {
    if args.len() != 2 {
        return Err("install needs <category> <id>".to_string());
    }
    let category = args[0].as_ref();
    let id = args[1].as_ref();
    let Some(p) = provider_for(provs, category) else {
        return Err(format!("unknown category {:?}", category));
    };
    let (ctx, guard) = transaction_context();
    let result = check_window_manager_gate(&ctx, p, category, id).and_then(|_| p.install(&ctx, id));
    drop(guard);
    result
}

/// checkWindowManagerGate refuses to install an item authored for another
/// window manager (docs/store.md, "The window-manager gate"). Native packages
/// never declare one, so apps skip the catalogue read it would cost.
pub fn check_window_manager_gate<P: Provider>(
    ctx: &Context,
    p: &P,
    category: &str,
    id: &str,
) -> Result<(), String> {
    if category == "apps" {
        return Ok(());
    }
    let (items, _state, err) = p.load(ctx, false);
    if err.is_some() {
        // The install itself reports a provider that cannot be read.
        return Ok(());
    }
    for it in items {
        if it.id != id {
            continue;
        }
        let (ok, running) = product_window_manager_gate(&it.required_window_manager);
        if !ok {
            return Err(format!(
                "{} is made for {}, and this session runs {}",
                it.name,
                it.required_window_manager.trim(),
                running
            ));
        }
        return Ok(());
    }
    Ok(())
}

pub fn run_remove<P: Provider, S: AsRef<str>>(provs: &[P], args: &[S]) -> Result<(), String> {
    if args.len() != 2 {
        return Err("remove needs <category> <id>".to_string());
    }
    let category = args[0].as_ref();
    let id = args[1].as_ref();
    let Some(p) = provider_for(provs, category) else {
        return Err(format!("unknown category {:?}", category));
    };
    let (ctx, guard) = transaction_context();
    let result = p.remove(&ctx, id);
    drop(guard);
    result
}

// Keep Catalog imported for downstream users of this module's types.
#[allow(dead_code)]
fn _catalog_type_marker(_catalog: &Catalog) {}
