//! Large files use independently decodable frames. See ../WIRE.md.
use super::{end, publish, Track};
use crate::{codec::Selection, packet, Codec, CodecResult, CodecSupport, Error, Result, MAX};
use std::fs::{File, OpenOptions};
use std::io::{Read, Write};
use std::os::unix::fs::OpenOptionsExt;
use std::path::Path;

const BLOCK: usize = 4 * 1024 * 1024;
const HEADER: usize = 32;
const TRAILER: usize = 4;

fn frame_kind(kind: u32) -> u32 {
    match kind {
        1 | 3 => 0, // A fragment of a PNG or MP4 is not a standalone image or movie.
        _ => kind,
    }
}

fn header(kind: u32, main: usize, audio: usize) -> [u8; HEADER] {
    let mut h = [0; HEADER];
    h[..5].copy_from_slice(b"WNKT\x02");
    h[8..12].copy_from_slice(&kind.to_le_bytes());
    h[12..20].copy_from_slice(&(main as u64).to_le_bytes());
    h[20..28].copy_from_slice(&(audio as u64).to_le_bytes());
    let crc = crc32fast::hash(&h[..28]);
    h[28..].copy_from_slice(&crc.to_le_bytes());
    h
}

pub(super) fn encode(
    kind: u32,
    codec: Codec,
    supported: CodecSupport,
    main: Track,
    audio: Option<Track>,
    target: Option<(&Path, &Path)>,
) -> CodecResult<usize> {
    // A block is not a standalone PNG or RIFF file.
    let supported = supported.for_blocks();
    let head = header(
        kind,
        main.original,
        audio.as_ref().map_or(0, |t| t.original),
    );
    let mut tmp = target
        .map(|(parent, _)| tempfile::NamedTempFile::new_in(parent))
        .transpose()?;
    let mut hash = crc32fast::Hasher::new();
    hash.update(&head);
    if let Some(out) = tmp.as_mut() {
        out.write_all(&head)?;
    }
    let mut total = HEADER + TRAILER;
    let main_selection = if audio.is_some() {
        Selection::new(0, false, Codec::Original, CodecSupport::ORIGINAL)?
    } else if matches!(kind, 1 | 3) {
        if !matches!(codec, Codec::Auto | Codec::Original) {
            return Err(crate::CodecError::CodecUnavailable);
        }
        Selection::new(0, false, Codec::Original, supported)?
    } else {
        Selection::new(frame_kind(kind), false, codec, supported)?
    };
    let side = audio
        .map(|t| Selection::new(2, false, codec, supported).map(|s| (2, t, s)))
        .transpose()?;
    let tracks = std::iter::once((frame_kind(kind), main, main_selection)).chain(side);
    let mut buf = Vec::new();
    for (inner, mut track, selection) in tracks {
        if tmp.is_none() && selection.original_only() {
            let overhead = track
                .original
                .div_ceil(BLOCK)
                .checked_mul(packet::HEADER)
                .ok_or(Error::Limit)?;
            total = total
                .checked_add(overhead)
                .and_then(|n| n.checked_add(track.original))
                .ok_or(Error::Limit)?;
            continue;
        }
        let mut left = track.original;
        while left > 0 {
            let n = left.min(BLOCK);
            buf.resize(n, 0);
            track.file.read_exact(&mut buf)?;
            let candidate = selection.encode(&buf)?;
            let (wire, bytes) = candidate
                .as_ref()
                .map_or((0, buf.as_slice()), |(id, b)| (*id, b.as_slice()));
            total = total
                .checked_add(packet::HEADER + bytes.len())
                .ok_or(Error::Limit)?;
            if let Some(out) = tmp.as_mut() {
                let frame = packet::encode(inner, wire, bytes, &[], n, 0)?;
                hash.update(&frame[..packet::HEADER]);
                out.write_all(&frame)?;
            }
            left -= n;
        }
        end(&mut track.file)?;
    }
    if let (Some(mut out), Some((_, dest))) = (tmp, target) {
        out.write_all(&hash.finalize().to_le_bytes())?;
        out.flush()?;
        publish(out.path(), dest)?;
        out.disable_cleanup(true);
    }
    Ok(total)
}

pub(super) fn decode(
    src: &mut File,
    len: usize,
    h: &[u8; HEADER],
    parent: &Path,
    dest: &Path,
    max_output: u64,
) -> Result<u32> {
    let kind = u32::from_le_bytes(h[8..12].try_into().unwrap());
    if kind > 8 {
        return Err(Error::Unsupported);
    }
    let size = |i| {
        usize::try_from(u64::from_le_bytes(h[i..i + 8].try_into().unwrap()))
            .map_err(|_| Error::Limit)
    };
    let (main, audio) = (size(12)?, size(20)?);
    let total = main.checked_add(audio).ok_or(Error::Limit)?;
    if main == 0 || total <= MAX || (audio != 0 && kind != 3) || *h != header(kind, main, audio) {
        return Err(Error::Invalid);
    }
    // Each block below must restore to exactly its share of this total.
    if total as u64 > max_output {
        return Err(Error::Limit);
    }
    let frames = main.div_ceil(BLOCK) + audio.div_ceil(BLOCK);
    let payload = len
        .checked_sub(HEADER + TRAILER + frames * packet::HEADER)
        .ok_or(Error::Invalid)?;
    if payload < frames || payload > total {
        return Err(Error::Invalid);
    }
    let mut dir = tempfile::Builder::new()
        .permissions(std::os::unix::fs::PermissionsExt::from_mode(0o700))
        .tempdir_in(parent)?;
    let mut hash = crc32fast::Hasher::new();
    hash.update(h);
    let mut frame = Vec::new();
    for (name, inner, mut left) in [("main", frame_kind(kind), main), ("audio", 2, audio)] {
        if left == 0 {
            continue;
        }
        let mut out = OpenOptions::new()
            .write(true)
            .create_new(true)
            .mode(0o600)
            .open(dir.path().join(name))?;
        while left > 0 {
            let n = left.min(BLOCK);
            frame.resize(packet::HEADER, 0);
            src.read_exact(&mut frame)?;
            let (k, wire, m, a, om, oa, _) = packet::parse_header(&frame)?;
            if (inner == 0 && kind != 0 && wire != 0)
                || !matches!(wire, 0 | 3)
                || k != inner
                || om != n
                || m > n
                || a != 0
                || oa != 0
            {
                return Err(Error::Invalid);
            }
            hash.update(&frame);
            frame.resize(packet::HEADER + m, 0);
            src.read_exact(&mut frame[packet::HEADER..])?;
            let packet = packet::decode(&frame)?;
            if packet.codec == 0 {
                out.write_all(packet.main)?;
            } else {
                out.write_all(&crate::media::decompress(packet.main, n)?)?;
            }
            left -= n;
        }
        out.flush()?;
    }
    let mut trailer = [0; TRAILER];
    src.read_exact(&mut trailer)?;
    if u32::from_le_bytes(trailer) != hash.finalize() {
        return Err(Error::Invalid);
    }
    end(src)?;
    publish(dir.path(), dest)?;
    dir.disable_cleanup(true);
    Ok(kind)
}
