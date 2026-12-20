use std::fs;

#[test]
fn maven_mirror_init_script_is_discoverable_and_wired() {
    let script_path = ".github/gradle/maven-central-mirror.init.gradle";
    assert!(script_path.ends_with(".init.gradle"));

    let script = fs::read_to_string(script_path)
        .unwrap_or_else(|e| panic!("failed to read {script_path}: {e}"));
    assert!(script.contains("https://maven-central.storage-download.googleapis.com/maven2/"));
    assert!(script.contains("https://repo.maven.apache.org/maven2/"));

    let workflow = fs::read_to_string(".github/workflows/build.yml")
        .unwrap_or_else(|e| panic!("failed to read workflow: {e}"));
    let copy_line = format!("cp {script_path} \"$HOME/.gradle/init.d/\"");
    assert!(
        workflow.contains(&copy_line),
        "Android workflow does not install the Maven mirror init script"
    );
}

#[test]
fn android_ci_preinstalls_flutter_ndk_28_2() {
    let workflow = fs::read_to_string(".github/workflows/build.yml")
        .unwrap_or_else(|e| panic!("failed to read workflow: {e}"));
    assert!(
        workflow.contains("ndk;28.2.13676358"),
        "Android workflow must preinstall Flutter ndkVersion 28.2.13676358"
    );
    assert!(
        !workflow.contains("ndk;26.1.10909125"),
        "Android workflow still installs unused NDK 26.1"
    );
}
