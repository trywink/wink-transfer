//! Local file benchmark. Print only aggregate measurements.
#[cfg(not(unix))]
fn main() {
    eprintln!("This example requires the Unix file API.");
    std::process::exit(1);
}

#[cfg(unix)]
fn main() {
    if bench::run().is_err() {
        eprintln!("Benchmark failed. Check input folders, supported files and free disk space.");
        std::process::exit(1);
    }
}

#[cfg(unix)]
mod bench {
    use sha2::{Digest, Sha256};
    use std::{
        collections::HashSet,
        fs::{self, File},
        io::{self, BufReader, Read},
        path::{Path, PathBuf},
        time::Instant,
    };
    use wink_transfer::{compress_file, decompress_file};

    const FORMATS: [(&str, u32); 3] = [("PNG", 1), ("M4A", 2), ("MP4", 3)];

    #[derive(Default)]
    struct Group {
        seen: HashSet<[u8; 32]>,
        original: u64,
        packed: u64,
        exact: usize,
        encode: Vec<f64>,
        restore: Vec<f64>,
    }

    fn digest(path: &Path) -> io::Result<[u8; 32]> {
        let mut hash = Sha256::new();
        io::copy(&mut File::open(path)?, &mut hash)?;
        Ok(hash.finalize().into())
    }

    fn pixels(path: &Path) -> io::Result<(u32, u32, png::ColorType, png::BitDepth, Vec<u8>)> {
        let mut reader = png::Decoder::new(BufReader::new(File::open(path)?)).read_info()?;
        let mut data = vec![
            0;
            reader
                .output_buffer_size()
                .ok_or(io::ErrorKind::InvalidData)?
        ];
        let info = reader.next_frame(&mut data)?;
        data.truncate(info.buffer_size());
        Ok((
            info.width,
            info.height,
            info.color_type,
            info.bit_depth,
            data,
        ))
    }

    fn verify(
        kind: u32,
        source: &Path,
        hash: [u8; 32],
        packet: &Path,
        main: &Path,
    ) -> io::Result<bool> {
        if digest(main)? == hash {
            return Ok(true);
        }
        // Only plain PNG pixel transforms may change the encoded file.
        let mut header = [0; 6];
        File::open(packet)?.read_exact(&mut header)?;
        if kind == 1
            && &header[..5] == b"WNKT\x01"
            && matches!(header[5], 1 | 2)
            && pixels(source)? == pixels(main)?
        {
            return Ok(false);
        }
        Err(io::ErrorKind::InvalidData.into())
    }

    fn median(times: &mut [f64]) -> f64 {
        times.sort_unstable_by(f64::total_cmp);
        (times[times.len() / 2] + times[(times.len() - 1) / 2]) / 2.
    }

    impl Group {
        fn measure(&mut self, kind: u32, source: &Path) -> io::Result<()> {
            let hash = digest(source)?;
            if !self.seen.insert(hash) {
                return Ok(());
            }
            let mut enc = [0.; 3];
            let mut dec = [0.; 3];
            let mut warm = None;
            for iteration in 0..=3 {
                let tmp = tempfile::tempdir()?;
                let packet = tmp.path().join("packet");
                let out = tmp.path().join("restored");
                let start = Instant::now();
                compress_file(kind, source, None, &packet)
                    .map_err(|_| io::ErrorKind::InvalidData)?;
                let encoded = start.elapsed();
                let start = Instant::now();
                let restored =
                    decompress_file(&packet, &out).map_err(|_| io::ErrorKind::InvalidData)?;
                let decoded = start.elapsed();
                if restored != kind || out.join("audio").exists() {
                    return Err(io::ErrorKind::InvalidData.into());
                }
                let size = packet.metadata()?.len();
                let exact = verify(kind, source, hash, &packet, &out.join("main"))?;
                tmp.close()?;
                if iteration == 0 {
                    warm = Some((size, exact));
                    self.original += source.metadata()?.len();
                    self.packed += size;
                    self.exact += usize::from(exact);
                } else {
                    if warm != Some((size, exact)) {
                        return Err(io::ErrorKind::InvalidData.into());
                    }
                    enc[iteration - 1] = encoded.as_secs_f64() * 1000.;
                    dec[iteration - 1] = decoded.as_secs_f64() * 1000.;
                }
            }
            self.encode.push(median(&mut enc));
            self.restore.push(median(&mut dec));
            Ok(())
        }

        fn print(&mut self, format: &str) {
            let count = self.seen.len();
            if count == 0 {
                return;
            }
            let saved = 100. * (1. - self.packed as f64 / self.original as f64);
            println!(
                "{format},{count},{},{},{saved:.4},{:.3},{:.3},{:.3},{:.3},{},{}",
                self.original,
                self.packed,
                median(&mut self.encode),
                median(&mut self.restore),
                self.encode.iter().sum::<f64>(),
                self.restore.iter().sum::<f64>(),
                self.exact,
                count - self.exact
            );
        }
    }

    pub(super) fn run() -> io::Result<()> {
        let mut folders: Vec<_> = std::env::args_os().skip(1).map(PathBuf::from).collect();
        let mut groups: [Group; 3] = Default::default();
        while let Some(folder) = folders.pop() {
            for entry in fs::read_dir(folder.canonicalize()?)? {
                let entry = entry?;
                let ty = entry.file_type()?;
                let path = entry.path();
                if ty.is_dir() {
                    folders.push(path);
                } else if ty.is_file() {
                    let Some(ext) = path.extension().and_then(|e| e.to_str()) else {
                        continue;
                    };
                    for (group, (name, kind)) in groups.iter_mut().zip(FORMATS) {
                        if ext.eq_ignore_ascii_case(name) {
                            group.measure(kind, &path)?;
                        }
                    }
                }
            }
        }
        if groups.iter().all(|g| g.seen.is_empty()) {
            return Err(io::ErrorKind::NotFound.into());
        }
        println!("format,files,input_bytes,packet_bytes,saved_pct,median_encode_ms,median_restore_ms,total_encode_ms,total_restore_ms,exact_files,pixel_equivalent_files");
        for (group, (name, _)) in groups.iter_mut().zip(FORMATS) {
            group.print(name);
        }
        Ok(())
    }
}
