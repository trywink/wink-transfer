#![cfg(unix)]
//! Independent filesystem API regression tests; no dependencies beyond std.
use std::{
    fs,
    path::{Path, PathBuf},
    sync::{
        atomic::{AtomicU64, Ordering},
        Arc, Barrier,
    },
};
use wink_transfer::{compress_file, decompress_file, decompress_file_with_limit, Error, MAX};
static NEXT: AtomicU64 = AtomicU64::new(0);
struct Temp(PathBuf);
impl Temp {
    fn new() -> Self {
        let p = std::env::temp_dir().join(format!(
            "wt-paths-{}-{}-{}",
            std::process::id(),
            std::time::SystemTime::now()
                .duration_since(std::time::UNIX_EPOCH)
                .unwrap()
                .as_nanos(),
            NEXT.fetch_add(1, Ordering::Relaxed)
        ));
        fs::create_dir(&p).unwrap();
        Self(p)
    }
    fn p(&self, n: &str) -> PathBuf {
        self.0.join(n)
    }
    fn input(&self) -> PathBuf {
        let p = self.p("entrada 🌍.bin");
        fs::write(&p, b"opaque main payload").unwrap();
        p
    }
}
impl Drop for Temp {
    fn drop(&mut self) {
        let _ = fs::remove_dir_all(&self.0);
    }
}
fn names(p: &Path) -> Vec<String> {
    let mut n: Vec<_> = fs::read_dir(p)
        .unwrap()
        .map(|e| e.unwrap().file_name().into_string().unwrap())
        .collect();
    n.sort();
    n
}
#[test]
fn raw_and_video_roundtrip_with_unicode_paths() {
    for kind in [0, 3] {
        for side in [false, true] {
            if kind == 0 && side {
                continue;
            }
            let t = Temp::new();
            let input = t.input();
            let audio = t.p("audio 🎧.m4a");
            fs::write(&audio, b"opaque audio payload").unwrap();
            let packet = t.p("paquete ✨");
            let out = t.p("salida 🦀");
            compress_file(kind, &input, side.then_some(audio.as_path()), &packet).unwrap();
            assert_eq!(decompress_file(&packet, &out).unwrap(), kind);
            assert_eq!(
                fs::read(out.join("main")).unwrap(),
                fs::read(&input).unwrap()
            );
            assert_eq!(
                names(&out),
                if side {
                    vec!["audio", "main"]
                } else {
                    vec!["main"]
                }
            );
            if side {
                assert_eq!(
                    fs::read(out.join("audio")).unwrap(),
                    fs::read(&audio).unwrap()
                );
            }
        }
    }
}
#[test]
fn existing_destinations_and_input_alias_are_preserved() {
    let t = Temp::new();
    let input = t.input();
    let packet = t.p("packet");
    fs::write(&packet, b"sentinel").unwrap();
    assert!(compress_file(0, &input, None, &packet).is_err());
    assert_eq!(fs::read(&packet).unwrap(), b"sentinel");
    assert!(compress_file(0, &input, None, &input).is_err());
    assert_eq!(fs::read(&input).unwrap(), b"opaque main payload");
    let valid = t.p("valid");
    compress_file(0, &input, None, &valid).unwrap();
    let out = t.p("out");
    fs::create_dir(&out).unwrap();
    fs::write(out.join("keep"), b"keep").unwrap();
    assert!(decompress_file(&valid, &out).is_err());
    assert_eq!(names(&out), vec!["keep"]);
    assert!(decompress_file(&valid, &packet).is_err());
    assert_eq!(fs::read(&packet).unwrap(), b"sentinel");
}
#[test]
fn failures_leave_no_outputs_or_staging_files() {
    let t = Temp::new();
    let input = t.input();
    let out = t.p("out");
    let before = names(&t.0);
    assert!(compress_file(99, &input, None, &out).is_err());
    assert!(compress_file(0, &input, Some(&input), &out).is_err());
    assert!(compress_file(0, &t.p("missing"), None, &out).is_err());
    assert!(compress_file(0, &t.0, None, &out).is_err());
    assert!(compress_file(0, Path::new("relative"), None, &out).is_err());
    assert!(compress_file(0, &input, None, Path::new("relative-output")).is_err());
    assert_eq!(names(&t.0), before);
    let corrupt = t.p("corrupt");
    fs::write(&corrupt, b"not a packet").unwrap();
    let before = names(&t.0);
    assert!(decompress_file(&corrupt, &out).is_err());
    assert_eq!(names(&t.0), before);
}
#[test]
fn empty_inputs_are_rejected_and_large_files_stream() {
    let t = Temp::new();
    let input = t.p("input");
    let output = t.p("output");
    fs::write(&input, []).unwrap();
    assert!(compress_file(0, &input, None, &output).is_err());
    fs::OpenOptions::new()
        .write(true)
        .open(&input)
        .unwrap()
        .set_len(MAX as u64 + 1)
        .unwrap();
    let n = wink_transfer::packet_size(0, &input, None).unwrap();
    assert!(n < MAX);
    for kind in [1, 3] {
        assert_eq!(
            wink_transfer::packet_size(kind, &input, None).unwrap(),
            MAX + 1 + 36 * 18
        );
    }
    assert!(!output.exists());
    compress_file(0, &input, None, &output).unwrap();
    assert_eq!(fs::metadata(&output).unwrap().len(), n as u64);
    assert_eq!(decompress_file(&output, &t.p("out")).unwrap(), 0);
    assert_eq!(fs::metadata(t.p("out/main")).unwrap().len(), MAX as u64 + 1);
}
#[cfg(unix)]
#[test]
fn final_symlinks_are_rejected_including_dangling_destinations() {
    use std::os::unix::fs::symlink;
    let t = Temp::new();
    let input = t.input();
    let link = t.p("link");
    symlink(&input, &link).unwrap();
    assert!(compress_file(0, &link, None, &t.p("packet")).is_err());
    let dest = t.p("dest");
    symlink(t.p("absent"), &dest).unwrap();
    assert!(compress_file(0, &input, None, &dest).is_err());
    assert!(!t.p("absent").exists());
    let packet = t.p("packet");
    compress_file(0, &input, None, &packet).unwrap();
    let packet_link = t.p("packet-link");
    symlink(&packet, &packet_link).unwrap();
    assert!(decompress_file(&packet_link, &t.p("out")).is_err());
    assert!(decompress_file(&packet, &dest).is_err());
    assert!(!t.p("absent").exists());
}
#[test]
fn concurrent_publish_has_exactly_one_winner() {
    let t = Temp::new();
    let input = t.input();
    let packet = t.p("packet");
    let barrier = Arc::new(Barrier::new(8));
    let threads: Vec<_> = (0..8)
        .map(|_| {
            let b = barrier.clone();
            let i = input.clone();
            let p = packet.clone();
            std::thread::spawn(move || {
                b.wait();
                compress_file(0, &i, None, &p).is_ok()
            })
        })
        .collect();
    assert_eq!(
        threads
            .into_iter()
            .map(|h| usize::from(h.join().unwrap()))
            .sum::<usize>(),
        1
    );
    let out = t.p("out");
    let barrier = Arc::new(Barrier::new(8));
    let threads: Vec<_> = (0..8)
        .map(|_| {
            let b = barrier.clone();
            let p = packet.clone();
            let o = out.clone();
            std::thread::spawn(move || {
                b.wait();
                decompress_file(&p, &o).is_ok()
            })
        })
        .collect();
    assert_eq!(
        threads
            .into_iter()
            .map(|h| usize::from(h.join().unwrap()))
            .sum::<usize>(),
        1
    );
    assert_eq!(
        fs::read(out.join("main")).unwrap(),
        fs::read(input).unwrap()
    );
    assert_eq!(names(&t.0), vec!["entrada 🌍.bin", "out", "packet"]);
}

#[test]
fn streamed_packet_matches_memory_and_checks_tail() {
    let dir = tempfile::tempdir().unwrap();
    let path = |name| dir.path().join(name);
    let main = vec![42; 3 * 65536 + 57];
    let voice = vec![7; 4096];
    std::fs::write(path("video"), &main).unwrap();
    std::fs::write(path("voice"), &voice).unwrap();
    wink_transfer::compress_file(3, &path("video"), Some(&path("voice")), &path("packet")).unwrap();
    let mut packet = std::fs::read(path("packet")).unwrap();
    let entries = names(dir.path());
    for kind in 0..=3 {
        let audio = path("voice");
        let side = (kind == 3).then_some(audio.as_path());
        let count = wink_transfer::packet_size(kind, &path("video"), side).unwrap();
        let actual =
            wink_transfer::pack(kind, &main, if kind == 3 { &voice } else { &[] }).unwrap();
        assert_eq!(count, actual.len());
    }
    assert_eq!(entries, names(dir.path()));
    assert_eq!(packet, wink_transfer::pack(3, &main, &voice).unwrap());
    assert_eq!(
        wink_transfer::decompress_file(&path("packet"), &path("out")).unwrap(),
        3
    );
    assert_eq!(std::fs::read(path("out/main")).unwrap(), main);
    assert_eq!(std::fs::read(path("out/audio")).unwrap(), voice);
    *packet.last_mut().unwrap() ^= 1;
    std::fs::write(path("packet"), packet).unwrap();
    let before = names(dir.path());
    assert!(wink_transfer::decompress_file(&path("packet"), &path("bad")).is_err());
    assert_eq!(before, names(dir.path()));
}

#[test]
fn stream_boundary_sidecar_and_frame_checks() {
    use std::io::{Read, Seek, SeekFrom, Write};
    use wink_transfer::{compress_file_with_codec, packet_size, Codec, CodecSupport};
    let t = Temp::new();
    let video = t.p("video");
    let audio = t.p("audio");
    let packet = t.p("packet");
    let out = t.p("out");
    let mut movie = fs::File::create(&video).unwrap();
    movie.set_len(MAX as u64).unwrap();
    movie.write_all(b"first").unwrap();
    movie.seek(SeekFrom::Start(MAX as u64 - 4)).unwrap();
    movie.write_all(b"last").unwrap();
    drop(movie);
    assert_eq!(packet_size(3, &video, None).unwrap(), MAX + 36);
    fs::write(&audio, [42; 4096]).unwrap();
    let size = packet_size(3, &video, Some(&audio)).unwrap();
    compress_file_with_codec(
        3,
        Codec::Brotli9,
        CodecSupport::BROTLI9,
        &video,
        Some(&audio),
        &packet,
    )
    .unwrap();
    assert_eq!(fs::metadata(&packet).unwrap().len(), size as u64);
    assert_eq!(decompress_file(&packet, &out).unwrap(), 3);
    assert_eq!(fs::read(out.join("audio")).unwrap(), vec![42; 4096]);
    let mut main = fs::File::open(out.join("main")).unwrap();
    let mut buf = [0; 5];
    main.read_exact(&mut buf).unwrap();
    assert_eq!(&buf, b"first");
    main.seek(SeekFrom::End(-4)).unwrap();
    main.read_exact(&mut buf[..4]).unwrap();
    assert_eq!(&buf[..4], b"last");
    let before = names(&t.0);
    let mut f = fs::OpenOptions::new()
        .read(true)
        .write(true)
        .open(&packet)
        .unwrap();
    for at in [5, 12, 28, 32 + 8, 32 + 20, 32 + 36, size as u64 - 1] {
        let mut b = [0];
        f.seek(SeekFrom::Start(at)).unwrap();
        f.read_exact(&mut b).unwrap();
        f.seek(SeekFrom::Start(at)).unwrap();
        f.write_all(&[b[0] ^ 1]).unwrap();
        assert!(decompress_file(&packet, &t.p("bad")).is_err());
        assert_eq!(names(&t.0), before);
        f.seek(SeekFrom::Start(at)).unwrap();
        f.write_all(&b).unwrap();
    }
    for bytes in [size + 1, size - 1, 31] {
        f.set_len(bytes as u64).unwrap();
        assert!(decompress_file(&packet, &t.p("bad")).is_err());
        assert_eq!(names(&t.0), before);
    }
}

#[cfg(target_pointer_width = "64")]
#[test]
fn size_handles_multi_gib_files_without_reading_payload() {
    let t = Temp::new();
    let path = t.p("large");
    let len = (1_u64 << 32) + 1;
    fs::File::create(&path).unwrap().set_len(len).unwrap();
    assert_eq!(
        wink_transfer::packet_size(3, &path, None).unwrap() as u64,
        len + 36 * 1026
    );
}

const BLOCK: usize = 4 * 1024 * 1024;

/// A raw WNKT2 packet. Every block carries the same 14 bytes, a Brotli stream of 4 MiB of zeros.
fn zeros(blocks: &[usize]) -> Vec<u8> {
    let body = [
        0x9b, 0xff, 0xff, 0x3f, 0, 0x24, 0, 0xe2, 0xb1, 0x40, 0x72, 0xef, 0x7f, 0,
    ];
    let mut packet = b"WNKT\x02\0\0\0\0\0\0\0".to_vec();
    packet.extend((blocks.iter().sum::<usize>() as u64).to_le_bytes());
    packet.extend(0u64.to_le_bytes());
    packet.extend(crc32fast::hash(&packet).to_le_bytes());
    let mut headers = crc32fast::Hasher::new();
    headers.update(&packet);
    for &size in blocks {
        let mut head = b"WNKT\x01\x03\0\0".to_vec();
        for field in [0, body.len(), 0, size, 0, 0] {
            head.extend((field as u32).to_le_bytes());
        }
        let mut crc = crc32fast::Hasher::new();
        crc.update(&head);
        crc.update(&body);
        head.extend(crc.finalize().to_le_bytes());
        headers.update(&head);
        packet.extend(head);
        packet.extend(body);
    }
    packet.extend(headers.finalize().to_le_bytes());
    packet
}

#[test]
fn output_limit_stops_small_packets_that_restore_large_files() {
    use std::os::unix::fs::PermissionsExt;
    let t = Temp::new();
    let packet = t.p("packet");
    let locked = t.p("locked");
    fs::create_dir(&locked).unwrap();
    // Creating anything here would fail with Io, so Limit means nothing was tried.
    fs::set_permissions(&locked, fs::Permissions::from_mode(0o500)).unwrap();
    for (blocks, size) in [(20, 1036), (256, 12_836)] {
        let bytes = zeros(&vec![BLOCK; blocks]);
        assert_eq!(bytes.len(), size);
        fs::write(&packet, bytes).unwrap();
        for max in [0, MAX as u64, (blocks * BLOCK) as u64 - 1] {
            assert_eq!(
                decompress_file_with_limit(&packet, &locked.join("out"), max),
                Err(Error::Limit)
            );
        }
        assert!(names(&locked).is_empty());
    }
    fs::write(&packet, zeros(&[BLOCK; 20])).unwrap();
    let out = t.p("out");
    let exact = 20 * BLOCK as u64;
    assert_eq!(decompress_file_with_limit(&packet, &out, exact), Ok(0));
    assert_eq!(fs::metadata(out.join("main")).unwrap().len(), exact);
}

#[test]
fn output_limit_counts_both_tracks_of_a_single_packet() {
    let t = Temp::new();
    let video = t.input();
    let audio = t.p("audio");
    fs::write(&audio, [7; 4096]).unwrap();
    let packet = t.p("packet");
    compress_file(3, &video, Some(&audio), &packet).unwrap();
    let total = fs::metadata(&video).unwrap().len() + 4096;
    let before = names(&t.0);
    let out = t.p("out");
    assert_eq!(
        decompress_file_with_limit(&packet, &out, total - 1),
        Err(Error::Limit)
    );
    assert_eq!(names(&t.0), before);
    assert_eq!(decompress_file_with_limit(&packet, &out, total), Ok(3));
}

#[test]
fn output_limit_holds_when_the_declared_size_is_false() {
    let t = Temp::new();
    let packet = t.p("packet");
    let out = t.p("out");
    // The last block declares 100 bytes and expands to 4 MiB.
    let mut blocks = [BLOCK; 17];
    blocks[16] = 100;
    fs::write(&packet, zeros(&blocks)).unwrap();
    assert_eq!(
        decompress_file_with_limit(&packet, &out, MAX as u64 + 100),
        Err(Error::Invalid)
    );
    assert_eq!(names(&t.0), vec!["packet"]);

    // A PNG packet whose header says 92 bytes although the restored file has more.
    let mut image = Vec::new();
    let mut encoder = png::Encoder::new(&mut image, 8, 8);
    encoder.set_color(png::ColorType::Rgb);
    encoder.set_compression(png::Compression::NoCompression);
    encoder
        .write_header()
        .unwrap()
        .write_image_data(&[37; 192])
        .unwrap();
    let mut bytes = wink_transfer::pack(1, &image, &[]).unwrap();
    assert_eq!((bytes[5], bytes.len()), (1, 127));
    bytes[20..24].copy_from_slice(&92u32.to_le_bytes());
    let mut crc = crc32fast::Hasher::new();
    crc.update(&bytes[..32]);
    crc.update(&bytes[36..]);
    bytes[32..36].copy_from_slice(&crc.finalize().to_le_bytes());
    fs::write(&packet, bytes).unwrap();
    assert_eq!(decompress_file(&packet, &out), Ok(1));
    let size = fs::metadata(out.join("main")).unwrap().len();
    assert!(size > 92);
    let bad = t.p("bad");
    let before = names(&t.0);
    assert_eq!(
        decompress_file_with_limit(&packet, &bad, size - 1),
        Err(Error::Limit)
    );
    assert_eq!(names(&t.0), before);
    assert_eq!(decompress_file_with_limit(&packet, &bad, size), Ok(1));
}
