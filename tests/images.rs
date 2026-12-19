use std::io::Cursor;
#[test]
fn png_rgba_pixels_depth_and_metadata() {
    for depth in [png::BitDepth::Eight, png::BitDepth::Sixteen] {
        for tagged in [false, true] {
            let mut png = Vec::new();
            let pixels: Vec<u8> =
                (0..128 * 128 * (if depth == png::BitDepth::Eight { 4 } else { 8 }))
                    .map(|n| (n % 256) as u8)
                    .collect();
            {
                let mut enc = png::Encoder::new(&mut png, 128, 128);
                enc.set_color(png::ColorType::Rgba);
                enc.set_depth(depth);
                enc.set_compression(png::Compression::NoCompression);
                if tagged {
                    enc.set_source_srgb(png::SrgbRenderingIntent::Perceptual);
                }
                enc.write_header()
                    .unwrap()
                    .write_image_data(&pixels)
                    .unwrap();
            }
            let wire = wink_transfer::pack(1, &png, &[]).unwrap();
            let (_, back, _) = wink_transfer::unpack(&wire).unwrap();
            if tagged {
                assert_eq!(back, png);
            } else {
                assert!(wire.len() < png.len());
            }
            let mut dec = png::Decoder::new(Cursor::new(back)).read_info().unwrap();
            assert_eq!(dec.info().bit_depth, depth);
            let mut decoded = vec![0; pixels.len()];
            dec.next_frame(&mut decoded).unwrap();
            assert_eq!(decoded, pixels);
        }
    }
}
