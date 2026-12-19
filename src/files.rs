//! Path APIs for stable, local files in app-controlled directories.
//! Unchanged data (in particular the video track) is streamed to staged output.
use crate::{image, media, packet, Error, Result, MAX};
use std::borrow::Cow;
use std::fs::{File, OpenOptions};
use std::io::{self, Read, Seek, SeekFrom, Write};
use std::os::unix::fs::OpenOptionsExt;
use std::path::Path;

impl From<io::Error> for Error {
    fn from(e: io::Error) -> Self {
        match e.kind() {
            io::ErrorKind::AlreadyExists => Error::Exists,
            io::ErrorKind::UnexpectedEof => Error::Invalid,
            _ => Error::Io,
        }
    }
}
fn check(p: &Path) -> Result<()> {
    if !p.is_absolute() || p.file_name().is_none() || p.as_os_str().as_encoded_bytes().contains(&0)
    {
        return Err(Error::Invalid);
    }
    Ok(())
}
fn destination(p: &Path) -> Result<&Path> {
    check(p)?;
    match std::fs::symlink_metadata(p) {
        Ok(_) => return Err(Error::Exists),
        Err(e) if e.kind() == io::ErrorKind::NotFound => (),
        Err(e) => return Err(e.into()),
    }
    p.parent().ok_or(Error::Invalid)
}
fn source(p: &Path, limit: usize) -> Result<(File, usize)> {
    check(p)?;
    if !std::fs::symlink_metadata(p)?.is_file() {
        return Err(Error::Invalid);
    }
    let f = OpenOptions::new()
        .read(true)
        .custom_flags(libc::O_NOFOLLOW | libc::O_NONBLOCK)
        .open(p)?;
    let m = f.metadata()?;
    if !m.is_file() || m.len() == 0 {
        return Err(Error::Invalid);
    }
    if m.len() > limit as u64 {
        return Err(Error::Limit);
    }
    Ok((f, m.len() as usize))
}
fn end(f: &mut File) -> Result<()> {
    if f.read(&mut [0u8; 1])? != 0 {
        return Err(Error::Invalid);
    }
    Ok(())
}
fn read(f: &mut File, n: usize) -> Result<Vec<u8>> {
    let mut data = vec![0; n];
    f.read_exact(&mut data)?;
    Ok(data)
}
fn stream(
    input: &mut File,
    output: &mut File,
    mut len: usize,
    hash: &mut crc32fast::Hasher,
) -> Result<()> {
    let mut buf = vec![0; len.min(65536)];
    while len != 0 {
        let n = buf.len().min(len);
        input.read_exact(&mut buf[..n])?;
        hash.update(&buf[..n]);
        output.write_all(&buf[..n])?;
        len -= n;
    }
    Ok(())
}

pub fn compress_file(kind: u32, input: &Path, audio: Option<&Path>, output: &Path) -> Result<()> {
    prepare(kind, input, audio, Some(output)).map(|_| ())
}

/// Exact v1 length before encryption. Unchanged tracks use only file metadata.
pub fn packet_size(kind: u32, input: &Path, audio: Option<&Path>) -> Result<usize> {
    prepare(kind, input, audio, None)
}

fn prepare(kind: u32, input: &Path, audio: Option<&Path>, output: Option<&Path>) -> Result<usize> {
    if kind > 3 {
        return Err(Error::Unsupported);
    }
    if kind != 3 && audio.is_some() {
        return Err(Error::Invalid);
    }
    let target = output
        .map(|path| destination(path).map(|parent| (parent, path)))
        .transpose()?;
    let (mut f, n) = source(input, MAX)?;
    let sound = if let Some(p) = audio {
        let (mut a, m) = source(p, MAX - n)?;
        let bytes = read(&mut a, m)?;
        end(&mut a)?;
        bytes
    } else {
        Vec::new()
    };
    let mut side = Cow::Borrowed(sound.as_slice());
    let mut codec = 0;
    if !sound.is_empty() {
        let compressed = media::compress(&sound)?;
        if compressed.len() < sound.len() {
            side = Cow::Owned(compressed);
            codec = 3;
        }
    }
    let body = match kind {
        1 | 2 => {
            let bytes = read(&mut f, n)?;
            let packed = if kind == 1 {
                image::compress(&bytes)?
            } else {
                Some((3, media::compress(&bytes)?))
            };
            Some(match packed {
                Some((c, transformed)) if transformed.len() < n => {
                    codec = c;
                    transformed
                }
                _ => bytes,
            })
        }
        _ => None,
    };
    let head = packet::prefix(
        kind,
        codec,
        body.as_ref().map_or(n, Vec::len),
        side.len(),
        n,
        sound.len(),
    )?;
    let size = head.len() + body.as_ref().map_or(n, Vec::len) + side.len();
    let Some((parent, output)) = target else {
        if body.is_some() {
            end(&mut f)?;
        }
        return Ok(size);
    };
    let mut tmp = tempfile::NamedTempFile::new_in(parent)?;
    let mut hash = crc32fast::Hasher::new();
    hash.update(&head[..32]);
    tmp.write_all(&head)?;
    if let Some(b) = body {
        hash.update(&b);
        tmp.write_all(&b)?;
    } else {
        stream(&mut f, tmp.as_file_mut(), n, &mut hash)?;
    }
    end(&mut f)?;
    hash.update(&side);
    tmp.write_all(&side)?;
    tmp.seek(SeekFrom::Start(32))?;
    tmp.write_all(&hash.finalize().to_le_bytes())?;
    tmp.flush()?;
    publish(tmp.path(), output)?;
    tmp.disable_cleanup(true);
    Ok(size)
}

pub fn decompress_file(input: &Path, output_dir: &Path) -> Result<u32> {
    let parent = destination(output_dir)?;
    let (mut src, len) = source(input, MAX + packet::HEADER)?;
    let mut h = [0; packet::HEADER];
    src.read_exact(&mut h)?;
    let (kind, codec, m, a, om, oa, expected) = packet::parse_header(&h)?;
    if packet::HEADER + m + a != len {
        return Err(Error::Invalid);
    }
    let mut hash = crc32fast::Hasher::new();
    hash.update(&h[..32]);
    let mut dir = tempfile::Builder::new()
        .permissions(std::os::unix::fs::PermissionsExt::from_mode(0o700))
        .tempdir_in(parent)?;
    let file = |name: &str| {
        OpenOptions::new()
            .write(true)
            .create_new(true)
            .mode(0o600)
            .open(dir.path().join(name))
    };
    let mut main = file("main")?;
    let body = if codec == 0 || kind == 3 {
        stream(&mut src, &mut main, m, &mut hash)?;
        None
    } else {
        let b = read(&mut src, m)?;
        hash.update(&b);
        Some(b)
    };
    let side = read(&mut src, a)?;
    hash.update(&side);
    end(&mut src)?;
    if hash.finalize() != expected {
        return Err(Error::Invalid);
    }
    if let Some(b) = body {
        let decoded = if kind == 1 {
            image::decompress(codec, &b, om)?
        } else {
            media::decompress(&b, om)?
        };
        main.write_all(&decoded)?;
    }
    main.flush()?;
    drop(main);
    if !side.is_empty() {
        let mut sound = file("audio")?;
        if codec == 3 {
            sound.write_all(&media::decompress(&side, oa)?)?;
        } else {
            sound.write_all(&side)?;
        }
        sound.flush()?;
    }
    publish(dir.path(), output_dir)?;
    dir.disable_cleanup(true);
    Ok(kind)
}

// Never check-then-replace. The kernel commits the staged file or directory
// only if the requested destination is still free.
fn publish(src: &Path, dst: &Path) -> Result<()> {
    use std::ffi::CString;
    use std::os::unix::ffi::OsStrExt;
    let c = |p: &Path| CString::new(p.as_os_str().as_bytes()).map_err(|_| Error::Invalid);
    let (a, b) = (c(src)?, c(dst)?);
    #[cfg(target_vendor = "apple")]
    let rc = unsafe { libc::renamex_np(a.as_ptr(), b.as_ptr(), libc::RENAME_EXCL) };
    #[cfg(any(target_os = "linux", target_os = "android"))]
    let rc = unsafe {
        libc::syscall(
            libc::SYS_renameat2,
            libc::AT_FDCWD,
            a.as_ptr(),
            libc::AT_FDCWD,
            b.as_ptr(),
            1u32,
        )
    };
    #[cfg(not(any(target_vendor = "apple", target_os = "linux", target_os = "android")))]
    let rc = return Err(Error::Unsupported);
    if rc != 0 {
        return Err(io::Error::last_os_error().into());
    }
    Ok(())
}
