//! Conservative pixel-exact PNG transport. Metadata-bearing PNGs pass through.
use crate::{CodecSupport, Error, Result, MAX};
use std::io::Cursor;
fn plain(b: &[u8]) -> bool {
    if !b.starts_with(b"\x89PNG\r\n\x1a\n") {
        return false;
    }
    let mut p = 8;
    while p + 12 <= b.len() {
        let n = u32::from_be_bytes(b[p..p + 4].try_into().unwrap()) as usize;
        let Some(end) = p.checked_add(n).and_then(|v| v.checked_add(12)) else {
            return false;
        };
        if end > b.len() {
            return false;
        }
        if crc32fast::hash(&b[p + 4..end - 4])
            != u32::from_be_bytes(b[end - 4..end].try_into().unwrap())
        {
            return false;
        }
        let t = &b[p + 4..p + 8];
        if t != b"IHDR" && t != b"IDAT" && t != b"IEND" {
            return false;
        }
        p = end;
        if t == b"IEND" {
            return n == 0 && p == b.len();
        }
    }
    false
}
fn size(w: u32, h: u32, c: usize) -> Result<usize> {
    let n = (w as usize)
        .checked_mul(h as usize)
        .and_then(|n| n.checked_mul(c))
        .ok_or(Error::Limit)?;
    if w == 0 || h == 0 || n > MAX / 4 {
        return Err(Error::Limit);
    }
    Ok(n)
}
pub fn compress(input: &[u8], supported: CodecSupport) -> Result<Option<(u8, Vec<u8>)>> {
    if input.len() > MAX {
        return Err(Error::Limit);
    }
    if !plain(input) {
        return Ok(None);
    }
    let mut decoder = png::Decoder::new(Cursor::new(input));
    decoder.set_limits(png::Limits { bytes: MAX / 4 });
    let mut reader = match decoder.read_info() {
        Ok(r) => r,
        Err(_) => return Ok(None),
    };
    let info = reader.info();
    let (w, h, color, depth) = (info.width, info.height, info.color_type, info.bit_depth);
    let channels = match color {
        png::ColorType::Rgb => 3,
        png::ColorType::Rgba => 4,
        _ => return Ok(None),
    };
    let bytes = match depth {
        png::BitDepth::Eight if supported.contains(CodecSupport::WEBP_LOSSLESS) => 1,
        png::BitDepth::Sixteen
            if channels == 4 && supported.contains(CodecSupport::DELTA_BROTLI6) =>
        {
            2
        }
        _ => return Ok(None),
    };
    let n = match size(w, h, channels * bytes) {
        Ok(n) => n,
        Err(_) => return Ok(None),
    };
    if reader.output_buffer_size() != Some(n) {
        return Ok(None);
    }
    let mut pixels = vec![0; n];
    if reader.next_frame(&mut pixels).is_err() {
        return Ok(None);
    }
    let mut out = Vec::new();
    out.extend_from_slice(b"WPI1");
    out.extend_from_slice(&w.to_le_bytes());
    out.extend_from_slice(&h.to_le_bytes());
    out.push(channels as u8);
    let codec = if bytes == 1 {
        let ct = if channels == 3 {
            image_webp::ColorType::Rgb8
        } else {
            image_webp::ColorType::Rgba8
        };
        if image_webp::WebPEncoder::new(&mut out)
            .encode(&pixels, w, h, ct)
            .is_err()
        {
            return Ok(None);
        }
        if simple_lossless(&out[13..]).is_err() {
            return Ok(None);
        }
        1
    } else {
        let samples: Vec<u16> = pixels
            .chunks_exact(2)
            .map(|p| u16::from_be_bytes([p[0], p[1]]))
            .collect();
        drop(pixels);
        let transformed = crate::simd::forward(&samples, w as usize * 4)?;
        drop(samples);
        out.extend_from_slice(&crate::media::compress_level(&transformed, 6)?);
        2
    };
    Ok(Some((codec, out)))
}
// WPI1 admits only the simple single-frame lossless WebP envelope we emit.
fn simple_lossless(b: &[u8]) -> Result<()> {
    if b.len() < 26
        || &b[..4] != b"RIFF"
        || &b[8..16] != b"WEBPVP8L"
        || b[20] != 0x2f
        || u32::from_le_bytes(b[4..8].try_into().unwrap()) as usize != b.len() - 8
    {
        return Err(Error::Invalid);
    }
    let size = u32::from_le_bytes(b[16..20].try_into().unwrap()) as usize;
    // Only the pinned encoder's fixed subtract-green + predictor prefix.
    // In particular this rules out attacker-selected meta-Huffman group maps.
    if size < 10
        || b.get(25..30) != Some(&[0xcd, 0x55, 0x20, 0x22, 0x02][..])
        || size.checked_add(size & 1) != Some(b.len() - 20)
        || (size & 1 == 1 && b.last() != Some(&0))
    {
        return Err(Error::Invalid);
    }
    Ok(())
}
pub fn decompress(codec: u8, data: &[u8], expected: usize) -> Result<Vec<u8>> {
    if expected > MAX || data.len() > MAX {
        return Err(Error::Limit);
    }
    if data.len() < 13 || &data[..4] != b"WPI1" {
        return Err(Error::Invalid);
    }
    let w = u32::from_le_bytes(data[4..8].try_into().unwrap());
    let h = u32::from_le_bytes(data[8..12].try_into().unwrap());
    let c = data[12] as usize;
    if c != 3 && c != 4 {
        return Err(Error::Invalid);
    }
    let depth = match codec {
        1 => png::BitDepth::Eight,
        2 if c == 4 => png::BitDepth::Sixteen,
        _ => return Err(Error::Unsupported),
    };
    let n = size(w, h, c * if codec == 2 { 2 } else { 1 })?;
    let pixels = if codec == 1 {
        simple_lossless(&data[13..])?;
        let mut d =
            image_webp::WebPDecoder::new(Cursor::new(&data[13..])).map_err(|_| Error::Invalid)?;
        d.set_memory_limit(MAX);
        if d.is_animated()
            || d.is_lossy()
            || d.dimensions() != (w, h)
            || d.has_alpha() != (c == 4)
            || d.output_buffer_size() != Some(n)
        {
            return Err(Error::Invalid);
        }
        let mut p = vec![0; n];
        d.read_image(&mut p).map_err(|_| Error::Invalid)?;
        p
    } else {
        let b = crate::media::decompress(&data[13..], n)?;
        crate::simd::inverse_be(&b, w as usize * 4)?
    };
    let mut out = Vec::new();
    {
        let mut e = png::Encoder::new(&mut out, w, h);
        e.set_compression(png::Compression::Fast);
        e.set_depth(depth);
        e.set_color(if c == 3 {
            png::ColorType::Rgb
        } else {
            png::ColorType::Rgba
        });
        let mut writer = e.write_header().map_err(|_| Error::Invalid)?;
        writer
            .write_image_data(&pixels)
            .map_err(|_| Error::Invalid)?;
    }
    if out.len() > MAX {
        return Err(Error::Limit);
    }
    Ok(out)
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn strict_riff() {
        let mut b = Vec::new();
        image_webp::WebPEncoder::new(&mut b)
            .encode(&[1, 2, 3, 4], 1, 1, image_webp::ColorType::Rgba8)
            .unwrap();
        simple_lossless(&b).unwrap();
        for i in [0, 4, 8, 12, 16, 20, 25, 26, 27, 28, 29] {
            let mut bad = b.clone();
            bad[i] ^= 2;
            assert!(simple_lossless(&bad).is_err());
        }
        let mut extra = b.clone();
        extra.extend_from_slice(&[0; 2]);
        let len = (extra.len() - 8) as u32;
        extra[4..8].copy_from_slice(&len.to_le_bytes());
        assert!(simple_lossless(&extra).is_err());
        b[16..20].copy_from_slice(&u32::MAX.to_le_bytes());
        assert!(simple_lossless(&b).is_err());
    }
    #[test]
    fn malformed() {
        assert!(compress(b"bad", CodecSupport::ALL).unwrap().is_none());
        assert!(decompress(1, b"bad", 3).is_err());
    }
    #[test]
    fn dimensions() {
        assert!(size(u32::MAX, u32::MAX, 8).is_err());
        assert!(size(0, 1, 4).is_err());
    }
    #[test]
    fn rgb_roundtrip() {
        let p = vec![17; 128 * 128 * 3];
        let mut b = Vec::new();
        {
            let mut e = png::Encoder::new(&mut b, 128, 128);
            e.set_color(png::ColorType::Rgb);
            e.set_depth(png::BitDepth::Eight);
            e.write_header().unwrap().write_image_data(&p).unwrap();
        }
        if let Some((c, d)) = compress(&b, CodecSupport::ALL).unwrap() {
            let out = decompress(c, &d, b.len()).unwrap();
            let mut r = png::Decoder::new(Cursor::new(out)).read_info().unwrap();
            let mut actual = vec![0; p.len()];
            r.next_frame(&mut actual).unwrap();
            assert_eq!(actual, p);
        }
    }
}
