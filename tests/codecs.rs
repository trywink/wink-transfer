use png::{BitDepth, ColorType};
use wink_transfer::{
    pack, pack_with_codec, unpack, Codec, CodecError, CodecResult, CodecSupport as Support, Error,
};

fn png(color: ColorType, depth: BitDepth, tagged: bool, width: u32) -> Vec<u8> {
    let mut bytes = Vec::new();
    let mut encoder = png::Encoder::new(&mut bytes, width, width);
    encoder.set_color(color);
    encoder.set_depth(depth);
    if width > 1 {
        encoder.set_compression(png::Compression::NoCompression);
    }
    if tagged {
        encoder.set_source_srgb(png::SrgbRenderingIntent::Perceptual);
    }
    let stride = color.samples() * if depth == BitDepth::Sixteen { 2 } else { 1 };
    let pixels = vec![37; (width * width) as usize * stride];
    encoder
        .write_header()
        .unwrap()
        .write_image_data(&pixels)
        .unwrap();
    bytes
}

#[test]
fn request_and_capability_values_are_checked() {
    for (number, codec) in [
        (0, Codec::Auto),
        (1, Codec::Original),
        (2, Codec::WebpLossless),
        (3, Codec::DeltaBrotli6),
        (4, Codec::Brotli9),
        (5, Codec::PngExact),
        (6, Codec::DeltaPcm),
    ] {
        assert_eq!(Codec::try_from(number), Ok(codec));
        assert_eq!(codec as u32, number);
    }
    for value in [7, 255, u32::MAX] {
        assert_eq!(Codec::try_from(value), Err(Error::Unsupported));
    }
    assert_eq!(Support::NONE.bits(), 0);
    assert_eq!(Support::ORIGINAL.bits(), 1);
    assert_eq!(Support::WEBP_LOSSLESS.bits(), 2);
    assert_eq!(Support::DELTA_BROTLI6.bits(), 4);
    assert_eq!(Support::BROTLI9.bits(), 8);
    assert_eq!(Support::ALL.bits(), 63);
    assert_eq!(
        Support::ORIGINAL | Support::BROTLI9,
        Support::try_from(9).unwrap()
    );
    for bits in [64, 65, u32::MAX] {
        assert_eq!(Support::try_from(bits), Err(Error::Unsupported));
    }
}

#[test]
fn every_request_and_receiver_mask() {
    use Codec::*;
    use CodecError::{CodecUnavailable, NoGain};
    let voice = vec![0; 4096];
    let webp = png(ColorType::Rgb, BitDepth::Eight, false, 32);
    let delta = png(ColorType::Rgba, BitDepth::Sixteen, false, 32);
    let tiny = png(ColorType::Rgba, BitDepth::Eight, false, 2);
    let tagged = png(ColorType::Rgba, BitDepth::Eight, true, 32);
    let rgb16 = png(ColorType::Rgb, BitDepth::Sixteen, false, 32);
    // Each row names the only possible transform and its expected v1 wire ID.
    type Row<'a> = (u32, &'a [u8], &'a [u8], Codec, CodecResult<u8>);
    let rows: &[Row<'_>] = &[
        (0, b"raw", b"", Brotli9, Err(NoGain)),
        (0, &voice, b"", Brotli9, Ok(3)),
        (1, &webp, b"", WebpLossless, Ok(1)),
        (1, &delta, b"", DeltaBrotli6, Ok(2)),
        (1, &tiny, b"", WebpLossless, Err(NoGain)),
        (1, &tagged, b"", Auto, Err(CodecUnavailable)),
        (1, &rgb16, b"", Auto, Err(CodecUnavailable)),
        (2, &voice, b"", Brotli9, Ok(3)),
        (2, b"a", b"", Brotli9, Err(NoGain)),
        (3, b"video", b"", Auto, Err(CodecUnavailable)),
        (3, b"video", &voice, Brotli9, Ok(3)),
        (3, b"video", b"a", Brotli9, Err(NoGain)),
    ];
    for &(kind, main, side, transform, outcome) in rows {
        for bits in 0..=63 {
            let support = Support::try_from(bits).unwrap();
            let available = |codec| match codec {
                Original => bits & 1 != 0,
                WebpLossless => bits & 2 != 0,
                DeltaBrotli6 => bits & 4 != 0,
                Brotli9 => bits & 8 != 0,
                PngExact => bits & 16 != 0,
                DeltaPcm => bits & 32 != 0,
                Auto => false,
            };
            for request in [
                Auto,
                Original,
                WebpLossless,
                DeltaBrotli6,
                Brotli9,
                PngExact,
                DeltaPcm,
            ] {
                let expected = match request {
                    Auto if available(transform) && outcome.is_ok() => outcome,
                    Auto | Original if available(Original) => Ok(0),
                    Auto if available(transform) => outcome,
                    t if t == transform && available(t) => outcome,
                    _ => Err(CodecUnavailable),
                };
                let result = pack_with_codec(kind, request, support, main, side);
                assert_eq!(
                    result.as_ref().map(|p| p[5]).map_err(|e| *e),
                    expected,
                    "kind {kind}, {transform:?}, {request:?}, mask {bits}"
                );
                if expected == Ok(0) {
                    let wire = result.unwrap();
                    assert_eq!(&wire[36..36 + main.len()], main);
                    assert_eq!(&wire[36 + main.len()..], side);
                }
            }
        }
    }
}

#[test]
fn validation_precedes_media_selection() {
    for (kind, main, side, error) in [
        (9, b"data".as_slice(), b"".as_slice(), Error::Unsupported),
        (2, b"", b"", Error::Invalid),
        (1, b"x", b"a", Error::Invalid),
    ] {
        assert_eq!(
            pack_with_codec(kind, Codec::Brotli9, Support::NONE, main, side),
            Err(CodecError::Native(error))
        );
    }
}

#[test]
fn previous_v1_vectors() {
    // Packet lengths and CRC32 of all bytes from the original v1 encoder.
    let voice = vec![0; 4096];
    let rgb = png(ColorType::Rgb, BitDepth::Eight, false, 32);
    let rgba = png(ColorType::Rgba, BitDepth::Eight, false, 32);
    let delta = png(ColorType::Rgba, BitDepth::Sixteen, false, 32);
    let one = png(ColorType::Rgba, BitDepth::Eight, false, 1);
    for (kind, main, side, codec, len, checksum) in [
        (
            0,
            b"raw".as_slice(),
            b"".as_slice(),
            Codec::Original,
            39,
            0x6cc3978c,
        ),
        (1, &rgb, b"", Codec::WebpLossless, 127, 0x275d4d2e),
        (1, &rgba, b"", Codec::WebpLossless, 167, 0xb9576cac),
        (1, &delta, b"", Codec::DeltaBrotli6, 69, 0x699c88fb),
        // The encoded component is shorter even when the header outweighs the saving.
        (1, &one, b"", Codec::WebpLossless, 85, 0x4cd98eed),
        (2, &voice, b"", Codec::Brotli9, 50, 0xee2477ee),
        (3, b"video", &voice, Codec::Brotli9, 55, 0x6dda9049),
    ] {
        let wire = pack(kind, main, side).unwrap();
        assert_eq!((wire.len(), crc32fast::hash(&wire)), (len, checksum));
        for request in [Codec::Auto, codec] {
            assert_eq!(
                pack_with_codec(kind, request, Support::ALL, main, side).unwrap(),
                wire
            );
        }
        let (actual, decoded, audio) = unpack(&wire).unwrap();
        assert_eq!(actual, kind);
        if kind != 1 {
            assert_eq!((decoded.as_slice(), audio.as_slice()), (main, side));
        }
    }
}

#[cfg(unix)]
#[test]
fn file_and_size_follow_memory_including_failures() {
    use std::fs;
    use wink_transfer::{compress_file_with_codec, packet_size_with_codec};
    let temp = tempfile::tempdir().unwrap();
    let input = temp.path().join("input");
    let audio = temp.path().join("audio");
    let dest = temp.path().join("packet");
    let webp = png(ColorType::Rgba, BitDepth::Eight, false, 32);
    let delta = png(ColorType::Rgba, BitDepth::Sixteen, false, 32);
    let voice = vec![0; 4096];
    let track = vec![44; 65539];
    for (kind, main, side) in [
        (0, b"raw".as_slice(), b"".as_slice()),
        (1, &webp, b""),
        (1, &delta, b""),
        (2, &voice, b""),
        (2, b"x", b""),
        (3, &track, b""),
        (3, &track, &voice),
        (3, &track, b"x"),
    ] {
        fs::write(&input, main).unwrap();
        fs::write(&audio, side).unwrap();
        let other = (!side.is_empty()).then_some(audio.as_path());
        for (request, allowed) in [
            (Codec::Auto, Support::ALL),
            (Codec::Auto, Support::BROTLI9),
            (Codec::Auto, Support::ORIGINAL),
            (Codec::Original, Support::ALL),
            (Codec::WebpLossless, Support::WEBP_LOSSLESS),
            (Codec::DeltaBrotli6, Support::DELTA_BROTLI6),
            (Codec::Brotli9, Support::ALL),
            (Codec::Brotli9, Support::ORIGINAL),
        ] {
            let expected = pack_with_codec(kind, request, allowed, main, side);
            let size = packet_size_with_codec(kind, request, allowed, &input, other);
            assert_eq!(size, expected.as_ref().map(Vec::len).map_err(|e| *e));
            assert_eq!(fs::read_dir(temp.path()).unwrap().count(), 2);
            let written = compress_file_with_codec(kind, request, allowed, &input, other, &dest);
            match expected {
                Ok(wire) => {
                    written.unwrap();
                    assert_eq!(fs::read(&dest).unwrap(), wire);
                    fs::remove_file(&dest).unwrap();
                }
                Err(error) => assert_eq!(written, Err(error)),
            }
            assert_eq!(fs::read_dir(temp.path()).unwrap().count(), 2);
        }
    }
}

#[cfg(unix)]
#[test]
fn large_files_check_receiver_support_and_existing_outputs() {
    use std::fs;
    use wink_transfer::{compress_file_with_codec, packet_size_with_codec, MAX};
    let temp = tempfile::tempdir().unwrap();
    let input = temp.path().join("input");
    let audio = temp.path().join("audio");
    let dest = temp.path().join("packet");
    let main = fs::File::create(&input).unwrap();
    fs::write(&audio, [0]).unwrap();
    main.set_len(MAX as u64 - 1).unwrap();
    assert_eq!(
        packet_size_with_codec(3, Codec::Original, Support::ORIGINAL, &input, Some(&audio)),
        Ok(MAX + 36)
    );
    main.set_len(MAX as u64).unwrap();
    assert_eq!(
        packet_size_with_codec(3, Codec::WebpLossless, Support::NONE, &input, Some(&audio)),
        Err(CodecError::CodecUnavailable)
    );
    main.set_len(MAX as u64 + 1).unwrap();
    assert_eq!(
        compress_file_with_codec(2, Codec::Brotli9, Support::NONE, &input, None, &dest),
        Err(CodecError::CodecUnavailable)
    );
    assert!(!dest.exists());
    fs::write(&dest, b"keep").unwrap();
    assert_eq!(
        compress_file_with_codec(2, Codec::Brotli9, Support::NONE, &input, None, &dest),
        Err(CodecError::Native(Error::Exists))
    );
    assert_eq!(fs::read(&dest).unwrap(), b"keep");
}

#[test]
fn exact_file_kinds_keep_their_type_and_reject_incompatible_codecs() {
    let source = vec![37; 4096];
    for kind in 4..=8 {
        for (request, wire) in [(Codec::Auto, 3), (Codec::Brotli9, 3), (Codec::Original, 0)] {
            let packet = pack_with_codec(kind, request, Support::ALL, &source, &[]).unwrap();
            assert_eq!(packet[5], wire);
            assert_eq!(unpack(&packet).unwrap(), (kind, source.clone(), vec![]));
        }
        let tiny = pack(kind, b"x", &[]).unwrap();
        assert_eq!(tiny[5], 0);
        assert_eq!(unpack(&tiny).unwrap(), (kind, vec![b'x'], vec![]));
        assert_eq!(
            pack_with_codec(kind, Codec::Brotli9, Support::ALL, b"x", &[]),
            Err(CodecError::NoGain)
        );
        assert_eq!(
            pack_with_codec(kind, Codec::WebpLossless, Support::ALL, &source, &[]),
            Err(CodecError::CodecUnavailable)
        );
        assert_eq!(pack(kind, &source, b"extra"), Err(Error::Invalid));
    }
}
