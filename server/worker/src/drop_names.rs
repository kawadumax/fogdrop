//! The rule for when two Drop names are the same name (#181).
//!
//! A Drop's title is also its tag, so `#Name`, `[[name]]` and a title of
//! `NAME` all name one Drop. Case, whitespace at either end and one leading
//! `#` are ignored. Width is not folded: `ＡＢＣ` and `ABC`, or `ﾃｽﾄ` and
//! `テスト`, stay different names.
//!
//! The app applies the same rule to the names written in Fogs and Drops;
//! `drop_name_cases.json` holds the cases both sides are tested against.

/// The characters trimmed from both ends of a name. The same set as the
/// `TITLE_WS` list the Drop queries trim with.
const EDGE_WHITESPACE: &[char] = &[
    '\u{9}', '\u{a}', '\u{b}', '\u{c}', '\u{d}', ' ', '\u{85}', '\u{a0}', '\u{1680}', '\u{2000}',
    '\u{2001}', '\u{2002}', '\u{2003}', '\u{2004}', '\u{2005}', '\u{2006}', '\u{2007}', '\u{2008}',
    '\u{2009}', '\u{200a}', '\u{2028}', '\u{2029}', '\u{202f}', '\u{205f}', '\u{3000}', '\u{feff}',
];

/// The form two names are compared in.
pub(crate) fn name_key(name: &str) -> String {
    let name = name.trim_matches(EDGE_WHITESPACE);
    name.strip_prefix('#').unwrap_or(name).to_lowercase()
}

/// The start of the names Fogdrop keeps for the Drops it makes itself, such
/// as `fogdrop-conflict` for what a backup import could not merge. Compared
/// as a name key, so `#Fogdrop-Conflict` is reserved too.
pub(crate) const RESERVED_PREFIX: &str = "fogdrop-";

/// The Drops Fogdrop makes itself: what a backup import could not merge,
/// and what it brought back after it had been deleted.
pub(crate) const SYSTEM_NAMES: [&str; 2] = ["fogdrop-conflict", "fogdrop-restored"];

/// Whether the name key [key] is reserved for Fogdrop.
pub(crate) fn is_reserved(key: &str) -> bool {
    key.starts_with(RESERVED_PREFIX)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[derive(serde::Deserialize)]
    struct Case {
        name: String,
        key: String,
    }

    #[test]
    fn keys_match_the_shared_cases() {
        let cases: Vec<Case> = serde_json::from_str(include_str!("drop_name_cases.json")).unwrap();
        assert!(!cases.is_empty());
        for case in cases {
            assert_eq!(name_key(&case.name), case.key, "{:?}", case.name);
        }
    }

    #[test]
    fn reserved_names_ignore_case_and_hash() {
        assert!(is_reserved(&name_key("#Fogdrop-Conflict")));
        assert!(is_reserved(&name_key(" fogdrop-restored")));
        assert!(!is_reserved(&name_key("fogdrop")));
        assert!(!is_reserved(&name_key("my-fogdrop-notes")));
    }

    #[test]
    fn width_is_not_folded() {
        assert_ne!(name_key("ABC"), name_key("ＡＢＣ"));
        assert_ne!(name_key("ﾃｽﾄ"), name_key("テスト"));
    }
}
