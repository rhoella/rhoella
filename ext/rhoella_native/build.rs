//! Dev build linkage: a ruby extension resolves its ruby symbols when
//! the interpreter loads it (mkmf's `-undefined dynamic_lookup`), so no
//! libruby link is needed. The gem's rake-compiler release path
//! supplies its own flags.
//!
//! It also writes the build provenance (rhoella/rhoella#395) into
//! `OUT_DIR/build_info.rs` — the rustc that compiled the extension, the
//! cargo target triple and profile, and the locked core/magnus versions —
//! read back out as `Rhoella::Native.build_info`.

use std::env;
use std::fs;
use std::path::PathBuf;
use std::process::Command;

fn main() {
    #[cfg(target_os = "macos")]
    println!("cargo:rustc-link-arg=-Wl,-undefined,dynamic_lookup");
    println!("cargo:rerun-if-changed=build.rs");
    println!("cargo:rerun-if-changed=../../Cargo.lock");
    println!("cargo:rerun-if-env-changed=RUSTC");

    let (rustc, commit, date) = rustc_version();
    let (core, _) = locked_version("rhoella");
    let (magnus, magnus_vendored) = locked_version("magnus");
    let out = PathBuf::from(env::var("OUT_DIR").expect("OUT_DIR"));
    let generated = format!(
        "pub const RUSTC: &str = {rustc:?};\n\
         pub const RUSTC_COMMIT: &str = {commit:?};\n\
         pub const RUSTC_DATE: &str = {date:?};\n\
         pub const TARGET: &str = {target:?};\n\
         pub const PROFILE: &str = {profile:?};\n\
         pub const CORE: &str = {core:?};\n\
         pub const MAGNUS: &str = {magnus:?};\n\
         pub const MAGNUS_VENDORED: bool = {magnus_vendored};\n",
        target = env::var("TARGET").unwrap_or_else(|_| "unknown".to_string()),
        profile = env::var("PROFILE").unwrap_or_else(|_| "unknown".to_string()),
    );
    fs::write(out.join("build_info.rs"), generated).expect("write build_info.rs");
}

/// `$RUSTC --version` → (release, commit, date). "rustc 1.100.1
/// (20ddd0176 2026-11-14)" → ("1.100.1", "20ddd0176", "2026-11-14"); a
/// nightly ("1.102.0-nightly (abc 2026-12-01)") keeps the full release.
fn rustc_version() -> (String, String, String) {
    let rustc = env::var("RUSTC").unwrap_or_else(|_| "rustc".to_string());
    let output = Command::new(rustc).arg("--version").output();
    let text = output
        .ok()
        .and_then(|out| String::from_utf8(out.stdout).ok())
        .unwrap_or_default();
    let text = text.trim().trim_start_matches("rustc ").to_string();
    let mut parts = text.split_whitespace();
    let release = parts.next().unwrap_or("unknown").to_string();
    let rest: Vec<&str> = parts.collect();
    let commit = rest
        .first()
        .map(|s| s.trim_start_matches('(').to_string())
        .unwrap_or_else(|| "unknown".to_string());
    let date = rest
        .get(1)
        .map(|s| s.trim_end_matches(')').to_string())
        .unwrap_or_else(|| "unknown".to_string());
    (release, commit, date)
}

/// The locked version of `name` in the workspace `Cargo.lock` (the
/// extension crate sits at `<workspace>/ext/rhoella_native`), and whether
/// the entry is a path/vendored build (no `source` line — the vendored
/// magnus `[patch.crates-io]`).
fn locked_version(name: &str) -> (String, bool) {
    let Ok(manifest) = env::var("CARGO_MANIFEST_DIR") else {
        return ("unknown".to_string(), false);
    };
    let Ok(lock) = fs::read_to_string(PathBuf::from(manifest).join("../../Cargo.lock")) else {
        return ("unknown".to_string(), false);
    };
    let mut block = Vec::new();
    for line in lock.lines().chain(std::iter::once("[[package]]")) {
        let line = line.trim();
        if line == "[[package]]" {
            let entry = |key: &str| -> Option<String> {
                block.iter().find_map(|l: &&str| {
                    l.strip_prefix(key)
                        .map(|v| v.trim().trim_matches('"').to_string())
                })
            };
            if entry("name =").as_deref() == Some(name) {
                let version = entry("version =").unwrap_or_else(|| "unknown".to_string());
                let vendored = block.iter().all(|l| !l.starts_with("source ="));
                return (version, vendored);
            }
            block.clear();
        } else {
            block.push(line);
        }
    }
    ("unknown".to_string(), false)
}
