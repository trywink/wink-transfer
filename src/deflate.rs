//! Reproduce a classic zlib level-1 raw stream, resetting the dictionary per band.
use flate2::{Compress, Compression, FlushCompress, Status};

pub(crate) fn band(rows: &[u8], last: bool) -> Vec<u8> {
    let mut encoder = Compress::new(Compression::fast(), false);
    // More than deflateBound for the default window and memory level. Leave
    // room for the empty stored block emitted by Z_SYNC_FLUSH.
    let mut bytes = Vec::with_capacity(rows.len() + rows.len() / 100 + 64);
    let (flush, expected) = if last {
        (FlushCompress::Finish, Status::StreamEnd)
    } else {
        (FlushCompress::Sync, Status::Ok)
    };
    if encoder.compress_vec(rows, &mut bytes, flush).ok() != Some(expected)
        || encoder.total_in() != rows.len() as u64
        || bytes.len() == bytes.capacity()
    {
        return Vec::new();
    }
    bytes
}
