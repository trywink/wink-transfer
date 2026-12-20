//! Reproducible local file measurements. No network or user media.
#[cfg(not(unix))]
fn main() {
    eprintln!("The file benchmark requires macOS and the tools listed in docs/PERFORMANCE.md");
}

#[cfg(unix)]
fn main() {
    use std::{fs, io::Cursor, path::Path, process::Command, time::Instant};
    use wink_transfer::{compress_file, decompress_file};

    fn run(dir: &Path, command: &str, args: &[&str]) -> Vec<u8> {
        let out = Command::new(command)
            .args(args)
            .current_dir(dir)
            .output()
            .unwrap_or_else(|e| panic!("{command}: {e}"));
        assert!(
            out.status.success(),
            "{command}: {}",
            String::from_utf8_lossy(&out.stderr)
        );
        out.stdout
    }
    let tmp = tempfile::tempdir().unwrap();
    let dir = tmp.path().canonicalize().unwrap();
    let ff = |args: &[&str]| run(&dir, "ffmpeg", args);
    let rgb = ff(&[
        "-f",
        "lavfi",
        "-i",
        "testsrc2=size=1280x720",
        "-frames:v",
        "1",
        "-pix_fmt",
        "rgb24",
        "-f",
        "rawvideo",
        "-",
    ]);
    let mut png = png::Encoder::new(fs::File::create(dir.join("frame.png")).unwrap(), 1280, 720);
    png.set_color(png::ColorType::Rgb);
    png.set_depth(png::BitDepth::Eight);
    png.write_header().unwrap().write_image_data(&rgb).unwrap();
    ff(&["-i", "frame.png", "-q:v", "3", "frame.jpg"]);
    run(
        &dir,
        "sips",
        &["-s", "format", "heic", "frame.png", "--out", "frame.heic"],
    );
    run(
        &dir,
        "cwebp",
        &["-q", "80", "frame.png", "-o", "frame.webp"],
    );
    ff(&[
        "-f",
        "lavfi",
        "-i",
        "sine=frequency=440:sample_rate=48000:duration=5",
        "tone.wav",
    ]);
    ff(&["-i", "tone.wav", "-c:a", "aac", "-b:a", "64k", "tone.m4a"]);
    ff(&[
        "-f",
        "lavfi",
        "-i",
        "testsrc2=size=640x360:rate=24:duration=2",
        "-c:v",
        "libx264",
        "-threads",
        "1",
        "-crf",
        "23",
        "clip.mp4",
    ]);
    ff(&["-i", "clip.mp4", "-c", "copy", "clip.mov"]);

    println!("file,source_bytes,packet_bytes,saved_pct,compress_ms,restore_ms,wire_codec");
    for (kind, name) in [
        (1, "frame.png"),
        (4, "frame.jpg"),
        (5, "frame.heic"),
        (6, "frame.webp"),
        (2, "tone.m4a"),
        (7, "tone.wav"),
        (3, "clip.mp4"),
        (8, "clip.mov"),
    ] {
        let source = dir.join(name);
        let input = fs::read(&source).unwrap();
        let packet = dir.join("packet");
        let output = dir.join("out");
        let mut pack = vec![];
        let mut restore = vec![];
        let mut first = None;
        for i in 0..12 {
            let start = Instant::now();
            compress_file(kind, &source, None, &packet).unwrap();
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
            if kind == 1 {
                let mut reader = png::Decoder::new(Cursor::new(restored))
                    .read_info()
                    .unwrap();
                let mut pixels = vec![0; rgb.len()];
                let info = reader.next_frame(&mut pixels).unwrap();
                assert_eq!(
                    (info.width, info.height, info.color_type, info.bit_depth),
                    (1280, 720, png::ColorType::Rgb, png::BitDepth::Eight)
                );
                assert_eq!(pixels, rgb);
            } else {
                assert_eq!(restored, input);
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
            "{name},{},{},{:.2},{:.3},{:.3},{}",
            input.len(),
            bytes.len(),
            100.0 * (1.0 - bytes.len() as f64 / input.len() as f64),
            pack[5].as_secs_f64() * 1000.0,
            restore[5].as_secs_f64() * 1000.0,
            bytes[5]
        );
    }
}
