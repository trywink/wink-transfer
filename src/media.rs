//! Bounded Brotli encoding for byte-exact media files.
use crate::{Error, Result, MAX};
use std::io::Write;

pub fn compress(input: &[u8]) -> Result<Vec<u8>> {
    compress_level(input, 9)
}
pub(crate) fn compress_level(input: &[u8], level: u32) -> Result<Vec<u8>> {
    if input.len() > MAX {
        return Err(Error::Limit);
    }
    let mut output = Vec::new();
    {
        let mut writer = brotli::CompressorWriter::new(&mut output, 4096, level, 22);
        writer.write_all(input).map_err(|_| Error::Internal)?;
        writer.flush().map_err(|_| Error::Internal)?;
    }
    Ok(output)
}

pub fn decompress(data: &[u8], expected: usize) -> Result<Vec<u8>> {
    if expected > MAX || data.len() > MAX {
        return Err(Error::Limit);
    }
    // Refuse the nonstandard large-window extension before decoder allocation.
    if data.first().is_some_and(|b| b & 0x7f == 0x11) {
        return Err(Error::Invalid);
    }
    let mut state = brotli::BrotliState::new_strict(
        brotli::HeapAlloc::<u8>::default(),
        brotli::HeapAlloc::<u32>::default(),
        brotli::HeapAlloc::<brotli::HuffmanCode>::default(),
    );
    let mut available_in = data.len();
    let mut input_offset = 0;
    let mut total_out = 0;
    let mut output = Vec::with_capacity(expected.min(65536));
    let mut chunk = [0u8; 8192];
    loop {
        let mut available_out = chunk.len().min(expected - output.len() + 1);
        let mut output_offset = 0;
        let result = brotli::BrotliDecompressStream(
            &mut available_in,
            &mut input_offset,
            data,
            &mut available_out,
            &mut output_offset,
            &mut chunk,
            &mut total_out,
            &mut state,
        );
        if output_offset > expected - output.len() {
            return Err(Error::Invalid);
        }
        output.extend_from_slice(&chunk[..output_offset]);
        match result {
            brotli::BrotliResult::ResultSuccess => {
                if output.len() != expected || input_offset != data.len() || available_in != 0 {
                    return Err(Error::Invalid);
                }
                break;
            }
            brotli::BrotliResult::NeedsMoreOutput if output_offset > 0 => {}
            _ => return Err(Error::Invalid),
        }
    }
    Ok(output)
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn roundtrips_and_rejects_bad_lengths() {
        for input in [Vec::new(), vec![7; 100000], (0..=255).collect()] {
            let encoded = compress(&input).unwrap();
            assert_eq!(decompress(&encoded, input.len()).unwrap(), input);
            assert!(decompress(&encoded, input.len() + 1).is_err());
            if !input.is_empty() {
                assert!(decompress(&encoded, input.len() - 1).is_err());
            }
            for cut in 0..encoded.len() {
                assert!(decompress(&encoded[..cut], input.len()).is_err());
            }
            let mut trailing = encoded.clone();
            trailing.push(0);
            assert!(decompress(&trailing, input.len()).is_err());
            let mut concatenated = encoded.clone();
            concatenated.extend_from_slice(&encoded);
            assert!(decompress(&concatenated, input.len()).is_err());
        }
    }
    #[test]
    fn strict_stream_end_after_multiple_output_chunks() {
        let input: Vec<u8> = (0..100_003).map(|i| (i * 31) as u8).collect();
        let encoded = compress(&input).unwrap();
        assert_eq!(decompress(&encoded, input.len()).unwrap(), input);
        for suffix in [vec![0], compress(&[]).unwrap(), compress(b"other").unwrap()] {
            let mut joined = encoded.clone();
            joined.extend_from_slice(&suffix);
            assert_eq!(decompress(&joined, input.len()), Err(Error::Invalid));
        }
        for expected in [0, 8191, 8192, 8193, input.len() - 1, input.len() + 1] {
            assert_eq!(decompress(&encoded, expected), Err(Error::Invalid));
        }
    }
    #[test]
    fn exact_boundaries() {
        for len in [8191, 8192, 8193, 16384] {
            let input = vec![42; len];
            let encoded = compress(&input).unwrap();
            assert_eq!(decompress(&encoded, len).unwrap(), input);
        }
    }
    #[test]
    fn rejects_limits_and_invalid_streams() {
        assert_eq!(decompress(&[], MAX + 1), Err(Error::Limit));
        for marker in [0x11, 0x91] {
            assert_eq!(decompress(&[marker, 30, 0], 1), Err(Error::Invalid));
        }
        assert!(decompress(&[255; 32], 0).is_err());
    }
}
