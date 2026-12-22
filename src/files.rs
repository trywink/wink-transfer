//! Path APIs for stable, local files in app-controlled directories.
//! Unchanged data (in particular the video track) is streamed to staged output.
mod streaming;
use crate::{
    codec::Selection, media, packet, Codec, CodecError, CodecResult, CodecSupport, Error, Result,
    MAX,
};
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
impl From<io::Error> for CodecError {
    fn from(error: io::Error) -> Self {
        Self::Native(error.into())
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
    compress_file_with_codec(kind, Codec::Auto, CodecSupport::ALL, input, audio, output)
        .map_err(CodecError::for_auto)
}

/// Write a file packet using only encodings accepted by the receiver.
pub fn compress_file_with_codec(
    kind: u32,
    codec: Codec,
    supported: CodecSupport,
    input: &Path,
    audio: Option<&Path>,
    output: &Path,
) -> CodecResult<()> {
    prepare(kind, codec, supported, input, audio, Some(output)).map(|_| ())
}

/// Exact packet length before encryption. Unchanged tracks use only file metadata.
pub fn packet_size(kind: u32, input: &Path, audio: Option<&Path>) -> Result<usize> {
    packet_size_with_codec(kind, Codec::Auto, CodecSupport::ALL, input, audio)
        .map_err(CodecError::for_auto)
}

/// Measure the same request as `compress_file_with_codec` without creating a packet.
pub fn packet_size_with_codec(
    kind: u32,
    codec: Codec,
    supported: CodecSupport,
    input: &Path,
    audio: Option<&Path>,
) -> CodecResult<usize> {
    prepare(kind, codec, supported, input, audio, None)
}

// Keep the file positioned for streaming unless a codec needs the bytes.
// If a transform loses, reuse the bytes already read for it.
struct Track {
    file: File,
    original: usize,
    buffered: Option<Vec<u8>>,
}

impl Track {
    fn open(path: &Path, limit: usize) -> Result<Self> {
        let (file, original) = source(path, limit)?;
        Ok(Self {
            file,
            original,
            buffered: None,
        })
    }

    fn len(&self) -> usize {
        self.buffered.as_ref().map_or(self.original, Vec::len)
    }

    fn encode(&mut self, selection: &Selection) -> CodecResult<u8> {
        if selection.original_only() {
            return Ok(0);
        }
        let bytes = read(&mut self.file, self.original)?;
        end(&mut self.file)?;
        let (wire, data) = selection.encode(&bytes)?.unwrap_or((0, bytes));
        self.buffered = Some(data);
        Ok(wire)
    }

    fn write(mut self, out: &mut File, hash: &mut crc32fast::Hasher) -> Result<()> {
        if let Some(data) = self.buffered {
            hash.update(&data);
            out.write_all(&data)?;
        } else {
            stream(&mut self.file, out, self.original, hash)?;
            end(&mut self.file)?;
        }
        Ok(())
    }
}

fn prepare(
    kind: u32,
    codec: Codec,
    supported: CodecSupport,
    input: &Path,
    audio: Option<&Path>,
    output: Option<&Path>,
) -> CodecResult<usize> {
    if kind > 8 {
        return Err(Error::Unsupported.into());
    }
    if kind != 3 && audio.is_some() {
        return Err(Error::Invalid.into());
    }
    let target = output
        .map(|path| destination(path).map(|parent| (parent, path)))
        .transpose()?;
    let mut main = Track::open(input, usize::MAX)?;
    let mut side = audio
        .map(|p| Track::open(p, usize::MAX - main.original))
        .transpose()?;
    if main.original + side.as_ref().map_or(0, |t| t.original) > MAX {
        return streaming::encode(kind, codec, supported, main, side, target);
    }
    let selection = Selection::new(kind, side.is_some(), codec, supported)?;
    let wire = side.as_mut().unwrap_or(&mut main).encode(&selection)?;
    let side_len = side.as_ref().map_or(0, Track::len);
    let head = packet::prefix(
        kind,
        wire,
        main.len(),
        side_len,
        main.original,
        side.as_ref().map_or(0, |s| s.original),
    )?;
    let size = head.len() + main.len() + side_len;
    let Some((parent, output)) = target else {
        return Ok(size);
    };
    let mut tmp = tempfile::NamedTempFile::new_in(parent)?;
    let mut hash = crc32fast::Hasher::new();
    hash.update(&head[..32]);
    tmp.write_all(&head)?;
    main.write(tmp.as_file_mut(), &mut hash)?;
    if let Some(side) = side {
        side.write(tmp.as_file_mut(), &mut hash)?;
    }
    tmp.seek(SeekFrom::Start(32))?;
    tmp.write_all(&hash.finalize().to_le_bytes())?;
    tmp.flush()?;
    publish(tmp.path(), output)?;
    tmp.disable_cleanup(true);
    Ok(size)
}

/// Restore a packet of any size. See `decompress_file_with_limit` for untrusted packets.
pub fn decompress_file(input: &Path, output_dir: &Path) -> Result<u32> {
    decompress_file_with_limit(input, output_dir, u64::MAX)
}

/// Restore a packet only if its files take at most `max_output` bytes together.
/// A packet that declares more returns `Error::Limit` before anything is created.
pub fn decompress_file_with_limit(input: &Path, output_dir: &Path, max_output: u64) -> Result<u32> {
    let parent = destination(output_dir)?;
    let (mut src, len) = source(input, usize::MAX)?;
    let mut h = [0; packet::HEADER];
    src.read_exact(&mut h[..32])?;
    if &h[..5] == b"WNKT\x02" {
        return streaming::decode(
            &mut src,
            len,
            h[..32].try_into().unwrap(),
            parent,
            output_dir,
            max_output,
        );
    }
    if len > MAX + packet::HEADER {
        return Err(Error::Limit);
    }
    src.read_exact(&mut h[32..])?;
    let (kind, codec, m, a, om, oa, expected) = packet::parse_header(&h)?;
    if packet::HEADER + m + a != len {
        return Err(Error::Invalid);
    }
    if (om + oa) as u64 > max_output {
        return Err(Error::Limit);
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
        let decoded = crate::decode_main(kind, codec, &b, om)?;
        // A re-encoded PNG can be larger than the original size in the header.
        if decoded.len() as u64 > max_output {
            return Err(Error::Limit);
        }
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
