//! Byte-preserving transfer of two-band, non-interlaced RGBA PNGs.
//! The sender must reproduce the complete input before using this encoding.
use crate::{deflate, media, Error, Result, MAX};
use flate2::bufread::ZlibDecoder;
use sha2::{Digest, Sha256};
use std::io::Read;

const ROW_LIMIT: usize = 32 * 1024 * 1024;
const BLOCK: usize = 16 * 1024;
const HEADER: usize = 44;
const SIGNATURE: &[u8] = b"\x89PNG\r\n\x1a\n";
const END: &[u8] = b"\0\0\0\0IEND\xaeB`\x82";

struct Layout<'a> {
    prefix: &'a [u8],
    second: usize,
    stride: usize,
    rows_len: usize,
}

fn be(data: &[u8], at: usize) -> Option<usize> {
    Some(u32::from_be_bytes(data.get(at..)?.get(..4)?.try_into().ok()?) as usize)
}

/// Return the verified chunk and the byte position immediately after its CRC.
fn chunk(data: &[u8], at: usize) -> Option<(&[u8], &[u8], usize)> {
    let len = be(data, at)?;
    let end = at.checked_add(8)?.checked_add(len)?;
    let crc = be(data, end)?;
    let body = data.get(at + 4..end)?;
    if crc32fast::hash(body) as usize != crc {
        return None;
    }
    let (tag, content) = body.split_at(4);
    Some((tag, content, end + 4))
}

fn layout(data: &[u8], expected: usize) -> Option<Layout<'_>> {
    if !data.starts_with(SIGNATURE) {
        return None;
    }
    let (tag, header, mut pos) = chunk(data, 8)?;
    if tag != b"IHDR"
        || header.len() != 13
        || !matches!(header[8], 8 | 16)
        || header[9..] != [6, 0, 0, 0]
    {
        return None;
    }
    let width = be(header, 0)?;
    let height = be(header, 4)?;
    let stride = width.checked_mul(header[8] as usize / 2)?.checked_add(1)?;
    let rows_len = height.checked_mul(stride)?;
    if width == 0 || height < 2 || height % 2 != 0 || rows_len > ROW_LIMIT {
        return None;
    }
    loop {
        let (tag, content, next) = chunk(data, pos)?;
        match tag {
            b"iDOT" => {
                let half = height / 2;
                if content.len() != 28
                    || be(content, 0)? != 2
                    || be(content, 4)? != 0
                    || be(content, 8)? != half
                    || be(content, 12)? != 40
                    || be(content, 16)? != half
                    || be(content, 20)? != half
                {
                    return None;
                }
                let second = pos.checked_add(be(content, 24)?)?;
                // Each band has at least one IDAT. The second ends with the Adler checksum.
                if second < next + 13 || second.checked_add(17 + END.len())? > expected {
                    return None;
                }
                return Some(Layout {
                    prefix: &data[..next],
                    second,
                    stride,
                    rows_len,
                });
            }
            // Only preserve known ancillary chunks. Never reinterpret APNG as a still image.
            b"iCCP" | b"sRGB" | b"cICP" | b"eXIf" | b"pHYs" | b"gAMA" | b"cHRM" | b"tEXt"
            | b"iTXt" | b"zTXt" => pos = next,
            _ => return None,
        }
    }
}

fn filtered(input: &[u8], info: &Layout<'_>) -> Option<Vec<u8>> {
    let mut pos = info.prefix.len();
    let stop = input.len().checked_sub(END.len())?;
    if !input.ends_with(END) {
        return None;
    }
    let mut payload_len = 0;
    let mut found = false;
    while pos < stop {
        let (tag, data, next) = chunk(input, pos)?;
        if tag != b"IDAT" || data.is_empty() || data.len() > BLOCK || next > stop {
            return None;
        }
        found |= pos == info.second;
        if next != info.second && next != stop && data.len() != BLOCK {
            return None;
        }
        payload_len += data.len();
        pos = next;
    }
    if !found || input.get(info.prefix.len() + 8..info.prefix.len() + 10)? != [0x78, 1] {
        return None;
    }
    // Allocate only after validating every input chunk, CRC and band boundary.
    let mut compressed = Vec::with_capacity(payload_len);
    let mut pos = info.prefix.len();
    while pos < stop {
        let start = pos + 8;
        let end = start + be(input, pos)?;
        compressed.extend_from_slice(input.get(start..end)?);
        pos = end + 4;
    }
    if compressed.len() != payload_len {
        return None;
    }
    let mut rows = Vec::new();
    ZlibDecoder::new(compressed.as_slice())
        .take((info.rows_len + 1) as u64)
        .read_to_end(&mut rows)
        .ok()?;
    Some(rows)
}

fn adler(rows: &[u8]) -> [u8; 4] {
    let (mut a, mut b) = (1u32, 0u32);
    // Reduce often enough that even a run of 0xff cannot overflow u32.
    for block in rows.chunks(4096) {
        for &byte in block {
            a += u32::from(byte);
            b += a;
        }
        a %= 65521;
        b %= 65521;
    }
    ((b << 16) | a).to_be_bytes()
}

fn restore(info: &Layout<'_>, rows: &[u8], expected: usize) -> Result<Vec<u8>> {
    if rows.len() != info.rows_len || rows.chunks_exact(info.stride).any(|line| line[0] > 4) {
        return Err(Error::Invalid);
    }
    let mut png = info.prefix.to_vec();
    let (first, last) = rows.split_at(rows.len() / 2);
    for (band, final_band) in [(first, false), (last, true)] {
        let mut bytes = deflate::band(band, final_band);
        if bytes.is_empty() {
            return Err(Error::Internal);
        }
        if final_band {
            bytes.extend_from_slice(&adler(rows));
        } else {
            // Reserve room for the zlib header without a second band-sized allocation.
            let n = bytes.len();
            bytes.resize(n + 2, 0);
            bytes.copy_within(..n, 2);
            bytes[..2].copy_from_slice(&[0x78, 1]);
        }
        let target = if final_band {
            expected - END.len()
        } else {
            info.second
        };
        if png.len() + bytes.len() + 12 * bytes.len().div_ceil(BLOCK) != target {
            return Err(Error::Invalid);
        }
        for part in bytes.chunks(BLOCK) {
            png.extend_from_slice(&(part.len() as u32).to_be_bytes());
            let start = png.len();
            png.extend_from_slice(b"IDAT");
            png.extend_from_slice(part);
            png.extend_from_slice(&crc32fast::hash(&png[start..]).to_be_bytes());
        }
    }
    png.extend_from_slice(END);
    Ok(png)
}

pub(crate) fn compress(input: &[u8]) -> Result<Option<Vec<u8>>> {
    if input.len() > MAX {
        return Err(Error::Limit);
    }
    let Some(info) = layout(input, input.len()) else {
        return Ok(None);
    };
    let Some(rows) = filtered(input, &info) else {
        return Ok(None);
    };
    if restore(&info, &rows, input.len()).as_deref() != Ok(input) {
        return Ok(None);
    }
    let packed = media::compress_level(&rows, if input.len() >= 3_000_000 { 3 } else { 6 })?;
    let size = HEADER + info.prefix.len() + packed.len();
    if size > MAX {
        return Ok(None);
    }
    let mut data = Vec::with_capacity(size);
    data.extend_from_slice(b"IDT1");
    data.extend_from_slice(&(info.prefix.len() as u32).to_le_bytes());
    data.extend_from_slice(&(rows.len() as u32).to_le_bytes());
    data.extend_from_slice(&Sha256::digest(input));
    data.extend_from_slice(info.prefix);
    data.extend_from_slice(&packed);
    Ok(Some(data))
}

pub(crate) fn decompress(data: &[u8], expected: usize) -> Result<Vec<u8>> {
    if expected > MAX || data.len() > MAX {
        return Err(Error::Limit);
    }
    if data.len() <= HEADER || data.len() >= expected || !data.starts_with(b"IDT1") {
        return Err(Error::Invalid);
    }
    let field =
        |at| u32::from_le_bytes([data[at], data[at + 1], data[at + 2], data[at + 3]]) as usize;
    let prefix_len = field(4);
    let rows_len = field(8);
    if prefix_len >= data.len() - HEADER || rows_len > ROW_LIMIT {
        return Err(Error::Invalid);
    }
    let (prefix, packed) = data[HEADER..].split_at(prefix_len);
    let info = layout(prefix, expected).ok_or(Error::Invalid)?;
    if info.prefix.len() != prefix_len || info.rows_len != rows_len {
        return Err(Error::Invalid);
    }
    let rows = media::decompress(packed, rows_len)?;
    let png = restore(&info, &rows, expected)?;
    if Sha256::digest(&png)[..] != data[12..HEADER] {
        return Err(Error::Invalid);
    }
    Ok(png)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn append(dst: &mut Vec<u8>, tag: &[u8; 4], bytes: &[u8]) {
        dst.extend_from_slice(&(bytes.len() as u32).to_be_bytes());
        let start = dst.len();
        dst.extend_from_slice(tag);
        dst.extend_from_slice(bytes);
        dst.extend_from_slice(&crc32fast::hash(&dst[start..]).to_be_bytes());
    }

    fn image(depth: u8) -> Vec<u8> {
        let mut png = SIGNATURE.to_vec();
        append(
            &mut png,
            b"IHDR",
            &[0, 0, 0, 32, 0, 0, 1, 0, depth, 6, 0, 0, 0],
        );
        append(&mut png, b"sRGB", &[0]);
        let rows = vec![0; (32 * depth as usize / 2 + 1) * 256];
        let mut first = vec![0x78, 1];
        first.extend(deflate::band(&rows[..rows.len() / 2], false));
        let offset = 40 + 12 + first.len() as u32;
        let index: Vec<_> = [2, 0, 128, 40, 128, 128, offset]
            .into_iter()
            .flat_map(u32::to_be_bytes)
            .collect();
        append(&mut png, b"iDOT", &index);
        append(&mut png, b"IDAT", &first);
        let mut last = deflate::band(&rows[rows.len() / 2..], true);
        last.extend(adler(&rows));
        append(&mut png, b"IDAT", &last);
        png.extend_from_slice(END);
        png
    }

    #[test]
    fn exact_bands_and_tamper_detection() {
        for depth in [8, 16] {
            let png = image(depth);
            let data = compress(&png).unwrap().unwrap();
            assert_eq!(decompress(&data, png.len()).unwrap(), png);
            for end in 0..data.len() {
                assert!(decompress(&data[..end], png.len()).is_err());
            }
            for at in [0, 4, 8, 12, 43, HEADER, HEADER + 20] {
                let mut bad = data.clone();
                bad[at] ^= 0xff;
                assert!(decompress(&bad, png.len()).is_err());
            }
            let mut extra = data.clone();
            extra.push(0);
            assert!(decompress(&extra, png.len()).is_err());
            assert!(decompress(&data, png.len() + 1).is_err());
            assert!(decompress(&data, png.len() - 1).is_err());
            assert!(decompress(&data, usize::MAX).is_err());
            for end in 0..png.len() {
                assert_eq!(compress(&png[..end]).unwrap(), None);
            }
        }
    }

    #[test]
    fn reject_invalid_shape_before_inflation() {
        let png = image(16);
        let info = layout(&png, png.len()).unwrap();
        let offset = info.prefix.len() - 40;
        for (start, pos, value) in [
            (8, 0, u32::MAX),
            (8, 4, 0),
            (8, 4, 257),
            (8, 4, 1 << 24),
            (offset, 0, 3),
            (offset, 8, 1),
            (offset, 12, 41),
            (offset, 24, u32::MAX),
            (offset, 24, 40),
        ] {
            let (tag, body, end) = chunk(&png, start).unwrap();
            let mut changed = body.to_vec();
            changed[pos..pos + 4].copy_from_slice(&value.to_be_bytes());
            let mut bad = png[..start].to_vec();
            append(&mut bad, tag.try_into().unwrap(), &changed);
            bad.extend_from_slice(&png[end..]);
            assert_eq!(compress(&bad).unwrap(), None);
        }
        let mut bad = png.clone();
        bad[offset + 9] ^= 1;
        assert_eq!(compress(&bad).unwrap(), None);
        let mut rows = vec![0; info.rows_len];
        rows[info.stride] = 5;
        assert_eq!(restore(&info, &rows, png.len()), Err(Error::Invalid));
    }
}
