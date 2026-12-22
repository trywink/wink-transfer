//! C ABI. Non-null pointers must reference valid, aligned memory for their lengths.
//! Outputs must be distinct, writable, and must not alias any input. Release an
//! existing output with wt_free before reusing its slot. Panics require unwind mode.
use crate::{Codec, CodecError, CodecResult, CodecSupport};
use std::{
    panic::{catch_unwind, AssertUnwindSafe},
    ptr, slice,
};
#[repr(C)]
#[derive(Debug)]
pub struct WtBuffer {
    pub data: *mut u8,
    pub len: usize,
}
impl WtBuffer {
    fn empty() -> Self {
        Self {
            data: ptr::null_mut(),
            len: 0,
        }
    }
}
fn owned(v: Vec<u8>) -> WtBuffer {
    if v.is_empty() {
        return WtBuffer::empty();
    }
    let b = v.into_boxed_slice();
    let len = b.len();
    WtBuffer {
        data: Box::into_raw(b) as *mut u8,
        len,
    }
}
unsafe fn bytes<'a>(p: *const u8, n: usize) -> crate::Result<&'a [u8]> {
    if n > crate::MAX {
        return Err(crate::Error::Limit);
    }
    if n == 0 {
        return Ok(&[]);
    }
    if p.is_null() {
        return Err(crate::Error::Invalid);
    }
    Ok(slice::from_raw_parts(p, n))
}
fn guard(f: impl FnOnce() -> CodecResult<()>) -> i32 {
    match catch_unwind(AssertUnwindSafe(f)) {
        Ok(Ok(())) => 0,
        Ok(Err(CodecError::Native(error))) => error as i32,
        Ok(Err(CodecError::CodecUnavailable)) => 8,
        Ok(Err(CodecError::NoGain)) => 9,
        Err(_) => crate::Error::Internal as i32,
    }
}
#[no_mangle]
pub extern "C" fn wt_version() -> u32 {
    1
}
#[no_mangle]
pub unsafe extern "C" fn wt_pack(
    kind: u32,
    input: *const u8,
    input_len: usize,
    audio: *const u8,
    audio_len: usize,
    out: *mut WtBuffer,
) -> i32 {
    wt_pack_with_codec(
        kind,
        Codec::Auto as u32,
        CodecSupport::ALL.bits(),
        input,
        input_len,
        audio,
        audio_len,
        out,
    )
}
#[no_mangle]
pub unsafe extern "C" fn wt_pack_with_codec(
    kind: u32,
    codec: u32,
    supported: u32,
    input: *const u8,
    input_len: usize,
    audio: *const u8,
    audio_len: usize,
    out: *mut WtBuffer,
) -> i32 {
    if out.is_null() {
        return crate::Error::Invalid as i32;
    }
    ptr::write(out, WtBuffer::empty());
    guard(|| {
        if input_len
            .checked_add(audio_len)
            .filter(|n| *n <= crate::MAX)
            .is_none()
        {
            return Err(crate::Error::Limit.into());
        }
        let v = crate::pack_with_codec(
            kind,
            Codec::try_from(codec)?,
            CodecSupport::try_from(supported)?,
            bytes(input, input_len)?,
            bytes(audio, audio_len)?,
        )?;
        ptr::write(out, owned(v));
        Ok(())
    })
}
#[no_mangle]
pub unsafe extern "C" fn wt_unpack(
    data: *const u8,
    len: usize,
    kind: *mut u32,
    main: *mut WtBuffer,
    audio: *mut WtBuffer,
) -> i32 {
    if kind.is_null() || main.is_null() || audio.is_null() || main == audio {
        return crate::Error::Invalid as i32;
    }
    ptr::write(kind, 0);
    ptr::write(main, WtBuffer::empty());
    ptr::write(audio, WtBuffer::empty());
    guard(|| {
        if len > crate::MAX + 64 {
            return Err(crate::Error::Limit.into());
        }
        if len != 0 && data.is_null() {
            return Err(crate::Error::Invalid.into());
        }
        let input = if len == 0 {
            &[]
        } else {
            slice::from_raw_parts(data, len)
        };
        let (k, m, a) = crate::unpack(input)?;
        let m = owned(m);
        let a = owned(a);
        ptr::write(kind, k);
        ptr::write(main, m);
        ptr::write(audio, a);
        Ok(())
    })
}
/// Only buffers returned by this ABI may be freed. Repeated free of the same
/// cleared slot and a null slot are harmless; copied/stale buffers are invalid.
#[no_mangle]
pub unsafe extern "C" fn wt_free(out: *mut WtBuffer) {
    if out.is_null() {
        return;
    }
    let b = ptr::replace(out, WtBuffer::empty());
    if !b.data.is_null() {
        drop(Box::from_raw(ptr::slice_from_raw_parts_mut(b.data, b.len)));
    }
}
#[cfg(unix)]
unsafe fn path<'a>(p: *const u8, n: usize) -> crate::Result<&'a std::path::Path> {
    if n == 0 || n > 16384 {
        return Err(crate::Error::Invalid);
    }
    let s = std::str::from_utf8(bytes(p, n)?).map_err(|_| crate::Error::Invalid)?;
    Ok(std::path::Path::new(s))
}
#[cfg(unix)]
#[no_mangle]
pub unsafe extern "C" fn wt_compress_file(
    kind: u32,
    input: *const u8,
    n: usize,
    audio: *const u8,
    m: usize,
    out: *const u8,
    o: usize,
) -> i32 {
    wt_compress_file_with_codec(
        kind,
        Codec::Auto as u32,
        CodecSupport::ALL.bits(),
        input,
        n,
        audio,
        m,
        out,
        o,
    )
}
#[cfg(unix)]
#[no_mangle]
pub unsafe extern "C" fn wt_compress_file_with_codec(
    kind: u32,
    codec: u32,
    supported: u32,
    input: *const u8,
    n: usize,
    audio: *const u8,
    m: usize,
    out: *const u8,
    o: usize,
) -> i32 {
    guard(|| {
        let side = if m == 0 { None } else { Some(path(audio, m)?) };
        crate::compress_file_with_codec(
            kind,
            Codec::try_from(codec)?,
            CodecSupport::try_from(supported)?,
            path(input, n)?,
            side,
            path(out, o)?,
        )
    })
}
#[cfg(unix)]
#[no_mangle]
pub unsafe extern "C" fn wt_packet_size(
    kind: u32,
    input: *const u8,
    n: usize,
    audio: *const u8,
    m: usize,
    size: *mut usize,
) -> i32 {
    wt_packet_size_with_codec(
        kind,
        Codec::Auto as u32,
        CodecSupport::ALL.bits(),
        input,
        n,
        audio,
        m,
        size,
    )
}
#[cfg(unix)]
#[no_mangle]
pub unsafe extern "C" fn wt_packet_size_with_codec(
    kind: u32,
    codec: u32,
    supported: u32,
    input: *const u8,
    n: usize,
    audio: *const u8,
    m: usize,
    size: *mut usize,
) -> i32 {
    if size.is_null() {
        return crate::Error::Invalid as i32;
    }
    ptr::write(size, 0);
    guard(|| {
        let side = if m == 0 { None } else { Some(path(audio, m)?) };
        let len = crate::packet_size_with_codec(
            kind,
            Codec::try_from(codec)?,
            CodecSupport::try_from(supported)?,
            path(input, n)?,
            side,
        )?;
        ptr::write(size, len);
        Ok(())
    })
}
#[cfg(unix)]
#[no_mangle]
pub unsafe extern "C" fn wt_decompress_file(
    input: *const u8,
    n: usize,
    out: *const u8,
    m: usize,
    kind: *mut u32,
) -> i32 {
    wt_decompress_file_with_limit(input, n, out, m, u64::MAX, kind)
}
#[cfg(unix)]
#[no_mangle]
pub unsafe extern "C" fn wt_decompress_file_with_limit(
    input: *const u8,
    n: usize,
    out: *const u8,
    m: usize,
    max_output: u64,
    kind: *mut u32,
) -> i32 {
    if kind.is_null() {
        return crate::Error::Invalid as i32;
    }
    ptr::write(kind, 0);
    guard(|| {
        let k = crate::decompress_file_with_limit(path(input, n)?, path(out, m)?, max_output)?;
        ptr::write(kind, k);
        Ok(())
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn nulls_and_limits() {
        unsafe {
            assert_eq!(wt_version(), 1);
            assert_eq!(
                wt_pack(0, ptr::null(), 0, ptr::null(), 0, ptr::null_mut()),
                1
            );
            let mut b = WtBuffer::empty();
            assert_eq!(wt_pack(0, ptr::null(), 1, ptr::null(), 0, &mut b), 1);
            assert_eq!(
                wt_pack(0, ptr::null(), usize::MAX, ptr::null(), 1, &mut b),
                2
            );
            wt_free(&mut b);
            wt_free(&mut b);
            wt_free(ptr::null_mut());
            assert!(b.data.is_null());
        }
    }
    #[test]
    fn unwind_is_contained() {
        assert_eq!(guard(|| panic!("test")), 5);
    }
}
