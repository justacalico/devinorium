use base64::Engine;
use serde::de::DeserializeOwned;
use serde_json::{json, Value};

use super::types::{
    ClickArgs, DragArgs, InputAction, KeyArgs, MouseButton, PointArgs, ScreenshotArgs, ScrollArgs,
    TypeArgs,
};
use super::{ComputerError, ComputerUse};

pub const STATUS_TOOL: &str = "devinorium_computer_status";
pub const SCREENSHOT_TOOL: &str = "devinorium_computer_screenshot";
pub const WINDOWS_TOOL: &str = "devinorium_computer_windows";
pub const MOVE_TOOL: &str = "devinorium_computer_move";
pub const CLICK_TOOL: &str = "devinorium_computer_click";
pub const DRAG_TOOL: &str = "devinorium_computer_drag";
pub const KEY_TOOL: &str = "devinorium_computer_key";
pub const TYPE_TOOL: &str = "devinorium_computer_type";
pub const SCROLL_TOOL: &str = "devinorium_computer_scroll";
pub const RELEASE_TOOL: &str = "devinorium_computer_release";

pub fn is_computer_tool(tool: &str) -> bool {
    matches!(
        tool,
        STATUS_TOOL
            | SCREENSHOT_TOOL
            | WINDOWS_TOOL
            | MOVE_TOOL
            | CLICK_TOOL
            | DRAG_TOOL
            | KEY_TOOL
            | TYPE_TOOL
            | SCROLL_TOOL
            | RELEASE_TOOL
    )
}

fn parse<T: DeserializeOwned>(arguments: Value) -> Result<T, ComputerError> {
    serde_json::from_value(arguments)
        .map_err(|e| ComputerError::bad_request(format!("invalid computer arguments: {e}")))
}

fn button(value: Option<String>) -> Result<MouseButton, ComputerError> {
    match value
        .as_deref()
        .unwrap_or("left")
        .to_ascii_lowercase()
        .as_str()
    {
        "left" => Ok(MouseButton::Left),
        "middle" => Ok(MouseButton::Middle),
        "right" => Ok(MouseButton::Right),
        other => Err(ComputerError::bad_request(format!(
            "unsupported mouse button: {other}"
        ))),
    }
}

pub async fn invoke(
    computer: &ComputerUse,
    owner: &str,
    tool: &str,
    arguments: Value,
) -> Result<Value, ComputerError> {
    match tool {
        STATUS_TOOL => Ok(computer.status(owner).await),
        RELEASE_TOOL => Ok(computer.release(owner)),
        SCREENSHOT_TOOL => {
            let args: ScreenshotArgs = parse(arguments)?;
            let format = args
                .format
                .unwrap_or_else(|| "jpeg".into())
                .to_ascii_lowercase();
            let capture = computer
                .capture(
                    owner,
                    args.monitor_id,
                    args.max_width.unwrap_or(1280),
                    args.max_height.unwrap_or(720),
                    format.clone(),
                )
                .await?;
            let data = base64::engine::general_purpose::STANDARD.encode(&capture.bytes);
            Ok(json!({
                "content": [{
                    "type": "image",
                    "data": data,
                    "mimeType": capture.mime_type,
                }],
                "structuredContent": {
                    "width": capture.width,
                    "height": capture.height,
                    "coordinate_width": capture.coordinate_width,
                    "coordinate_height": capture.coordinate_height,
                    "format": format,
                    "byte_length": capture.bytes.len(),
                    "monitor": capture.monitor,
                }
            }))
        }
        WINDOWS_TOOL => Ok(json!({"windows": computer.windows(owner).await?})),
        MOVE_TOOL => {
            let args: PointArgs = parse(arguments)?;
            computer
                .input(
                    owner,
                    InputAction::Move {
                        x: args.x,
                        y: args.y,
                    },
                )
                .await
        }
        CLICK_TOOL => {
            let args: ClickArgs = parse(arguments)?;
            computer
                .input(
                    owner,
                    InputAction::Click {
                        x: args.x,
                        y: args.y,
                        button: button(args.button)?,
                        clicks: args.clicks.unwrap_or(1),
                    },
                )
                .await
        }
        DRAG_TOOL => {
            let args: DragArgs = parse(arguments)?;
            computer
                .input(
                    owner,
                    InputAction::Drag {
                        start_x: args.start_x,
                        start_y: args.start_y,
                        x: args.x,
                        y: args.y,
                        button: button(args.button)?,
                    },
                )
                .await
        }
        KEY_TOOL => {
            let args: KeyArgs = parse(arguments)?;
            computer
                .input(owner, InputAction::Key { keys: args.keys })
                .await
        }
        TYPE_TOOL => {
            let args: TypeArgs = parse(arguments)?;
            computer
                .input(owner, InputAction::Type { text: args.text })
                .await
        }
        SCROLL_TOOL => {
            let args: ScrollArgs = parse(arguments)?;
            computer
                .input(
                    owner,
                    InputAction::Scroll {
                        x: args.x,
                        y: args.y,
                        delta_x: args.delta_x.unwrap_or(0),
                        delta_y: args.delta_y.unwrap_or(0),
                    },
                )
                .await
        }
        _ => Err(ComputerError::bad_request(format!(
            "unknown computer tool: {tool}"
        ))),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::computer::backend::DesktopBackend;
    use crate::computer::types::{Capture, MonitorInfo, WindowInfo};
    use std::sync::{Arc, Mutex};

    struct FakeDesktop {
        inputs: Mutex<Vec<InputAction>>,
    }

    impl DesktopBackend for FakeDesktop {
        fn monitors(&self) -> Result<Vec<MonitorInfo>, String> {
            Ok(vec![MonitorInfo {
                id: 1,
                name: "test".into(),
                x: 0,
                y: 0,
                width: 100,
                height: 100,
                scale_factor: 1.0,
                primary: true,
            }])
        }

        fn windows(&self) -> Result<Vec<WindowInfo>, String> {
            Ok(Vec::new())
        }

        fn capture(&self, _: Option<u32>, _: u32, _: u32, _: &str) -> Result<Capture, String> {
            Err("unused".into())
        }

        fn input(&self, action: InputAction) -> Result<Value, String> {
            self.inputs.lock().unwrap().push(action);
            Ok(json!({"ok": true}))
        }
    }

    #[tokio::test]
    async fn click_defaults_to_one_left_click() {
        let backend = Arc::new(FakeDesktop {
            inputs: Mutex::new(Vec::new()),
        });
        let computer = ComputerUse::with_backend(backend.clone());
        invoke(&computer, "owner", CLICK_TOOL, json!({"x": 4, "y": 5}))
            .await
            .unwrap();
        assert_eq!(
            backend.inputs.lock().unwrap()[0],
            InputAction::Click {
                x: 4,
                y: 5,
                button: MouseButton::Left,
                clicks: 1
            }
        );
    }

    #[tokio::test]
    async fn release_frees_the_desktop() {
        let backend = Arc::new(FakeDesktop {
            inputs: Mutex::new(Vec::new()),
        });
        let computer = ComputerUse::with_backend(backend);
        invoke(&computer, "one", MOVE_TOOL, json!({"x": 1, "y": 2}))
            .await
            .unwrap();
        assert!(invoke(&computer, "two", MOVE_TOOL, json!({"x": 1, "y": 2}))
            .await
            .is_err());
        invoke(&computer, "one", RELEASE_TOOL, json!({}))
            .await
            .unwrap();
        invoke(&computer, "two", MOVE_TOOL, json!({"x": 1, "y": 2}))
            .await
            .unwrap();
    }

    #[test]
    fn computer_tool_names_are_recognized() {
        assert!(is_computer_tool(SCREENSHOT_TOOL));
        assert!(is_computer_tool(RELEASE_TOOL));
        assert!(!is_computer_tool("devinorium_thread_list"));
    }
}
