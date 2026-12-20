//! Previous public API contract. Keep this client compilable against unmodified v1.
use wink_transfer::{pack, unpack, Error, Result};

fn status(error: Error) -> i32 {
    match error {
        Error::Invalid => 1,
        Error::Limit => 2,
        Error::Unsupported => 3,
        Error::Buffer => 4,
        Error::Internal => 5,
        Error::Io => 6,
        Error::Exists => 7,
    }
}

#[test]
fn old_signatures_and_exhaustive_error_match() {
    let encoded: Result<Vec<u8>> = pack(0, b"raw", &[]);
    let decoded: Result<(u32, Vec<u8>, Vec<u8>)> = unpack(&encoded.unwrap());
    assert_eq!(decoded.unwrap(), (0, b"raw".to_vec(), Vec::new()));
    assert_eq!(status(pack(0, &[], &[]).unwrap_err()), 1);
    assert_eq!(status(pack(4, b"raw", &[]).unwrap_err()), 3);
    #[cfg(unix)]
    {
        use std::path::Path;
        use wink_transfer::{compress_file, decompress_file, packet_size};
        let path = Path::new("relative");
        let size: Result<usize> = packet_size(0, path, None);
        let write: Result<()> = compress_file(0, path, None, path);
        let restore: Result<u32> = decompress_file(path, path);
        assert_eq!(size, Err(Error::Invalid));
        assert_eq!(write, Err(Error::Invalid));
        assert_eq!(restore, Err(Error::Invalid));
    }
}
