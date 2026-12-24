use std::fs;

#[test]
fn macos_hidden_title_bar_also_hides_native_window_buttons() {
    let service = fs::read_to_string("flutter/lib/services/window_service_io.dart")
        .expect("failed to read window service");
    assert!(service.contains("titleBarStyle: TitleBarStyle.hidden"));
    assert!(service.contains("windowButtonVisibility: false"));
}
