//! Version 1 bounded, checksummed transfer packet. See WIRE.md.
use crate::{Error, Result, MAX};
pub(crate) const HEADER: usize = 36;
#[derive(Debug)]
pub struct Packet<'a> {
    pub kind: u32,
    pub codec: u8,
    pub main: &'a [u8],
    pub audio: &'a [u8],
    pub original_main: usize,
    pub original_audio: usize,
}
fn validate(kind: u32, codec: u8, m: usize, a: usize, om: usize, oa: usize) -> Result<()> {
    if kind > 8 || codec > 5 {
        return Err(Error::Unsupported);
    }
    if m == 0 || om == 0 {
        return Err(Error::Invalid);
    }
    if m.checked_add(a).filter(|&n| n <= MAX).is_none()
        || om.checked_add(oa).filter(|&n| n <= MAX).is_none()
    {
        return Err(Error::Limit);
    }
    if kind != 3 && (a != 0 || oa != 0) {
        return Err(Error::Invalid);
    }
    let valid = match codec {
        0 => m == om && a == oa,
        5 => kind == 7 && m < om,
        1 | 2 | 4 => kind == 1 && m < om && a == 0 && oa == 0,
        3 => {
            (matches!(kind, 0 | 2 | 4..=8) && m < om && a == 0 && oa == 0)
                || (kind == 3 && m == om && a > 0 && a < oa)
        }
        _ => false,
    };
    if !valid {
        return Err(Error::Invalid);
    }
    Ok(())
}
fn checksum(header: &[u8], payload: &[u8]) -> u32 {
    let mut crc = crc32fast::Hasher::new();
    crc.update(header);
    crc.update(payload);
    crc.finalize()
}
pub(crate) fn prefix(
    kind: u32,
    codec: u8,
    m: usize,
    a: usize,
    original_main: usize,
    original_audio: usize,
) -> Result<[u8; HEADER]> {
    validate(kind, codec, m, a, original_main, original_audio)?;
    let mut out = [0; HEADER];
    out[..4].copy_from_slice(b"WNKT");
    out[4] = 1;
    out[5] = codec;
    let fields = [
        kind,
        m as u32,
        a as u32,
        original_main as u32,
        original_audio as u32,
    ];
    for (field, value) in out[8..28].chunks_exact_mut(4).zip(fields) {
        field.copy_from_slice(&value.to_le_bytes());
    }
    Ok(out)
}
pub fn encode(
    kind: u32,
    codec: u8,
    main: &[u8],
    audio: &[u8],
    original_main: usize,
    original_audio: usize,
) -> Result<Vec<u8>> {
    let mut out = Vec::with_capacity(HEADER + main.len() + audio.len());
    out.extend_from_slice(&prefix(
        kind,
        codec,
        main.len(),
        audio.len(),
        original_main,
        original_audio,
    )?);
    out.extend_from_slice(main);
    out.extend_from_slice(audio);
    let crc = checksum(&out[..32], &out[HEADER..]);
    out[32..36].copy_from_slice(&crc.to_le_bytes());
    Ok(out)
}
pub(crate) fn parse_header(data: &[u8]) -> Result<(u32, u8, usize, usize, usize, usize, u32)> {
    if data.len() < HEADER || &data[..4] != b"WNKT" {
        return Err(Error::Invalid);
    }
    if data[4] != 1 {
        return Err(Error::Unsupported);
    }
    if data[6..8] != [0, 0] || data[28..32] != [0; 4] {
        return Err(Error::Invalid);
    }
    let read = |i: usize| u32::from_le_bytes(data[i..i + 4].try_into().unwrap());
    let kind = read(8);
    let m = read(12) as usize;
    let a = read(16) as usize;
    let om = read(20) as usize;
    let oa = read(24) as usize;
    validate(kind, data[5], m, a, om, oa)?;
    Ok((kind, data[5], m, a, om, oa, read(32)))
}
pub fn decode(data: &[u8]) -> Result<Packet<'_>> {
    if data.len() > MAX + 64 {
        return Err(Error::Limit);
    }
    let (kind, _, m, a, om, oa, expected) = parse_header(data)?;
    if HEADER + m + a != data.len() || checksum(&data[..32], &data[HEADER..]) != expected {
        return Err(Error::Invalid);
    }
    Ok(Packet {
        kind,
        codec: data[5],
        main: &data[HEADER..HEADER + m],
        audio: &data[HEADER + m..],
        original_main: om,
        original_audio: oa,
    })
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn roundtrip() {
        for (k, c, m, a, om, oa) in [
            (0, 0, &b"raw"[..], &b""[..], 3, 0),
            (1, 1, b"x", b"", 5, 0),
            (1, 2, b"x", b"", 5, 0),
            (2, 3, b"x", b"", 5, 0),
            (3, 3, b"vid", b"x", 3, 5),
            (3, 0, b"vid", b"audio", 3, 5),
        ] {
            let b = encode(k, c, m, a, om, oa).unwrap();
            let p = decode(&b).unwrap();
            assert_eq!(
                (
                    p.kind,
                    p.codec,
                    p.main,
                    p.audio,
                    p.original_main,
                    p.original_audio
                ),
                (k, c, m, a, om, oa)
            );
        }
    }
    #[test]
    fn corruption_and_truncation() {
        let b = encode(0, 0, b"hello", b"", 5, 0).unwrap();
        for n in 0..b.len() {
            assert!(decode(&b[..n]).is_err());
        }
        for i in 0..b.len() {
            let mut bad = b.clone();
            bad[i] ^= 1;
            assert!(decode(&bad).is_err(), "offset {i}");
        }
        let mut bad = b.clone();
        bad.push(0);
        assert!(decode(&bad).is_err());
    }
    #[test]
    fn constraints() {
        assert!(encode(0, 0, b"", b"", 0, 0).is_err());
        assert!(encode(0, 0, b"x", b"a", 1, 1).is_err());
        assert!(encode(1, 1, b"x", b"", 1, 0).is_err());
        assert!(encode(3, 3, b"x", b"", 1, 1).is_err());
        assert!(encode(2, 3, b"x", b"", MAX + 1, 0).is_err());
        assert!(encode(9, 0, b"x", b"", 1, 0).is_err());
    }
}
