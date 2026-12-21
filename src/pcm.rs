//! Reversible predictor for RIFF/WAVE PCM16. Brotli covers the whole file.
//! Only the sample bytes change, never the chunk headers, metadata or padding.
use crate::{media, Error, Result, MAX};
use std::ops::Range;

struct Layout {
    samples: Range<usize>,
    channels: usize,
}

fn layout(wave: &[u8]) -> Option<Layout> {
    fn u16le(x: &[u8]) -> u16 {
        u16::from_le_bytes([x[0], x[1]])
    }
    fn u32le(x: &[u8]) -> u32 {
        u32::from_le_bytes([x[0], x[1], x[2], x[3]])
    }
    if wave.len() < 12
        || &wave[..4] != b"RIFF"
        || &wave[8..12] != b"WAVE"
        || u32le(&wave[4..]) as usize != wave.len() - 8
    {
        return None;
    }
    let mut at = 12;
    let mut channels = None;
    let mut data = None;
    while at < wave.len() {
        let header = wave.get(at..at + 8)?;
        let len = u32le(&header[4..]) as usize;
        let start = at + 8;
        let end = start.checked_add(len)?;
        let body = wave.get(start..end)?;
        match &header[..4] {
            b"fmt " => {
                // PCM with no extension, optionally an explicit zero cbSize.
                if channels.is_some() || !(len == 16 || (len == 18 && u16le(&body[16..]) == 0)) {
                    return None;
                }
                let count = u16le(&body[2..]);
                let rate = u32le(&body[4..]);
                if u16le(body) != 1
                    || !matches!(count, 1 | 2)
                    || rate == 0
                    || u16le(&body[14..]) != 16
                    || u16le(&body[12..]) != 2 * count
                    || u32le(&body[8..]) != rate.checked_mul(2 * u32::from(count))?
                {
                    return None;
                }
                channels = Some(usize::from(count));
            }
            b"data" => {
                let channels = channels?;
                if data.is_some() || len == 0 || !len.is_multiple_of(2 * channels) {
                    return None;
                }
                data = Some(Layout {
                    samples: start..end,
                    channels,
                });
            }
            _ => {}
        }
        at = end + (len & 1);
    }
    if at == wave.len() {
        data
    } else {
        None
    }
}

// Encoder policy only. Sample up to 4096 adjacent frame pairs across the
// recording. Skip constant signals and require the first differences to
// reduce mean absolute magnitude by at least 25%. This avoids processing
// silence and uncorrelated noise without estimating a full second bitstream.
fn promising(samples: &[u8], channels: usize) -> bool {
    let stride = 2 * channels;
    let frames = samples.len() / stride;
    let step = (frames - 1).div_ceil(4096).max(1);
    let mut magnitude = 0u64;
    let mut differences = 0u64;
    for frame in (1..frames).step_by(step) {
        for channel in 0..channels {
            let at = frame * stride + channel * 2;
            let value = |i: usize| i16::from_le_bytes([samples[i], samples[i + 1]]) as i64;
            let current = value(at);
            magnitude += current.unsigned_abs();
            differences += (current - value(at - stride)).unsigned_abs();
        }
    }
    differences != 0 && differences * 4 <= magnitude * 3
}

// Planes: low bytes for channel 0, then channel 1, followed by the high
// bytes in the same order. Predict each channel independently from zero.
fn predict(samples: &[u8], channels: usize, out: &mut [u8]) {
    let frames = samples.len() / (2 * channels);
    let (low, high) = out.split_at_mut(samples.len() / 2);
    for channel in 0..channels {
        let mut previous = 0i16;
        for (frame, sample) in samples.chunks_exact(2 * channels).enumerate() {
            let i = channel * 2;
            let current = i16::from_le_bytes([sample[i], sample[i + 1]]);
            let delta = current.wrapping_sub(previous);
            previous = current;
            let zigzag = ((delta << 1) ^ (delta >> 15)) as u16;
            let index = channel * frames + frame;
            [low[index], high[index]] = zigzag.to_le_bytes();
        }
    }
}

fn restore(planes: &[u8], channels: usize, samples: &mut [u8]) {
    let frames = planes.len() / (2 * channels);
    let (low, high) = planes.split_at(planes.len() / 2);
    for channel in 0..channels {
        let mut previous = 0i16;
        for (frame, sample) in samples.chunks_exact_mut(2 * channels).enumerate() {
            let index = channel * frames + frame;
            let zigzag = u16::from_le_bytes([low[index], high[index]]);
            let delta = (zigzag >> 1) as i16 ^ -((zigzag & 1) as i16);
            previous = previous.wrapping_add(delta);
            let i = channel * 2;
            sample[i..i + 2].copy_from_slice(&previous.to_le_bytes());
        }
    }
}

pub(crate) fn compress(input: &[u8], auto: bool) -> Result<Option<Vec<u8>>> {
    if input.len() > MAX {
        return Err(Error::Limit);
    }
    let Some(Layout { samples, channels }) = layout(input) else {
        return Ok(None);
    };
    if auto && !promising(&input[samples.clone()], channels) {
        return Ok(None);
    }
    let mut wave = input.to_vec();
    predict(&input[samples.clone()], channels, &mut wave[samples]);
    media::compress_level(&wave, 5).map(Some)
}

pub(crate) fn decompress(data: &[u8], expected: usize) -> Result<Vec<u8>> {
    let mut wave = media::decompress(data, expected)?;
    let Layout { samples, channels } = layout(&wave).ok_or(Error::Invalid)?;
    let planes = wave[samples.clone()].to_vec();
    restore(&planes, channels, &mut wave[samples]);
    Ok(wave)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn chunk(wave: &mut Vec<u8>, tag: &[u8; 4], bytes: &[u8]) {
        wave.extend_from_slice(tag);
        wave.extend_from_slice(&(bytes.len() as u32).to_le_bytes());
        wave.extend_from_slice(bytes);
        if bytes.len() % 2 == 1 {
            wave.push(0xa5);
        }
        fix_length(wave);
    }

    fn fix_length(wave: &mut [u8]) {
        let size = (wave.len() - 8) as u32;
        wave[4..8].copy_from_slice(&size.to_le_bytes());
    }

    fn wav(channels: u16, samples: &[i16]) -> Vec<u8> {
        let mut wave = b"RIFF....WAVE".to_vec();
        let mut fmt = Vec::new();
        fmt.extend_from_slice(&1u16.to_le_bytes());
        fmt.extend_from_slice(&channels.to_le_bytes());
        fmt.extend_from_slice(&48000u32.to_le_bytes());
        fmt.extend_from_slice(&(96000 * u32::from(channels)).to_le_bytes());
        fmt.extend_from_slice(&(2 * channels).to_le_bytes());
        fmt.extend_from_slice(&16u16.to_le_bytes());
        chunk(&mut wave, b"fmt ", &fmt);
        chunk(&mut wave, b"JUNK", b"odd");
        let pcm: Vec<_> = samples.iter().flat_map(|x| x.to_le_bytes()).collect();
        chunk(&mut wave, b"data", &pcm);
        chunk(&mut wave, b"LIST", b"after");
        wave
    }

    #[test]
    fn stereo_vector_wraps_and_preserves_every_other_byte() {
        let wave = wav(2, &[0, -1, i16::MIN, 5, i16::MAX, 13, 0, i16::MIN]);
        let payload = compress(&wave, false).unwrap().unwrap();
        let mut expected = wave.clone();
        let range = layout(&wave).unwrap().samples;
        expected[range]
            .copy_from_slice(&[0, 255, 1, 253, 1, 12, 16, 230, 0, 255, 0, 255, 0, 0, 0, 255]);
        assert_eq!(media::decompress(&payload, wave.len()).unwrap(), expected);
        assert_eq!(decompress(&payload, wave.len()).unwrap(), wave);
    }

    #[test]
    fn ramp_and_extended_format_roundtrip() {
        for channels in [1, 2] {
            let samples: Vec<_> = (0..8192i16).flat_map(|x| [x, -x]).collect();
            let samples = if channels == 1 {
                (0..8192i16).collect()
            } else {
                samples
            };
            let mut wave = wav(channels, &samples);
            wave.splice(36..36, [0, 0]);
            wave[16] = 18;
            fix_length(&mut wave);
            let payload = compress(&wave, true).unwrap().unwrap();
            assert!(payload.len() < wave.len());
            assert_eq!(decompress(&payload, wave.len()).unwrap(), wave);
        }
    }

    #[test]
    fn skip_silence_and_noise_only_in_auto() {
        let mut seed = 42u32;
        let noise: Vec<i16> = (0..8192)
            .map(|_| {
                seed = seed.wrapping_mul(1664525).wrapping_add(1013904223);
                (seed >> 16) as i16
            })
            .collect();
        for wave in [wav(2, &[0; 8192]), wav(1, &noise), wav(1, &[i16::MIN])] {
            assert_eq!(compress(&wave, true), Ok(None));
            let payload = compress(&wave, false).unwrap().unwrap();
            assert_eq!(decompress(&payload, wave.len()).unwrap(), wave);
        }
    }

    fn malformed(wave: &[u8]) {
        assert_eq!(compress(wave, false), Ok(None));
        let payload = media::compress_level(wave, 5).unwrap();
        assert_eq!(decompress(&payload, wave.len()), Err(Error::Invalid));
    }

    #[test]
    fn malformed_layouts_and_chunk_boundaries() {
        let wave = wav(2, &[42, -42]);
        for cut in 0..wave.len() {
            assert_eq!(compress(&wave[..cut], false), Ok(None));
        }
        malformed(&wav(1, &[]));
        malformed(&wav(2, &[1, 2, 3]));
        for offset in [0, 4, 8, 12, 16, 20, 22, 24, 28, 32, 34, 48, 52] {
            let mut bad = wave.clone();
            bad[offset] ^= 0x80;
            malformed(&bad);
        }
        let mut bad = wave.clone();
        bad[40..44].copy_from_slice(&u32::MAX.to_le_bytes());
        malformed(&bad);
        let mut bad = wave.clone();
        bad[24..28].copy_from_slice(&u32::MAX.to_le_bytes());
        malformed(&bad);
        let mut bad = wave.clone();
        bad.pop();
        fix_length(&mut bad);
        malformed(&bad);
        let mut bad = wave.clone();
        chunk(&mut bad, b"data", &[0; 4]);
        malformed(&bad);
        let mut bad = wave.clone();
        chunk(&mut bad, b"fmt ", &wave[20..36]);
        malformed(&bad);
    }

    #[test]
    fn strict_brotli_stream_and_size_limits() {
        let wave = wav(1, &[12; 512]);
        let payload = compress(&wave, false).unwrap().unwrap();
        for n in [0, wave.len() - 1, wave.len() + 1] {
            assert_eq!(decompress(&payload, n), Err(Error::Invalid));
        }
        assert_eq!(decompress(&payload, MAX + 1), Err(Error::Limit));
        assert_eq!(
            decompress(&payload[..payload.len() - 1], wave.len()),
            Err(Error::Invalid)
        );
        let mut trailing = payload;
        trailing.push(0);
        assert_eq!(decompress(&trailing, wave.len()), Err(Error::Invalid));
    }
}
