fn main() {
    println!("cargo:rerun-if-changed=ui");
    if std::env::var("CARGO_CFG_TARGET_OS").as_deref() == Ok("windows") {
        let mut r = winresource::WindowsResource::new();
        r.set_icon("ui/share.ico").set("ProductName", "BMC+ Share").set("FileDescription", "BMC+ Share").set("CompanyName", "BMC+");
        r.set_manifest(include_str!("app.manifest"));
        r.compile().expect("the icon and details of the program");
    }
}
