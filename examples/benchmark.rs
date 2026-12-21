//! Reproducible local file measurements. No network or user media.
#[cfg(not(unix))]
fn main() {
    eprintln!("The file benchmark requires macOS and the tools listed in docs/PERFORMANCE.md");
}

#[cfg(unix)]
fn main() {
    use std::{fs, io::Cursor, path::Path, process::Command, time::Instant};
    use wink_transfer::{compress_file, decompress_file};

    fn decode(bytes: &[u8]) -> (png::OutputInfo, Vec<u8>) {
        let mut reader = png::Decoder::new(Cursor::new(bytes)).read_info().unwrap();
        let mut pixels = vec![0; reader.output_buffer_size().unwrap()];
        let info = reader.next_frame(&mut pixels).unwrap();
        (info, pixels)
    }

    let tmp = tempfile::tempdir().unwrap();
    let dir = tmp.path().canonicalize().unwrap();
    for script in ["benchmark-images.sh", "benchmark-av.sh"] {
        let path = Path::new(env!("CARGO_MANIFEST_DIR"))
            .join("examples")
            .join(script);
        assert!(Command::new("sh")
            .arg(path)
            .arg(&dir)
            .stdout(std::process::Stdio::null())
            .status()
            .unwrap()
            .success());
    }
    images(&dir);
    println!("file,source_bytes,packet_bytes,saved_pct,compress_ms,restore_ms,wire_codec");
    for (kind, name) in [
        (1, "color.png"),
        (1, "alpha.png"),
        (1, "frame.png"),
        (1, "gradient.png"),
        (4, "frame.jpg"),
        (5, "frame.heic"),
        (6, "frame.webp"),
        (2, "music.m4a"),
        (7, "note.wav"),
        (3, "clip.mp4"),
        (8, "clip.mov"),
        (3, "clip.mp4 + narration.m4a"),
    ] {
        let (main, side) = name
            .split_once(" + ")
            .map_or((name, None), |(main, audio)| (main, Some(dir.join(audio))));
        let source = dir.join(main);
        let audio = side.as_ref().map(|file| fs::read(file).unwrap());
        let input = fs::read(&source).unwrap();
        let size = input.len() + audio.as_ref().map_or(0, Vec::len);
        assert!(size > 10_000_000, "{name} must exceed 10 MB");
        let original = (kind == 1).then(|| decode(&input));
        let packet = dir.join("packet");
        let output = dir.join("out");
        let mut pack = vec![];
        let mut restore = vec![];
        let mut first = None;
        for i in 0..6 {
            let start = Instant::now();
            compress_file(kind, &source, side.as_deref(), &packet).unwrap();
            let elapsed = start.elapsed();
            let start = Instant::now();
            let restored_kind = decompress_file(&packet, &output).unwrap();
            let decoded = start.elapsed();
            if i > 0 {
                pack.push(elapsed);
                restore.push(decoded);
            }
            assert_eq!(restored_kind, kind);
            let restored = fs::read(output.join("main")).unwrap();
            if let Some((before, pixels)) = &original {
                let (after, result) = decode(&restored);
                assert_eq!(
                    (after.width, after.height, after.color_type, after.bit_depth),
                    (
                        before.width,
                        before.height,
                        before.color_type,
                        before.bit_depth
                    )
                );
                assert_eq!(&result, pixels);
            } else {
                assert_eq!(restored, input);
            }
            if let Some(sound) = &audio {
                assert_eq!(&fs::read(output.join("audio")).unwrap(), sound);
            }
            let bytes = fs::read(&packet).unwrap();
            assert_eq!(first.get_or_insert_with(|| bytes.clone()), &bytes);
            fs::remove_dir_all(&output).unwrap();
            fs::remove_file(&packet).unwrap();
        }
        pack.sort();
        restore.sort();
        let bytes = first.unwrap();
        println!(
            "{name},{},{},{:.5},{:.3},{:.3},{}",
            size,
            bytes.len(),
            100.0 * (1.0 - bytes.len() as f64 / size as f64),
            pack[2].as_secs_f64() * 1000.0,
            restore[2].as_secs_f64() * 1000.0,
            bytes[5]
        );
    }
}

#[cfg(unix)]
fn images(dir: &std::path::Path) {
    // A shaded color chart with deterministic, spatially varying grain.
    for (name, width, height, depth, color) in [
        (
            "frame.png",
            4096,
            2304,
            png::BitDepth::Eight,
            png::ColorType::Rgb,
        ),
        (
            "gradient.png",
            1920,
            1080,
            png::BitDepth::Sixteen,
            png::ColorType::Rgba,
        ),
        (
            "alpha.png",
            2400,
            1680,
            png::BitDepth::Eight,
            png::ColorType::Rgba,
        ),
        (
            "color.png",
            2688,
            1920,
            png::BitDepth::Eight,
            png::ColorType::Rgb,
        ),
    ] {
        let mut state = 0x1234_5678u32;
        let mut noise = || {
            state ^= state << 13;
            state ^= state >> 17;
            state ^= state << 5;
            (state & 255) as u16
        };
        let mut pixels = Vec::new();
        for y in 0..height {
            for x in 0..width {
                let base = [
                    x * 128 / width,
                    y * 128 / height,
                    (x + y) * 128 / (width + height),
                ];
                let grain = noise() & 127;
                for (index, channel) in base.into_iter().enumerate() {
                    if depth == png::BitDepth::Eight {
                        let offset = if name != "frame.png" && index == 2 {
                            noise() & 127
                        } else {
                            grain
                        };
                        pixels.push((channel as u16 + offset) as u8);
                    } else {
                        pixels.extend(((channel as u16 * 512) + noise()).to_be_bytes());
                    }
                }
                if depth == png::BitDepth::Sixteen {
                    pixels.extend((u16::MAX - noise()).to_be_bytes());
                } else if color == png::ColorType::Rgba {
                    pixels.push((1 + x * 254 / width) as u8);
                }
            }
        }
        let mut encoder = png::Encoder::new(
            std::fs::File::create(dir.join(name)).unwrap(),
            width,
            height,
        );
        encoder.set_color(color);
        encoder.set_depth(depth);
        encoder
            .write_header()
            .unwrap()
            .write_image_data(&pixels)
            .unwrap();
    }
}
