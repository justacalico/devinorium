use image::{ImageEncoder, RgbaImage};
use xcap::{Monitor, Window};

use super::input;
use super::types::{Capture, InputAction, MonitorInfo, WindowInfo};

const MAX_SCREENSHOT_BYTES: usize = 2 * 1024 * 1024;

pub trait DesktopBackend: Send + Sync {
    fn monitors(&self) -> Result<Vec<MonitorInfo>, String>;
    fn windows(&self) -> Result<Vec<WindowInfo>, String>;
    fn capture(
        &self,
        monitor_id: Option<u32>,
        max_width: u32,
        max_height: u32,
        format: &str,
    ) -> Result<Capture, String>;
    fn input(&self, action: InputAction) -> Result<serde_json::Value, String>;
}

#[derive(Default)]
pub struct NativeDesktop;

fn monitor_info(monitor: &Monitor) -> MonitorInfo {
    MonitorInfo {
        id: monitor.id().unwrap_or(0),
        name: monitor.name().unwrap_or_default(),
        x: monitor.x().unwrap_or(0),
        y: monitor.y().unwrap_or(0),
        width: monitor.width().unwrap_or(0),
        height: monitor.height().unwrap_or(0),
        scale_factor: monitor.scale_factor().unwrap_or(1.0),
        primary: monitor.is_primary().unwrap_or(false),
    }
}

struct EncodedCapture {
    bytes: Vec<u8>,
    mime_type: String,
    width: u32,
    height: u32,
}

fn encode_once(
    captured: &RgbaImage,
    width: u32,
    height: u32,
    format: &str,
) -> Result<(Vec<u8>, String), String> {
    let resized = if width == captured.width() && height == captured.height() {
        captured.clone()
    } else {
        image::imageops::resize(
            captured,
            width,
            height,
            image::imageops::FilterType::Triangle,
        )
    };
    let mut bytes = Vec::new();
    let mime_type = if format == "png" {
        image::codecs::png::PngEncoder::new(&mut bytes)
            .write_image(
                resized.as_raw(),
                width,
                height,
                image::ExtendedColorType::Rgba8,
            )
            .map_err(|e| format!("could not encode screenshot: {e}"))?;
        "image/png"
    } else {
        let rgb = image::DynamicImage::ImageRgba8(resized).to_rgb8();
        image::codecs::jpeg::JpegEncoder::new_with_quality(&mut bytes, 72)
            .encode_image(&rgb)
            .map_err(|e| format!("could not encode screenshot: {e}"))?;
        "image/jpeg"
    };
    Ok((bytes, mime_type.to_string()))
}

fn encode_capture(
    captured: &RgbaImage,
    max_width: u32,
    max_height: u32,
    format: &str,
) -> Result<EncodedCapture, String> {
    let scale = (max_width as f32 / captured.width() as f32)
        .min(max_height as f32 / captured.height() as f32)
        .min(1.0);
    let mut width = ((captured.width() as f32) * scale).round().max(1.0) as u32;
    let mut height = ((captured.height() as f32) * scale).round().max(1.0) as u32;
    loop {
        let (bytes, mime_type) = encode_once(captured, width, height, format)?;
        if bytes.len() <= MAX_SCREENSHOT_BYTES || (width <= 64 && height <= 64) {
            return Ok(EncodedCapture {
                bytes,
                mime_type,
                width,
                height,
            });
        }
        width = (width / 2).max(1);
        height = (height / 2).max(1);
    }
}

fn desktop_uses_logical_coordinates() -> bool {
    if cfg!(target_os = "macos") {
        return true;
    }
    if !cfg!(target_os = "linux") {
        return false;
    }
    std::env::var_os("WAYLAND_DISPLAY").is_some()
        || std::env::var("XDG_SESSION_TYPE").is_ok_and(|v| v == "wayland")
}

fn input_space_capture(captured: RgbaImage, monitor: &MonitorInfo) -> RgbaImage {
    if !desktop_uses_logical_coordinates() || monitor.width == 0 || monitor.height == 0 {
        return captured;
    }
    if captured.width() == monitor.width && captured.height() == monitor.height {
        return captured;
    }
    image::imageops::resize(
        &captured,
        monitor.width,
        monitor.height,
        image::imageops::FilterType::Triangle,
    )
}

impl DesktopBackend for NativeDesktop {
    fn monitors(&self) -> Result<Vec<MonitorInfo>, String> {
        input::ensure_dpi_awareness();
        Monitor::all()
            .map(|monitors| monitors.iter().map(monitor_info).collect())
            .map_err(|e| format!("desktop monitors are unavailable: {e}"))
    }

    fn windows(&self) -> Result<Vec<WindowInfo>, String> {
        input::ensure_dpi_awareness();
        let windows = Window::all().map_err(|e| format!("desktop windows are unavailable: {e}"))?;
        Ok(windows
            .iter()
            .take(100)
            .map(|window| WindowInfo {
                id: window.id().unwrap_or(0),
                pid: window.pid().unwrap_or(0),
                app_name: window.app_name().unwrap_or_default(),
                title: window.title().unwrap_or_default(),
                x: window.x().unwrap_or(0),
                y: window.y().unwrap_or(0),
                width: window.width().unwrap_or(0),
                height: window.height().unwrap_or(0),
                focused: window.is_focused().unwrap_or(false),
                minimized: window.is_minimized().unwrap_or(false),
                maximized: window.is_maximized().unwrap_or(false),
                monitor_id: window.current_monitor().ok().and_then(|m| m.id().ok()),
            })
            .collect())
    }

    fn capture(
        &self,
        monitor_id: Option<u32>,
        max_width: u32,
        max_height: u32,
        format: &str,
    ) -> Result<Capture, String> {
        input::ensure_dpi_awareness();
        let monitors =
            Monitor::all().map_err(|e| format!("desktop monitors are unavailable: {e}"))?;
        let monitor = match monitor_id {
            Some(id) => monitors
                .into_iter()
                .find(|monitor| monitor.id().ok() == Some(id))
                .ok_or_else(|| format!("monitor {id} was not found"))?,
            None => {
                let all = monitors;
                let primary = all.iter().position(|m| m.is_primary().unwrap_or(false));
                match primary {
                    Some(index) => all.into_iter().nth(index).unwrap(),
                    None => all
                        .into_iter()
                        .next()
                        .ok_or_else(|| "no desktop monitor was found".to_string())?,
                }
            }
        };
        let info = monitor_info(&monitor);
        let captured = monitor
            .capture_image()
            .map_err(|e| format!("screenshot failed: {e}"))?;
        let captured = input_space_capture(captured, &info);
        let coordinate_width = captured.width();
        let coordinate_height = captured.height();
        let encoded = encode_capture(&captured, max_width, max_height, format)?;
        Ok(Capture {
            bytes: encoded.bytes,
            mime_type: encoded.mime_type,
            width: encoded.width,
            height: encoded.height,
            coordinate_width,
            coordinate_height,
            monitor: info,
        })
    }

    fn input(&self, action: InputAction) -> Result<serde_json::Value, String> {
        input::perform(action)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn noise_image(width: u32, height: u32) -> RgbaImage {
        let mut state = 0x9e3779b9u32;
        RgbaImage::from_fn(width, height, |_, _| {
            state ^= state << 13;
            state ^= state >> 17;
            state ^= state << 5;
            image::Rgba([state as u8, (state >> 8) as u8, (state >> 16) as u8, 255])
        })
    }

    #[test]
    fn screenshots_scale_to_the_requested_box() {
        let image = noise_image(2000, 1000);
        let encoded = encode_capture(&image, 1280, 720, "jpeg").unwrap();
        assert_eq!((encoded.width, encoded.height), (1280, 640));
        assert_eq!(encoded.mime_type, "image/jpeg");
    }

    #[test]
    fn large_png_screenshots_shrink_to_the_byte_cap() {
        let image = noise_image(1280, 1280);
        let encoded = encode_capture(&image, 1280, 1280, "png").unwrap();
        assert!(encoded.bytes.len() <= MAX_SCREENSHOT_BYTES);
        assert!(encoded.width < 1280);
    }
}
