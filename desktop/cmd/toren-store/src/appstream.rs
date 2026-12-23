//! Reads one app's entry out of Flathub's AppStream file, which flatpak keeps on
//! disk beside the icons: the long description, pictures, developer and links.
//! The file is some 50 MB, so only the wanted component is ever parsed.
use crate::helpers::{env_string, home_dir};
use crate::model::Link;
use std::path::PathBuf;

const TAIL: &str = "flatpak/appstream/flathub/x86_64/active/appstream.xml";

/// The pictures are shown in a window: past this width a picture only costs the
/// reader download time.
const MAX_PICTURE_WIDTH: u32 = 1920;

/// What one component says about its app.
#[derive(Debug, Clone, Default, PartialEq)]
pub struct Entry {
    pub id: String,
    pub description: String,
    pub developer: String,
    pub license: String,
    pub version: String,
    /// Unix seconds of the newest release, 0 when the entry has none.
    pub released: i64,
    pub verified: bool,
    pub screenshots: Vec<String>,
    pub links: Vec<Link>,
}

fn files() -> [PathBuf; 2] {
    let data = env_string("XDG_DATA_HOME");
    let user = if data.is_empty() {
        home_dir().join(".local/share")
    } else {
        PathBuf::from(data)
    };
    [user.join(TAIL), PathBuf::from("/var/lib").join(TAIL)]
}

/// load returns the AppStream file of the user's Flathub, or the system's.
pub fn load() -> Option<String> {
    files()
        .iter()
        .find_map(|path| std::fs::read_to_string(path).ok())
}

pub fn on_disk() -> bool {
    files().iter().any(|path| path.exists())
}

/// find returns the component with exactly this id.
pub fn find(xml: &str, id: &str) -> Option<Entry> {
    for tag in [
        format!("<id>{}</id>", id),
        format!("<id>{}.desktop</id>", id),
    ] {
        let mut from = 0;
        while let Some(hit) = xml[from..].find(&tag) {
            let at = from + hit;
            from = at + tag.len();
            let Some(start) = xml[..at].rfind("<component") else {
                continue;
            };
            // Only the first id names the component; later ones are what it
            // provides or extends.
            if xml[start..at].contains("<id>") {
                continue;
            }
            return component_at(xml, start).map(|node| entry(&node));
        }
    }
    None
}

/// find_package returns the component for a native package. Names alone collide,
/// so the package's home page has to agree as well.
pub fn find_package(xml: &str, pkg: &str, homepage: &str) -> Option<Entry> {
    let home = bare_url(homepage);
    let host = home.split('/').next().unwrap_or_default();
    if host.is_empty() {
        return None;
    }
    // On a shared host the site says nothing about the project; the path does.
    let shared = [
        "github.com",
        "gitlab.com",
        "codeberg.org",
        "sourceforge.net",
        "freedesktop.org",
        "sr.ht",
    ]
    .contains(&host);
    let mut from = 0;
    while let Some(hit) = xml[from..].find("<component ") {
        let start = from + hit;
        let end = start + xml[start..].find("</component>")?;
        from = end;
        let text = &xml[start..end];
        let id = between(text, "<id>", "</id>").trim_end_matches(".desktop");
        let last = id.rsplit('.').next().unwrap_or_default();
        if !last.eq_ignore_ascii_case(pkg)
            && !between(text, "<name>", "</name>").eq_ignore_ascii_case(pkg)
        {
            continue;
        }
        let Some(found) = component_at(xml, start).map(|node| entry(&node)) else {
            continue;
        };
        let agrees = found.links.iter().any(|link| {
            let url = bare_url(&link.url);
            url == home || (!shared && url.split('/').next() == Some(host))
        });
        if agrees {
            return Some(found);
        }
    }
    None
}

fn between<'a>(text: &'a str, open: &str, close: &str) -> &'a str {
    let Some(start) = text.find(open).map(|at| at + open.len()) else {
        return "";
    };
    text[start..]
        .find(close)
        .map(|end| &text[start..start + end])
        .unwrap_or("")
}

fn bare_url(url: &str) -> String {
    let url = url.trim().to_lowercase();
    let url = url
        .strip_prefix("https://")
        .or_else(|| url.strip_prefix("http://"))
        .unwrap_or(&url);
    url.strip_prefix("www.")
        .unwrap_or(url)
        .trim_end_matches('/')
        .to_string()
}

fn entry(node: &Node) -> Entry {
    let mut out = Entry {
        id: node.text_of("id"),
        license: license_name(&node.text_of("project_license")),
        developer: node
            .child("developer")
            .map(|dev| dev.text_of("name"))
            .filter(|name| !name.is_empty())
            .unwrap_or_else(|| node.text_of("developer_name")),
        ..Entry::default()
    };
    if let Some(desc) = node.child("description") {
        out.description = prose(desc);
    }
    for url in node.children.iter().filter(|n| n.name == "url") {
        let kind = url.attr("type").to_string();
        let address = url.flat_text();
        if address.starts_with("https://") || address.starts_with("http://") {
            out.links.push(Link { kind, url: address });
        }
    }
    if let Some(newest) = node
        .child("releases")
        .and_then(|list| list.children.iter().find(|n| n.name == "release"))
    {
        out.version = newest.attr("version").to_string();
        out.released = newest.attr("timestamp").parse().unwrap_or(0);
    }
    if let Some(shots) = node.child("screenshots") {
        let mut shots: Vec<&Node> = shots
            .children
            .iter()
            .filter(|n| n.name == "screenshot")
            .collect();
        shots.sort_by_key(|shot| shot.attr("type") != "default");
        out.screenshots = shots.into_iter().filter_map(picture).collect();
    }
    out.verified = node
        .children
        .iter()
        .filter(|n| n.name == "custom" || n.name == "metadata")
        .flat_map(|n| n.children.iter())
        .any(|v| v.attr("key") == "flathub::verification::verified" && v.flat_text() == "true");
    out
}

/// "LicenseRef-proprietary=https://..." is how AppStream spells "Proprietary".
fn license_name(raw: &str) -> String {
    if raw.starts_with("LicenseRef-proprietary") {
        return "Proprietary".to_string();
    }
    raw.to_string()
}

/// The widest version of a picture that is still sensible to fetch, or the
/// narrowest there is when every one is wider.
fn picture(shot: &Node) -> Option<String> {
    let sizes: Vec<(u32, String)> = shot
        .children
        .iter()
        .filter(|n| n.name == "image")
        .map(|n| (n.attr("width").parse().unwrap_or(0), n.flat_text()))
        .filter(|(_, url)| url.starts_with("https://"))
        .collect();
    sizes
        .iter()
        .filter(|(width, _)| *width <= MAX_PICTURE_WIDTH)
        .max_by_key(|(width, _)| *width)
        .or_else(|| sizes.iter().min_by_key(|(width, _)| *width))
        .map(|(_, url)| url.clone())
}

/// AppStream descriptions are paragraphs and lists; the window shows plain text.
fn prose(desc: &Node) -> String {
    let mut blocks = Vec::new();
    for block in &desc.children {
        match block.name.as_str() {
            "p" => blocks.push(block.flat_text()),
            "ul" | "ol" => blocks.push(
                block
                    .children
                    .iter()
                    .filter(|item| item.name == "li")
                    .map(|item| format!("•  {}", item.flat_text()))
                    .collect::<Vec<_>>()
                    .join("\n"),
            ),
            _ => {}
        }
    }
    blocks.retain(|block| !block.is_empty());
    blocks.join("\n\n")
}

/// An element, translations left out. Text is kept as a nameless child so it
/// stays in order with the markup around it.
#[derive(Debug, Default)]
struct Node {
    name: String,
    attrs: Vec<(String, String)>,
    children: Vec<Node>,
    text: String,
}

impl Node {
    fn child(&self, name: &str) -> Option<&Node> {
        self.children.iter().find(|n| n.name == name)
    }

    fn attr(&self, name: &str) -> &str {
        self.attrs
            .iter()
            .find(|(key, _)| key == name)
            .map(|(_, value)| value.as_str())
            .unwrap_or("")
    }

    fn text_of(&self, name: &str) -> String {
        self.child(name).map(Node::flat_text).unwrap_or_default()
    }

    /// All text below this element, runs of white space folded into one space.
    fn flat_text(&self) -> String {
        fn gather(node: &Node, out: &mut String) {
            out.push_str(&node.text);
            for child in &node.children {
                gather(child, out);
            }
        }
        let mut all = String::new();
        gather(self, &mut all);
        all.split_whitespace().collect::<Vec<_>>().join(" ")
    }
}

/// component_at parses the element starting at `start`. The file is generated,
/// so this knows elements, attributes, entities and comments, and gives up
/// (None) on anything that does not nest.
fn component_at(xml: &str, start: usize) -> Option<Node> {
    let mut stack: Vec<Node> = Vec::new();
    let mut rest = &xml[start..];
    loop {
        let open = rest.find('<')?;
        if open > 0 {
            stack.last_mut()?.children.push(Node {
                text: unescape(&rest[..open]),
                ..Node::default()
            });
        }
        rest = &rest[open..];
        if rest.starts_with("<!--") {
            rest = &rest[rest.find("-->")? + 3..];
            continue;
        }
        let close = rest.find('>')?;
        let tag = &rest[1..close];
        rest = &rest[close + 1..];
        let ended = if let Some(name) = tag.strip_prefix('/') {
            let node = stack.pop()?;
            if node.name != name.trim() {
                return None;
            }
            node
        } else {
            let node = parse_tag(tag.trim_end_matches('/'));
            if !tag.ends_with('/') {
                stack.push(node);
                continue;
            }
            node
        };
        match stack.last_mut() {
            None => return Some(ended),
            Some(parent) => {
                if ended.attr("xml:lang").is_empty() {
                    parent.children.push(ended);
                }
            }
        }
    }
}

fn parse_tag(tag: &str) -> Node {
    let name_end = tag.find(char::is_whitespace).unwrap_or(tag.len());
    let mut node = Node {
        name: tag[..name_end].to_string(),
        ..Node::default()
    };
    let mut rest = &tag[name_end..];
    while let Some(eq) = rest.find('=') {
        let key = rest[..eq].trim().to_string();
        rest = rest[eq + 1..].trim_start();
        let Some(quote) = rest.chars().next().filter(|c| *c == '"' || *c == '\'') else {
            break;
        };
        let Some(end) = rest[1..].find(quote) else {
            break;
        };
        node.attrs.push((key, unescape(&rest[1..1 + end])));
        rest = &rest[end + 2..];
    }
    node
}

fn unescape(text: &str) -> String {
    let mut out = String::with_capacity(text.len());
    let mut rest = text;
    while let Some(at) = rest.find('&') {
        out.push_str(&rest[..at]);
        rest = &rest[at..];
        let Some(end) = rest.find(';').filter(|end| *end <= 10) else {
            out.push('&');
            rest = &rest[1..];
            continue;
        };
        let code = &rest[1..end];
        let known = match code {
            "amp" => Some('&'),
            "lt" => Some('<'),
            "gt" => Some('>'),
            "quot" => Some('"'),
            "apos" => Some('\''),
            _ => code
                .strip_prefix("#x")
                .and_then(|hex| u32::from_str_radix(hex, 16).ok())
                .or_else(|| code.strip_prefix('#').and_then(|dec| dec.parse().ok()))
                .and_then(char::from_u32),
        };
        match known {
            Some(c) => out.push(c),
            None => out.push_str(&rest[..=end]),
        }
        rest = &rest[end + 1..];
    }
    out.push_str(rest);
    out
}
