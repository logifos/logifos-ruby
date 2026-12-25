use std::{env, fs, path::{Path, PathBuf}, time::SystemTime};

fn main() {
    println!("cargo:rerun-if-changed=build.rs");

    // MRI loadables on macOS resolve ruby symbols from the host process
    // at load time; cargo's cdylib link defaults to failing on undefined
    // symbols, so the flag must come from the top-level package.
    if cfg!(target_os = "macos") {
        println!("cargo:rustc-link-arg=-Wl,-undefined,dynamic_lookup");
    }

    // rb-sys 0.9 ships a Rust stable API through Ruby 4.0 only; for a Ruby
    // without one (4.1) its build script compiles src/stable_api/compiled.c
    // into a static archive. Under `-undefined dynamic_lookup` ld64 never
    // pulls that archive's member for the shims the Rust code calls, so they
    // stay undefined until first use ("dyld: missing symbol called",
    // logifos-ruby#116). Force-load the archive rb-sys built, if it did.
    if env::var("TARGET").is_ok_and(|t| t.contains("-apple-darwin")) {
        if let Some(archive) = rb_sys_stable_api_archive() {
            println!("cargo:rustc-link-arg=-Wl,-force_load,{}", archive.display());
        }
    }
}

/// The libcompiled-*.a under rb-sys's build output beside this crate's
/// (`target/<triple>/<profile>/build/rb-sys*/…/out/cc/`), when its stable API
/// fell back to the compiled C shims; the newest when several builds left one.
fn rb_sys_stable_api_archive() -> Option<PathBuf> {
    let out_dir = PathBuf::from(env::var_os("OUT_DIR")?);
    let mut candidates: Vec<(SystemTime, PathBuf)> = Vec::new();
    for build in fs::read_dir(out_dir.join("../..")).ok()?.flatten() {
        if build.file_name().to_string_lossy().starts_with("rb-sys") {
            collect_archives(&build.path(), 0, &mut candidates);
        }
    }
    candidates.sort();
    candidates.pop().map(|(_, path)| path)
}

fn collect_archives(dir: &Path, depth: u8, out: &mut Vec<(SystemTime, PathBuf)>) {
    let Ok(entries) = fs::read_dir(dir) else {
        return;
    };
    for entry in entries.flatten() {
        let path = entry.path();
        if path.is_dir() {
            if depth < 4 {
                collect_archives(&path, depth + 1, out);
            }
        } else if path.file_name().is_some_and(|name| {
            let name = name.to_string_lossy();
            name.starts_with("libcompiled-") && name.ends_with(".a")
        }) {
            if let Ok(modified) = entry.metadata().and_then(|m| m.modified()) {
                out.push((modified, path));
            }
        }
    }
}
