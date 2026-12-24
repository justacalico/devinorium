use std::str::FromStr;
use std::sync::Arc;
use std::time::Duration;

use chromiumoxide::cdp::browser_protocol::input::{
    DispatchKeyEventParams, DispatchKeyEventType, DispatchMouseEventParams,
    DispatchMouseEventPointerType, DispatchMouseEventType, MouseButton,
};
use chromiumoxide::cdp::browser_protocol::page::StopLoadingParams;
use chromiumoxide::Page;
use serde_json::Value;

use super::action::{check_nav_target, validate_url};
use super::shared::SharedBrowser;

const OP_TIMEOUT: Duration = Duration::from_secs(10);
const HISTORY_SETTLE: Duration = Duration::from_millis(800);
const MAX_COORDINATE: f64 = 20_000.0;
const MAX_WHEEL_DELTA: f64 = 20_000.0;

pub type Shared = Arc<tokio::sync::Mutex<SharedBrowser>>;

fn string<'a>(msg: &'a Value, key: &str) -> Option<&'a str> {
    msg.get(key).and_then(Value::as_str)
}

fn number(msg: &Value, key: &str) -> Option<f64> {
    msg.get(key).and_then(Value::as_f64)
}

fn integer(msg: &Value, key: &str) -> Option<i64> {
    msg.get(key).and_then(Value::as_i64)
}

fn modifiers(msg: &Value) -> Option<i64> {
    if let Some(value) = integer(msg, "modifiers") {
        return Some(value);
    }
    let mut bits = 0i64;
    if msg.get("alt").and_then(Value::as_bool) == Some(true) {
        bits |= 1;
    }
    if msg.get("ctrl").and_then(Value::as_bool) == Some(true) {
        bits |= 2;
    }
    if msg.get("meta").and_then(Value::as_bool) == Some(true) {
        bits |= 4;
    }
    if msg.get("shift").and_then(Value::as_bool) == Some(true) {
        bits |= 8;
    }
    (bits != 0).then_some(bits)
}

fn clamped_coordinate(msg: &Value, key: &str) -> Result<f64, String> {
    let value = number(msg, key).ok_or_else(|| format!("missing `{key}`"))?;
    if !value.is_finite() || value.abs() > MAX_COORDINATE {
        return Err(format!("`{key}` is outside the viewport"));
    }
    Ok(value.max(0.0))
}

async fn checked_url(raw: &str) -> Result<String, String> {
    let url = validate_url(raw)?;
    check_nav_target(&url).await?;
    Ok(url)
}

async fn page_for(shared: &Shared, msg: &Value) -> Result<Page, String> {
    let browser = shared.lock().await;
    match string(msg, "tab_id") {
        Some(id) => browser
            .page(id)
            .ok_or_else(|| "browser tab not found".into()),
        None => browser
            .active_page()
            .ok_or_else(|| "the browser has no open tabs".into()),
    }
}

async fn guard_landing(page: &Page) -> Result<(), String> {
    let Ok(Some(url)) = page.url().await else {
        return Err("could not verify the current page url".to_string());
    };
    if url.starts_with("about:") || url.starts_with("chrome") {
        return Ok(());
    }
    if let Err(error) = check_nav_target(&url).await {
        let _ = page.goto("about:blank".to_string()).await;
        return Err(error);
    }
    Ok(())
}

async fn navigate_page(page: &Page, raw: &str) -> Result<(), String> {
    let url = checked_url(raw).await?;
    tokio::time::timeout(OP_TIMEOUT, page.goto(url))
        .await
        .map_err(|_| "navigation timed out".to_string())?
        .map_err(|e| format!("navigation failed: {e}"))?;
    guard_landing(page).await
}

fn mouse_button(value: Option<&str>, pressed: bool) -> MouseButton {
    if !pressed {
        return MouseButton::None;
    }
    value
        .and_then(|button| MouseButton::from_str(button).ok())
        .unwrap_or(MouseButton::Left)
}

async fn mouse(page: &Page, msg: &Value) -> Result<(), String> {
    let event_type = match string(msg, "event_type").unwrap_or("") {
        "down" => DispatchMouseEventType::MousePressed,
        "up" => DispatchMouseEventType::MouseReleased,
        "move" => DispatchMouseEventType::MouseMoved,
        "wheel" => DispatchMouseEventType::MouseWheel,
        other => return Err(format!("unknown mouse event `{other}`")),
    };
    let x = clamped_coordinate(msg, "x")?;
    let y = clamped_coordinate(msg, "y")?;
    let pressed = matches!(
        event_type,
        DispatchMouseEventType::MousePressed | DispatchMouseEventType::MouseReleased
    );
    let mut params = DispatchMouseEventParams::new(event_type, x, y);
    params.button = Some(mouse_button(string(msg, "button"), pressed));
    params.buttons = integer(msg, "buttons");
    params.click_count = Some(if pressed {
        integer(msg, "click_count").unwrap_or(1).clamp(1, 4)
    } else {
        0
    });
    params.modifiers = modifiers(msg);
    params.pointer_type = Some(DispatchMouseEventPointerType::Mouse);
    if matches!(params.r#type, DispatchMouseEventType::MouseWheel) {
        let dx = number(msg, "delta_x").unwrap_or_default();
        let dy = number(msg, "delta_y").unwrap_or_default();
        if !dx.is_finite() || !dy.is_finite() {
            return Err("invalid wheel delta".into());
        }
        params.delta_x = Some(dx.clamp(-MAX_WHEEL_DELTA, MAX_WHEEL_DELTA));
        params.delta_y = Some(dy.clamp(-MAX_WHEEL_DELTA, MAX_WHEEL_DELTA));
    }
    tokio::time::timeout(OP_TIMEOUT, page.execute(params))
        .await
        .map_err(|_| "mouse input timed out".to_string())?
        .map_err(|e| format!("mouse input failed: {e}"))?;
    Ok(())
}

fn key_type(value: &str) -> Result<DispatchKeyEventType, String> {
    match value {
        "down" => Ok(DispatchKeyEventType::KeyDown),
        "up" => Ok(DispatchKeyEventType::KeyUp),
        "repeat" => Ok(DispatchKeyEventType::KeyDown),
        other => Err(format!("unknown key event `{other}`")),
    }
}

async fn key(page: &Page, msg: &Value) -> Result<(), String> {
    let event_name = string(msg, "event_type").unwrap_or("down");
    let event_type = key_type(event_name)?;
    let key_name = string(msg, "key").unwrap_or_default();
    if key_name.is_empty() || key_name.len() > 64 {
        return Err("invalid key".into());
    }
    let definition = chromiumoxide::keys::get_key_definition(key_name);
    let supplied_text = string(msg, "text").filter(|text| text.len() <= 4096);
    let mut params = DispatchKeyEventParams::builder();
    params = params
        .r#type(event_type.clone())
        .key(definition.map(|d| d.key).unwrap_or(key_name))
        .code(definition.map(|d| d.code).unwrap_or_default())
        .windows_virtual_key_code(definition.map(|d| d.key_code).unwrap_or_default())
        .native_virtual_key_code(definition.map(|d| d.key_code).unwrap_or_default())
        .auto_repeat(event_name == "repeat");
    if let Some(bits) = modifiers(msg) {
        params = params.modifiers(bits);
    }
    if matches!(event_type, DispatchKeyEventType::KeyDown) {
        let text = supplied_text.or(definition.and_then(|d| d.text)).or(
            if key_name.chars().count() == 1 {
                Some(key_name)
            } else {
                None
            },
        );
        if let Some(text) = text {
            params = params.text(text).unmodified_text(text);
        } else {
            params = params.r#type(DispatchKeyEventType::RawKeyDown);
        }
    }
    tokio::time::timeout(OP_TIMEOUT, page.execute(params.build().unwrap()))
        .await
        .map_err(|_| "keyboard input timed out".to_string())?
        .map_err(|e| format!("keyboard input failed: {e}"))?;
    Ok(())
}

/// Apply one viewer command. Commands arrive through the feed token's
/// reverse channel; malformed or unknown input is dropped because there is
/// no request/response channel back to the viewer.
pub async fn handle(shared: Shared, text: &str) {
    if text.len() > 64 * 1024 {
        return;
    }
    let Ok(msg) = serde_json::from_str::<Value>(text) else {
        return;
    };
    if string(&msg, "type") != Some("command") {
        return;
    }
    let result = match string(&msg, "action").unwrap_or("") {
        "new_tab" => {
            let url = match string(&msg, "url") {
                Some(raw) if !raw.trim().is_empty() => Some(match checked_url(raw).await {
                    Ok(url) => url,
                    Err(_) => return,
                }),
                _ => None,
            };
            let mut browser = shared.lock().await;
            match browser.new_tab(url.as_deref()).await {
                Ok((_, page)) => guard_landing(&page).await,
                Err(error) => Err(error),
            }
        }
        "close_tab" => {
            let mut browser = shared.lock().await;
            browser.close_tab(string(&msg, "tab_id")).await
        }
        "select_tab" => {
            let Some(tab_id) = string(&msg, "tab_id") else {
                return;
            };
            let mut browser = shared.lock().await;
            browser.select_tab(tab_id).await.map(|_| ())
        }
        "navigate" => {
            let Some(raw) = string(&msg, "url") else {
                return;
            };
            match page_for(&shared, &msg).await {
                Ok(page) => navigate_page(&page, raw).await,
                Err(e) => Err(e),
            }
        }
        "back" | "forward" => match page_for(&shared, &msg).await {
            Ok(page) => {
                let js = if string(&msg, "action") == Some("back") {
                    "history.back()"
                } else {
                    "history.forward()"
                };
                match page.evaluate(js).await {
                    Ok(_) => {
                        tokio::time::sleep(HISTORY_SETTLE).await;
                        guard_landing(&page).await
                    }
                    Err(e) => Err(format!("history navigation failed: {e}")),
                }
            }
            Err(e) => Err(e),
        },
        "reload" => match page_for(&shared, &msg).await {
            Ok(page) => match page.reload().await {
                Ok(_) => guard_landing(&page).await,
                Err(e) => Err(format!("reload failed: {e}")),
            },
            Err(e) => Err(e),
        },
        "stop" => match page_for(&shared, &msg).await {
            Ok(page) => page
                .execute(StopLoadingParams::default())
                .await
                .map(|_| ())
                .map_err(|e| format!("stop failed: {e}")),
            Err(e) => Err(e),
        },
        "mouse" => match page_for(&shared, &msg).await {
            Ok(page) => mouse(&page, &msg).await,
            Err(e) => Err(e),
        },
        "key" => match page_for(&shared, &msg).await {
            Ok(page) => key(&page, &msg).await,
            Err(e) => Err(e),
        },
        _ => return,
    };
    if let Err(error) = result {
        tracing::debug!(%error, "browser control command failed");
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn key_type_accepts_browser_events() {
        assert_eq!(key_type("down").unwrap(), DispatchKeyEventType::KeyDown);
        assert_eq!(key_type("up").unwrap(), DispatchKeyEventType::KeyUp);
        assert_eq!(key_type("repeat").unwrap(), DispatchKeyEventType::KeyDown);
        assert!(key_type("char").is_err());
    }

    #[test]
    fn mouse_buttons_default_to_left_only_for_presses() {
        assert_eq!(mouse_button(None, true), MouseButton::Left);
        assert_eq!(mouse_button(None, false), MouseButton::None);
        assert_eq!(mouse_button(Some("right"), true), MouseButton::Right);
    }

    #[test]
    fn boolean_modifiers_use_cdp_bits() {
        let msg = serde_json::json!({"ctrl": true, "shift": true});
        assert_eq!(modifiers(&msg), Some(10));
        assert_eq!(modifiers(&serde_json::json!({})), None);
    }

    #[test]
    fn coordinates_reject_infinite_values() {
        let msg = serde_json::json!({"x": f64::INFINITY, "y": 3.0});
        assert!(clamped_coordinate(&msg, "x").is_err());
        assert_eq!(clamped_coordinate(&msg, "y").unwrap(), 3.0);
    }
}
