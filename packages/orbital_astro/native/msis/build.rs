use std::{env, fs, path::Path};
fn main() {
    let file = "../../priv/nrlmsise00/coefficients.txt";
    println!("cargo:rerun-if-changed={file}");
    let mut code = String::new();
    for line in fs::read_to_string(file).unwrap().lines() {
        let mut fields = line.split_whitespace();
        let name = fields.next().unwrap().to_uppercase();
        let values = fields.collect::<Vec<_>>().join(",");
        code.push_str(&format!("pub const {name}: &[f64] = &[{values}];\n"));
    }
    fs::write(
        Path::new(&env::var("OUT_DIR").unwrap()).join("tables.rs"),
        code,
    )
    .unwrap();
}
