//! Portable transfer framing. The caller authenticates the envelope before unpacking.
mod codec;
pub use codec::{Codec, CodecError, CodecResult, CodecSupport};
mod deflate;
mod ffi;
#[cfg(unix)]
mod files;
mod idot;
mod pcm;
#[cfg(unix)]
pub use files::{
    compress_file, compress_file_with_codec, decompress_file, decompress_file_with_limit,
    packet_size, packet_size_with_codec,
};
mod image;
mod media;
mod packet;
mod simd;
#[cfg(target_arch = "wasm32")]
mod wasm;

/// Single-packet input limit. Larger files use a sequence of bounded frames.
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
    if kind > 8 {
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

/// Media inputs are already encoded. Kinds 0/1/2/3 are raw/PNG/M4A/MP4.
/// Kinds 4–8 preserve JPEG, HEIC, WebP, WAV and MOV files byte for byte.
/// For video, pass the optional M4A separately. No codec runs across the ABI.
pub fn pack(kind: u32, input: &[u8], audio: &[u8]) -> Result<Vec<u8>> {
    pack_with_codec(kind, Codec::Auto, CodecSupport::ALL, input, audio)
        .map_err(CodecError::for_auto)
}

/// Encode with the receiver's advertised capabilities. Explicit requests never fall back.
pub fn pack_with_codec(
    kind: u32,
    codec: Codec,
    supported: CodecSupport,
    input: &[u8],
    audio: &[u8],
) -> CodecResult<Vec<u8>> {
    validate(kind, input, audio)?;
    let selection = codec::Selection::new(kind, !audio.is_empty(), codec, supported)?;
    let encoded = selection.encode(if kind == 3 { audio } else { input })?;
    let (wire, main, side) = match &encoded {
        Some((wire, data)) if kind == 3 => (*wire, input, data.as_slice()),
        Some((wire, data)) => (*wire, data.as_slice(), audio),
        None => (0, input, audio),
    };
    packet::encode(kind, wire, main, side, input.len(), audio.len()).map_err(CodecError::Native)
}

fn decode_main(kind: u32, codec: u8, data: &[u8], expected: usize) -> Result<Vec<u8>> {
    match (kind, codec) {
        (1, 1 | 2) => image::decompress(codec, data, expected),
        (0 | 2 | 4..=8, 3) => media::decompress(data, expected),
        (1, 4) => idot::decompress(data, expected),
        (7, 5) => pcm::decompress(data, expected),
        _ => Err(Error::Unsupported),
    }
}

/// Lossless for opaque bytes. A transformed PNG may have a different file encoding.
pub fn unpack(data: &[u8]) -> Result<(u32, Vec<u8>, Vec<u8>)> {
    let p = packet::decode(data)?;
    let (main, audio) = match (p.kind, p.codec) {
        (0..=8, 0) => (p.main.to_vec(), p.audio.to_vec()),
        (_, 1..=5) if p.kind != 3 => (
            decode_main(p.kind, p.codec, p.main, p.original_main)?,
            Vec::new(),
        ),
        (3, 3) => (
            p.main.to_vec(),
            media::decompress(p.audio, p.original_audio)?,
        ),
        _ => return Err(Error::Unsupported),
    };
    validate(p.kind, &main, &audio)?;
    Ok((p.kind, main, audio))
}
