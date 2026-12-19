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
use wink_transfer::{compress_file, decompress_file, MAX};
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
fn empty_and_oversized_inputs_are_rejected() {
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
    assert!(compress_file(0, &input, None, &output).is_err());
    assert!(!output.exists());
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
