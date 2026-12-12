use std::{env, process::Command};
fn main() {
    let version = Command::new(env::var_os("RUSTC").unwrap())
        .arg("--version")
        .output()
        .unwrap();
    assert!(version.status.success());
    println!(
        "cargo:rustc-env=SGP4_RUSTC={}",
        String::from_utf8(version.stdout).unwrap().trim()
    );
    println!(
        "cargo:rustc-env=SGP4_PROFILE={}",
        env::var("PROFILE").unwrap()
    );
    println!("cargo:rerun-if-changed=build.rs");
}
