//! Portable transfer framing. The caller authenticates the envelope before unpacking.
mod ffi;
#[cfg(unix)]
mod files;
#[cfg(unix)]
pub use files::{compress_file, decompress_file, packet_size};
mod image;
mod media;
mod packet;
mod simd;
#[cfg(target_arch = "wasm32")]
mod wasm;

/// Maximum combined plain payload, excluding the packet header.
pub const MAX: usize = 64 * 1024 * 1024;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
#[repr(i32)]
pub enum Error {
    Invalid = 1,
    Limit = 2,
    Unsupported = 3,
    Buffer = 4,
    Internal = 5,
    Io = 6,
    Exists = 7,
}
pub type Result<T> = std::result::Result<T, Error>;

fn validate(kind: u32, input: &[u8], audio: &[u8]) -> Result<()> {
    if kind > 3 {
        return Err(Error::Unsupported);
    }
    if input.is_empty() || (kind != 3 && !audio.is_empty()) {
        return Err(Error::Invalid);
    }
    if input.len().checked_add(audio.len()).ok_or(Error::Limit)? > MAX {
        return Err(Error::Limit);
    }
    Ok(())
}

/// Media inputs are already encoded. Kinds 0/1/2/3 are raw/PNG/M4A/video.
/// For video, pass the optional M4A separately. No codec runs across the ABI.
pub fn pack(kind: u32, input: &[u8], audio: &[u8]) -> Result<Vec<u8>> {
    validate(kind, input, audio)?;
    let wrap = |codec, main: &[u8], side: &[u8]| {
        packet::encode(kind, codec, main, side, input.len(), audio.len())
    };
    match kind {
        1 => {
            if let Some((codec, bytes)) = image::compress(input)? {
                if bytes.len() < input.len() {
                    return wrap(codec, &bytes, &[]);
                }
            }
        }
        2 | 3 => {
            let voice = if kind == 2 { input } else { audio };
            if !voice.is_empty() {
                let bytes = media::compress(voice)?;
                if bytes.len() < voice.len() {
                    return if kind == 2 {
                        wrap(3, &bytes, &[])
                    } else {
                        wrap(3, input, &bytes)
                    };
                }
            }
        }
        _ => {}
    }
    wrap(0, input, audio)
}

/// Lossless for opaque bytes. A transformed PNG may have a different file encoding.
pub fn unpack(data: &[u8]) -> Result<(u32, Vec<u8>, Vec<u8>)> {
    let p = packet::decode(data)?;
    let (main, audio) = match (p.kind, p.codec) {
        (0..=3, 0) => (p.main.to_vec(), p.audio.to_vec()),
        (1, 1 | 2) => (
            image::decompress(p.codec, p.main, p.original_main)?,
            Vec::new(),
        ),
        (2, 3) => (media::decompress(p.main, p.original_main)?, Vec::new()),
        (3, 3) => (
            p.main.to_vec(),
            media::decompress(p.audio, p.original_audio)?,
        ),
        _ => return Err(Error::Unsupported),
    };
    validate(p.kind, &main, &audio)?;
    Ok((p.kind, main, audio))
}
