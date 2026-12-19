//! Scratch memory for the JS adapter only. Returned transfer buffers use wt_free.
use std::alloc::{alloc_zeroed, dealloc, Layout};

fn layout(len: usize) -> Option<Layout> {
    if len == 0 || len > crate::MAX + 64 {
        return None;
    }
    Layout::from_size_align(len, 8).ok()
}
#[no_mangle]
pub extern "C" fn wt_alloc(len: usize) -> *mut u8 {
    match layout(len) {
        Some(l) => unsafe { alloc_zeroed(l) },
        None => std::ptr::null_mut(),
    }
}
/// # Safety
/// Caller must pass a live pointer returned by wt_alloc with its original size exactly once.
#[no_mangle]
pub unsafe extern "C" fn wt_dealloc(ptr: *mut u8, len: usize) {
    if !ptr.is_null() {
        if let Some(l) = layout(len) {
            unsafe { dealloc(ptr, l) }
        }
    }
}
