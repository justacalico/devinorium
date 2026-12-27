use std::fs;

fn png_header(path: &str) -> (u32, u32, u8, u8) {
    let bytes = fs::read(path).unwrap_or_else(|err| panic!("failed to read {path}: {err}"));
    assert_eq!(&bytes[..8], b"\x89PNG\r\n\x1a\n", "{path} is not a PNG");
    (
        u32::from_be_bytes(bytes[16..20].try_into().unwrap()),
        u32::from_be_bytes(bytes[20..24].try_into().unwrap()),
        bytes[24],
        bytes[25],
    )
}

fn png_pixels(path: &str) -> (u32, Vec<u8>) {
    let file = fs::File::open(path).unwrap();
    let decoder = png::Decoder::new(std::io::BufReader::new(file));
    let mut reader = decoder.read_info().unwrap();
    let mut buf = vec![0; reader.output_buffer_size().unwrap()];
    let info = reader.next_frame(&mut buf).unwrap();
    buf.truncate(info.buffer_size());
    (info.width, buf)
}

#[test]
fn terra_crystal_vector_source_is_consistent() {
    let source = fs::read_to_string("icon.svg").expect("failed to read root icon");
    assert!(source.contains("#0F766E"));
    assert!(source.contains("#022C2B"));
    assert!(source.contains("M256 102L382 176V330L256 410L130 330V176L256 102Z"));
    assert!(source.contains("M256 162L320 250L256 350L192 250L256 162Z"));

    for path in ["landing/assets/icon.svg", "packaging/linux/devinorium.svg"] {
        assert_eq!(fs::read_to_string(path).unwrap(), source, "{path}");
    }
}

#[test]
fn generated_icons_have_expected_dimensions_and_alpha() {
    for (path, width, height, color_type) in [
        ("flutter/assets/icon.png", 1024, 1024, 6),
        ("flutter/web/favicon.png", 16, 16, 6),
        ("flutter/web/icons/Icon-192.png", 192, 192, 6),
        ("flutter/web/icons/Icon-512.png", 512, 512, 6),
        (
            "flutter/android/app/src/main/res/mipmap-xxxhdpi/ic_launcher.png",
            192,
            192,
            6,
        ),
        (
            "flutter/macos/Runner/Assets.xcassets/AppIcon.appiconset/app_icon_512.png",
            512,
            512,
            6,
        ),
    ] {
        assert_eq!(png_header(path), (width, height, 8, color_type), "{path}");
    }

    assert_eq!(
        png_header(
            "flutter/ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-1024x1024@1x.png"
        ),
        (1024, 1024, 8, 2),
        "iOS marketing icon must be opaque"
    );

    let ico = fs::read("flutter/windows/runner/resources/app_icon.ico").unwrap();
    assert_eq!(&ico[..4], &[0, 0, 1, 0]);
}

#[test]
fn master_icon_contains_the_terra_crystal_artwork() {
    let (width, pixels) = png_pixels("flutter/assets/icon.png");
    assert_eq!(width, 1024);

    let pixel = |x: u32, y: u32| {
        let offset = ((y * width + x) * 4) as usize;
        &pixels[offset..offset + 4]
    };

    let crystal = pixel(512, 460);
    assert_eq!(crystal[3], 255);
    assert!(crystal[1] > 200 && crystal[2] > 200 && crystal[0] < 180);

    let background = pixel(100, 100);
    assert_eq!(background[3], 255);
    assert!(background[1] > background[0] && background[2] > background[0]);
}
