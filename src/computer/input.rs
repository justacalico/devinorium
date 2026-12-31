use enigo::{Axis, Button, Direction, Enigo, Key, Keyboard, Mouse, Settings};

#[cfg(not(target_os = "windows"))]
use enigo::Coordinate;

use super::types::{InputAction, MouseButton};

const MAX_TYPE_CHARS: usize = 16 * 1024;
const MAX_COMBO_KEYS: usize = 8;
const COORDINATE_LIMIT: i32 = 100_000;
const SCROLL_LIMIT: i32 = 120;

pub fn validate_action(action: &InputAction) -> Result<(), String> {
    let coordinates = match action {
        InputAction::Move { x, y } => vec![*x, *y],
        InputAction::Click { x, y, clicks, .. } => {
            if *clicks == 0 || *clicks > 3 {
                return Err("clicks must be between 1 and 3".into());
            }
            vec![*x, *y]
        }
        InputAction::Drag {
            start_x,
            start_y,
            x,
            y,
            ..
        } => vec![*start_x, *start_y, *x, *y],
        InputAction::Scroll {
            x,
            y,
            delta_x,
            delta_y,
        } => {
            if delta_x.unsigned_abs() > SCROLL_LIMIT as u32
                || delta_y.unsigned_abs() > SCROLL_LIMIT as u32
            {
                return Err(format!("scroll deltas must be within +/-{SCROLL_LIMIT}"));
            }
            if delta_x == &0 && delta_y == &0 {
                return Err("at least one scroll delta must be non-zero".into());
            }
            if x.is_some() != y.is_some() {
                return Err("scroll coordinates need both x and y".into());
            }
            [x, y].into_iter().flatten().copied().collect()
        }
        InputAction::Key { keys } => {
            if keys.is_empty() || keys.len() > MAX_COMBO_KEYS {
                return Err("keys must contain between 1 and 8 entries".into());
            }
            for key in keys {
                parse_key(key)?;
            }
            return Ok(());
        }
        InputAction::Type { text } => {
            if text.is_empty() || text.chars().count() > MAX_TYPE_CHARS {
                return Err("text must contain between 1 and 16384 characters".into());
            }
            if text.contains('\0') {
                return Err("text cannot contain NUL bytes".into());
            }
            return Ok(());
        }
    };
    if coordinates
        .iter()
        .any(|v| v.unsigned_abs() > COORDINATE_LIMIT as u32)
    {
        return Err("coordinates are outside the supported desktop range".into());
    }
    Ok(())
}

fn parse_key(key: &str) -> Result<Key, String> {
    let normalized = key.trim().to_ascii_lowercase().replace(['-', '_'], "");
    if normalized.len() == 1 {
        let c = normalized.chars().next().unwrap();
        if c.is_ascii_alphanumeric() {
            return Ok(Key::Unicode(c));
        }
    }
    match normalized.as_str() {
        "ctrl" | "control" => Ok(Key::Control),
        "alt" | "option" => Ok(Key::Alt),
        "shift" => Ok(Key::Shift),
        "meta" | "cmd" | "command" | "super" | "win" | "windows" => Ok(Key::Meta),
        "enter" | "return" => Ok(Key::Return),
        "tab" => Ok(Key::Tab),
        "space" => Ok(Key::Space),
        "backspace" => Ok(Key::Backspace),
        "delete" | "del" => Ok(Key::Delete),
        "escape" | "esc" => Ok(Key::Escape),
        "up" | "uparrow" => Ok(Key::UpArrow),
        "down" | "downarrow" => Ok(Key::DownArrow),
        "left" | "leftarrow" => Ok(Key::LeftArrow),
        "right" | "rightarrow" => Ok(Key::RightArrow),
        "home" => Ok(Key::Home),
        "end" => Ok(Key::End),
        "pageup" => Ok(Key::PageUp),
        "pagedown" => Ok(Key::PageDown),
        "capslock" => Ok(Key::CapsLock),
        "help" => Ok(Key::Help),
        "add" | "plus" => Ok(Key::Add),
        "subtract" | "minus" => Ok(Key::Subtract),
        "multiply" => Ok(Key::Multiply),
        "divide" => Ok(Key::Divide),
        "decimal" => Ok(Key::Decimal),
        value => {
            if let Some(number) = value.strip_prefix('f').and_then(|v| v.parse::<u8>().ok()) {
                return match number {
                    1 => Ok(Key::F1),
                    2 => Ok(Key::F2),
                    3 => Ok(Key::F3),
                    4 => Ok(Key::F4),
                    5 => Ok(Key::F5),
                    6 => Ok(Key::F6),
                    7 => Ok(Key::F7),
                    8 => Ok(Key::F8),
                    9 => Ok(Key::F9),
                    10 => Ok(Key::F10),
                    11 => Ok(Key::F11),
                    12 => Ok(Key::F12),
                    13 => Ok(Key::F13),
                    14 => Ok(Key::F14),
                    15 => Ok(Key::F15),
                    16 => Ok(Key::F16),
                    17 => Ok(Key::F17),
                    18 => Ok(Key::F18),
                    19 => Ok(Key::F19),
                    20 => Ok(Key::F20),
                    _ => Err(format!("unsupported key: {key}")),
                };
            }
            Err(format!("unsupported key: {key}"))
        }
    }
}

fn enigo_button(button: &MouseButton) -> Button {
    match button {
        MouseButton::Left => Button::Left,
        MouseButton::Middle => Button::Middle,
        MouseButton::Right => Button::Right,
    }
}

#[cfg(target_os = "windows")]
fn move_pointer(_: &mut Enigo, x: i32, y: i32) -> Result<(), String> {
    let moved = unsafe { windows_sys::Win32::UI::WindowsAndMessaging::SetCursorPos(x, y) };
    if moved == 0 {
        return Err("could not move the pointer".into());
    }
    Ok(())
}

#[cfg(not(target_os = "windows"))]
fn move_pointer(enigo: &mut Enigo, x: i32, y: i32) -> Result<(), String> {
    enigo
        .move_mouse(x, y, Coordinate::Abs)
        .map_err(|e| e.to_string())
}

pub(crate) fn ensure_dpi_awareness() {
    #[cfg(target_os = "windows")]
    {
        static DPI_AWARENESS: std::sync::Once = std::sync::Once::new();
        DPI_AWARENESS.call_once(|| {
            let _ = enigo::set_dpi_awareness();
        });
    }
}

#[cfg(target_os = "linux")]
fn linux_settings_attempts() -> Vec<Settings> {
    let x11 = Settings {
        wayland_display: Some("devinorium-disabled-wayland".into()),
        ..Settings::default()
    };
    let wayland = Settings {
        x11_display: Some("devinorium-disabled-x11".into()),
        ..Settings::default()
    };
    vec![x11, wayland]
}

#[cfg(target_os = "linux")]
fn connect() -> Result<Enigo, String> {
    ensure_dpi_awareness();
    let mut error = String::new();
    for settings in linux_settings_attempts() {
        match Enigo::new(&settings) {
            Ok(enigo) => return Ok(enigo),
            Err(e) => error = e.to_string(),
        }
    }
    Err(format!("desktop input is unavailable: {error}"))
}

#[cfg(not(target_os = "linux"))]
fn connect() -> Result<Enigo, String> {
    ensure_dpi_awareness();
    Enigo::new(&Settings::default()).map_err(|e| format!("desktop input is unavailable: {e}"))
}

fn press_combo(enigo: &mut Enigo, keys: &[String]) -> Result<(), String> {
    let parsed = keys
        .iter()
        .map(|k| parse_key(k))
        .collect::<Result<Vec<_>, _>>()?;
    if parsed.len() == 1 {
        return enigo
            .key(parsed[0], Direction::Click)
            .map_err(|e| e.to_string());
    }
    let mut pressed = Vec::new();
    for key in &parsed[..parsed.len() - 1] {
        if let Err(e) = enigo.key(*key, Direction::Press) {
            for held in pressed.iter().rev() {
                let _ = enigo.key(*held, Direction::Release);
            }
            return Err(e.to_string());
        }
        pressed.push(*key);
    }
    let result = enigo.key(parsed[parsed.len() - 1], Direction::Click);
    for held in pressed.iter().rev() {
        let _ = enigo.key(*held, Direction::Release);
    }
    result.map_err(|e| e.to_string())
}

pub fn perform(action: InputAction) -> Result<serde_json::Value, String> {
    validate_action(&action)?;
    let mut enigo = connect()?;
    match action {
        InputAction::Move { x, y } => {
            move_pointer(&mut enigo, x, y)?;
        }
        InputAction::Click {
            x,
            y,
            button,
            clicks,
        } => {
            move_pointer(&mut enigo, x, y)?;
            let button = enigo_button(&button);
            for _ in 0..clicks {
                enigo
                    .button(button, Direction::Click)
                    .map_err(|e| e.to_string())?;
            }
        }
        InputAction::Drag {
            start_x,
            start_y,
            x,
            y,
            button,
        } => {
            let button = enigo_button(&button);
            move_pointer(&mut enigo, start_x, start_y)?;
            enigo
                .button(button, Direction::Press)
                .map_err(|e| e.to_string())?;
            let moved = move_pointer(&mut enigo, x, y);
            let released = enigo.button(button, Direction::Release);
            moved.map_err(|e| e.to_string())?;
            released.map_err(|e| e.to_string())?;
        }
        InputAction::Key { keys } => press_combo(&mut enigo, &keys)?,
        InputAction::Type { text } => enigo.text(&text).map_err(|e| e.to_string())?,
        InputAction::Scroll {
            x,
            y,
            delta_x,
            delta_y,
        } => {
            if let (Some(x), Some(y)) = (x, y) {
                move_pointer(&mut enigo, x, y)?;
            }
            if delta_y != 0 {
                enigo
                    .scroll(delta_y, Axis::Vertical)
                    .map_err(|e| e.to_string())?;
            }
            if delta_x != 0 {
                enigo
                    .scroll(delta_x, Axis::Horizontal)
                    .map_err(|e| e.to_string())?;
            }
        }
    }
    let (x, y) = enigo.location().unwrap_or((0, 0));
    Ok(serde_json::json!({"ok": true, "position": {"x": x, "y": y}}))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn key_names_parse_cross_platform_aliases() {
        assert_eq!(parse_key("ctrl").unwrap(), Key::Control);
        assert_eq!(parse_key("cmd").unwrap(), Key::Meta);
        assert_eq!(parse_key("enter").unwrap(), Key::Return);
        assert_eq!(parse_key("f5").unwrap(), Key::F5);
        assert_eq!(parse_key("a").unwrap(), Key::Unicode('a'));
        assert!(parse_key("not-a-key").is_err());
    }

    #[cfg(target_os = "linux")]
    #[test]
    fn linux_input_attempts_use_one_backend_at_a_time() {
        let attempts = linux_settings_attempts();
        assert_eq!(attempts.len(), 2);
        assert_eq!(attempts[0].x11_display, None);
        assert_eq!(
            attempts[0].wayland_display.as_deref(),
            Some("devinorium-disabled-wayland")
        );
        assert_eq!(
            attempts[1].x11_display.as_deref(),
            Some("devinorium-disabled-x11")
        );
        assert_eq!(attempts[1].wayland_display, None);
    }

    #[test]
    fn validation_rejects_dangerous_or_useless_input() {
        assert!(validate_action(&InputAction::Type { text: "".into() }).is_err());
        assert!(validate_action(&InputAction::Type {
            text: "bad\0".into()
        })
        .is_err());
        assert!(validate_action(&InputAction::Key { keys: vec![] }).is_err());
        assert!(validate_action(&InputAction::Scroll {
            x: None,
            y: None,
            delta_x: 0,
            delta_y: 0
        })
        .is_err());
        assert!(validate_action(&InputAction::Scroll {
            x: Some(1),
            y: None,
            delta_x: 0,
            delta_y: 1
        })
        .is_err());
        assert!(validate_action(&InputAction::Click {
            x: 0,
            y: 0,
            button: MouseButton::Left,
            clicks: 4
        })
        .is_err());
    }

    #[test]
    fn validation_accepts_negative_multi_monitor_coordinates() {
        assert!(validate_action(&InputAction::Move { x: -1200, y: 300 }).is_ok());
    }

    #[test]
    fn validation_handles_minimum_integer_without_overflow() {
        assert!(validate_action(&InputAction::Move { x: i32::MIN, y: 0 }).is_err());
        assert!(validate_action(&InputAction::Scroll {
            x: None,
            y: None,
            delta_x: i32::MIN,
            delta_y: 1
        })
        .is_err());
    }
}
