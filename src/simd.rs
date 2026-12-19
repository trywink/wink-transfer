//! Reversible RGBA16 row predictor. Planes are low bytes then high bytes.
fn valid(n: usize, row: usize) -> crate::Result<()> {
    if row == 0 || !row.is_multiple_of(4) || !n.is_multiple_of(row) {
        return Err(crate::Error::Invalid);
    }
    if n > crate::MAX / 2 {
        return Err(crate::Error::Limit);
    }
    Ok(())
}
fn zig(d: u16) -> u16 {
    (d << 1) ^ ((d as i16 >> 15) as u16)
}
fn unzig(z: u16) -> u16 {
    (z >> 1) ^ 0u16.wrapping_sub(z & 1)
}
pub fn forward(samples: &[u16], row_samples: usize) -> crate::Result<Vec<u8>> {
    valid(samples.len(), row_samples)?;
    #[cfg(all(feature = "simd", target_arch = "aarch64"))]
    if std::arch::is_aarch64_feature_detected!("neon") {
        // SAFETY: valid() bounds rows, the runtime check ensures NEON is present.
        return Ok(unsafe { forward_neon(samples, row_samples) });
    }
    Ok(forward_scalar(samples, row_samples))
}
fn forward_scalar(s: &[u16], row: usize) -> Vec<u8> {
    let n = s.len();
    let mut out = vec![0; n * 2];
    for i in 0..n {
        let p = if i % row < 4 { 0 } else { s[i - 4] };
        let z = zig(s[i].wrapping_sub(p));
        out[i] = z as u8;
        out[n + i] = (z >> 8) as u8;
    }
    out
}
#[cfg(test)]
pub fn inverse(bytes: &[u8], row_samples: usize) -> crate::Result<Vec<u16>> {
    if !bytes.len().is_multiple_of(2) {
        return Err(crate::Error::Invalid);
    }
    let n = bytes.len() / 2;
    valid(n, row_samples)?;
    let mut out = vec![0u16; n];
    for i in 0..n {
        let z = u16::from_le_bytes([bytes[i], bytes[n + i]]);
        let p = if i % row_samples < 4 { 0 } else { out[i - 4] };
        out[i] = p.wrapping_add(unzig(z));
    }
    Ok(out)
}
/// Decode directly to PNG's big-endian byte layout, avoiding a sample buffer.
pub fn inverse_be(bytes: &[u8], row_samples: usize) -> crate::Result<Vec<u8>> {
    if !bytes.len().is_multiple_of(2) {
        return Err(crate::Error::Invalid);
    }
    let n = bytes.len() / 2;
    valid(n, row_samples)?;
    let mut out = vec![0; bytes.len()];
    for i in 0..n {
        let z = u16::from_le_bytes([bytes[i], bytes[n + i]]);
        let p = if i % row_samples < 4 {
            0
        } else {
            u16::from_be_bytes([out[2 * (i - 4)], out[2 * (i - 4) + 1]])
        };
        out[2 * i..2 * i + 2].copy_from_slice(&p.wrapping_add(unzig(z)).to_be_bytes());
    }
    Ok(out)
}
// Internal kernel, no callbacks across the ABI.
#[cfg(all(target_arch = "aarch64", any(test, feature = "simd")))]
#[target_feature(enable = "neon")]
unsafe fn forward_neon(s: &[u16], row: usize) -> Vec<u8> {
    use std::arch::aarch64::*;
    let n = s.len();
    let mut out = vec![0; n * 2];
    for start in (0..n).step_by(row) {
        let mut j = 0;
        while j < row {
            let i = start + j;
            if j >= 4 && j + 8 <= row {
                let a = vld1q_u16(s.as_ptr().add(i));
                let p = vld1q_u16(s.as_ptr().add(i - 4));
                let d = vsubq_u16(a, p);
                let z = veorq_u16(
                    vshlq_n_u16::<1>(d),
                    vreinterpretq_u16_s16(vshrq_n_s16::<15>(vreinterpretq_s16_u16(d))),
                );
                vst1_u8(out.as_mut_ptr().add(i), vmovn_u16(z));
                vst1_u8(out.as_mut_ptr().add(n + i), vshrn_n_u16::<8>(z));
                j += 8;
            } else {
                let p = if j < 4 { 0 } else { s[i - 4] };
                let z = zig(s[i].wrapping_sub(p));
                out[i] = z as u8;
                out[n + i] = (z >> 8) as u8;
                j += 1;
            }
        }
    }
    out
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn roundtrip() {
        for row in [4, 8, 12, 16, 20, 36, 260] {
            for rows in [0, 1, 2, 7] {
                let mut seed = 42u32;
                let s: Vec<u16> = (0..row * rows)
                    .map(|_| {
                        seed = seed.wrapping_mul(1664525).wrapping_add(1013904223);
                        seed as u16
                    })
                    .collect();
                let b = forward_scalar(&s, row);
                assert_eq!(forward(&s, row).unwrap(), b);
                assert_eq!(inverse(&b, row).unwrap(), s);
                let expected: Vec<u8> = s.iter().flat_map(|v| v.to_be_bytes()).collect();
                assert_eq!(inverse_be(&b, row).unwrap(), expected);
                #[cfg(target_arch = "aarch64")]
                assert_eq!(unsafe { forward_neon(&s, row) }, b);
            }
        }
    }
    #[test]
    fn boundaries() {
        let s = vec![0, 65535, 32768, 32767, 65535, 0, 32767, 32768];
        assert_eq!(inverse(&forward(&s, 8).unwrap(), 8).unwrap(), s);
        assert!(forward(&s, 0).is_err());
        assert!(forward(&s, 3).is_err());
        assert!(forward(&s, 12).is_err());
        assert!(inverse(&[0], 4).is_err());
        assert!(inverse_be(&[0], 4).is_err());
        assert!(inverse_be(&[0; 8], 0).is_err());
        assert!(inverse_be(&[0; 8], 3).is_err());
        assert!(inverse_be(&[0; 8], 8).is_err());
        assert_eq!(
            forward(&[1, 2, 3, 4], 4).unwrap(),
            vec![2, 4, 6, 8, 0, 0, 0, 0]
        );
    }
    #[test]
    #[ignore]
    fn benchmark() {
        let s: Vec<u16> = (0..1024 * 1024).map(|i| i as u16).collect();
        let now = std::time::Instant::now();
        for _ in 0..100 {
            std::hint::black_box(forward_scalar(std::hint::black_box(&s), 4096));
        }
        eprintln!("scalar 100 x 2MiB: {:?}", now.elapsed());
        #[cfg(target_arch = "aarch64")]
        {
            let now = std::time::Instant::now();
            for _ in 0..100 {
                std::hint::black_box(unsafe { forward_neon(std::hint::black_box(&s), 4096) });
            }
            eprintln!("NEON 100 x 2MiB: {:?}", now.elapsed());
        }
    }
}
