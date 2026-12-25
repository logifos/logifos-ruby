use std::{env, path::PathBuf, process::Command};

fn main() {
    println!("cargo:rerun-if-changed=build.rs");
    println!("cargo:rerun-if-env-changed=DEP_RB_MAJOR");
    println!("cargo:rerun-if-env-changed=DEP_RB_MINOR");

    // MRI loadables on macOS resolve ruby symbols from the host process at
    // load time; cargo's cdylib link defaults to failing on undefined
    // symbols, so the flag must come from the top-level package.
    if cfg!(target_os = "macos") {
        println!("cargo:rustc-link-arg=-Wl,-undefined,dynamic_lookup");
    }

    // rb-sys 0.9 ships a Rust stable API through Ruby 4.0 only; for 4.1 its
    // Rust code calls the C shims impl_rstring_len/impl_rstring_ptr from its
    // compiled stable API. In the darwin cross build that object is compiled
    // by the host compiler (rb-sys-dock's runas resets the container
    // environment, so rb-sys's build script loses CC_<target>/AR_<target>
    // and falls to the host tools): an ELF object ld64 ignores, leaving the
    // shims undefined ("dyld: missing symbol called", logifos-ruby#116).
    // Compile the two shims with the cross compiler and hand the object to
    // the linker directly. A native darwin build needs none: its rlib
    // carries the cc object in Mach-O form already.
    let target = env::var("TARGET").unwrap_or_default();
    let host = env::var("HOST").unwrap_or_default();
    if target.contains("-apple-darwin") && host != target && ruby_at_least_4_1() {
        compile_stable_api_shims();
    }
}

fn ruby_at_least_4_1() -> bool {
    let major = env::var("DEP_RB_MAJOR")
        .ok()
        .and_then(|v| v.parse::<u32>().ok());
    let minor = env::var("DEP_RB_MINOR")
        .ok()
        .and_then(|v| v.parse::<u32>().ok());
    matches!((major, minor), (Some(m), Some(n)) if m > 4 || (m == 4 && n >= 1))
}

fn compile_stable_api_shims() {
    let out_dir = PathBuf::from(env::var_os("OUT_DIR").expect("OUT_DIR"));
    let manifest_dir =
        PathBuf::from(env::var_os("CARGO_MANIFEST_DIR").expect("CARGO_MANIFEST_DIR"));
    let source = manifest_dir.join("src").join("stable_api_shims.c");
    let object = out_dir.join("stable_api_shims.o");
    println!("cargo:rerun-if-changed={}", source.display());
    for key in [
        "RBCONFIG_CC",
        "RBCONFIG_rubyhdrdir",
        "RBCONFIG_rubyarchhdrdir",
    ] {
        println!("cargo:rerun-if-env-changed={key}");
    }

    // The cross ruby's rbconfig carries the osxcross compiler; the Makefile
    // exports its entries as RBCONFIG_<key> to the cargo subprocess. The
    // osxcross darwin aliases are shebang-less shell scripts (rake-compiler-
    // dock's mk_osxcross.sh writes `echo target-clang "$@" | tee alias`), so
    // the compiler runs through sh, which falls back on ENOEXEC.
    let target = env::var("TARGET").expect("TARGET");
    let cc = env::var("RBCONFIG_CC")
        .or_else(|_| env::var(format!("CC_{}", target.replace('-', "_"))))
        .or_else(|_| env::var("CC"))
        .unwrap_or_else(|_| "cc".to_string());
    let mut line = cc.clone();
    for dir in ruby_include_dirs() {
        line.push_str(&format!(" -I{}", shell_quote(&dir)));
    }
    line.push_str(&format!(
        " -fPIC -c -o {} {}",
        shell_quote(&object.to_string_lossy()),
        shell_quote(&source.to_string_lossy())
    ));
    let status = Command::new("sh")
        .arg("-c")
        .arg(&line)
        .status()
        .unwrap_or_else(|e| panic!("failed to run sh -c {line}: {e}"));
    assert!(
        status.success(),
        "compiling {} with {cc} failed",
        source.display()
    );
    println!("cargo:rustc-link-arg={}", object.display());
}

fn shell_quote(arg: &str) -> String {
    format!("'{}'", arg.replace('\'', r"'\''"))
}

/// The target Ruby's header directories: the cross rbconfig entries the
/// Makefile exports as RBCONFIG_<key>, or the running Ruby's own rbconfig.
fn ruby_include_dirs() -> Vec<String> {
    let mut dirs: Vec<String> = ["RBCONFIG_rubyhdrdir", "RBCONFIG_rubyarchhdrdir"]
        .iter()
        .filter_map(|key| env::var(key).ok())
        .collect();
    if dirs.is_empty() {
        let ruby = env::var("RUBY").unwrap_or_else(|_| "ruby".to_string());
        let script = r#"print [RbConfig::CONFIG["rubyhdrdir"], RbConfig::CONFIG["rubyarchhdrdir"]].join("\n")"#;
        if let Ok(output) = Command::new(ruby)
            .args(["--disable-gems", "-rrbconfig", "-e", script])
            .output()
        {
            if output.status.success() {
                dirs = String::from_utf8_lossy(&output.stdout)
                    .lines()
                    .filter(|line| !line.is_empty())
                    .map(str::to_string)
                    .collect();
            }
        }
    }
    dirs
}
