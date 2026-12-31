use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Serialize, PartialEq)]
pub struct MonitorInfo {
    pub id: u32,
    pub name: String,
    pub x: i32,
    pub y: i32,
    pub width: u32,
    pub height: u32,
    pub scale_factor: f32,
    pub primary: bool,
}

#[derive(Debug, Clone, Serialize, PartialEq)]
pub struct WindowInfo {
    pub id: u32,
    pub pid: u32,
    pub app_name: String,
    pub title: String,
    pub x: i32,
    pub y: i32,
    pub width: u32,
    pub height: u32,
    pub focused: bool,
    pub minimized: bool,
    pub maximized: bool,
    pub monitor_id: Option<u32>,
}

#[derive(Debug, Clone, PartialEq)]
pub struct Capture {
    pub bytes: Vec<u8>,
    pub mime_type: String,
    pub width: u32,
    pub height: u32,
    pub coordinate_width: u32,
    pub coordinate_height: u32,
    pub monitor: MonitorInfo,
}

#[derive(Debug, Clone, PartialEq)]
pub enum MouseButton {
    Left,
    Middle,
    Right,
}

#[derive(Debug, Clone, PartialEq)]
pub enum InputAction {
    Move {
        x: i32,
        y: i32,
    },
    Click {
        x: i32,
        y: i32,
        button: MouseButton,
        clicks: u8,
    },
    Drag {
        start_x: i32,
        start_y: i32,
        x: i32,
        y: i32,
        button: MouseButton,
    },
    Key {
        keys: Vec<String>,
    },
    Type {
        text: String,
    },
    Scroll {
        x: Option<i32>,
        y: Option<i32>,
        delta_x: i32,
        delta_y: i32,
    },
}

#[derive(Debug, Deserialize)]
pub struct ScreenshotArgs {
    pub monitor_id: Option<u32>,
    pub max_width: Option<u32>,
    pub max_height: Option<u32>,
    pub format: Option<String>,
}

#[derive(Debug, Deserialize)]
pub struct PointArgs {
    pub x: i32,
    pub y: i32,
}

#[derive(Debug, Deserialize)]
pub struct ClickArgs {
    pub x: i32,
    pub y: i32,
    pub button: Option<String>,
    pub clicks: Option<u8>,
}

#[derive(Debug, Deserialize)]
pub struct DragArgs {
    pub start_x: i32,
    pub start_y: i32,
    pub x: i32,
    pub y: i32,
    pub button: Option<String>,
}

#[derive(Debug, Deserialize)]
pub struct KeyArgs {
    pub keys: Vec<String>,
}

#[derive(Debug, Deserialize)]
pub struct TypeArgs {
    pub text: String,
}

#[derive(Debug, Deserialize)]
pub struct ScrollArgs {
    pub x: Option<i32>,
    pub y: Option<i32>,
    pub delta_x: Option<i32>,
    pub delta_y: Option<i32>,
}
