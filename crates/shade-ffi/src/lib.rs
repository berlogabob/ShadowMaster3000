//! Four C functions around [`engine::Engine`]. An engine must be used from one
//! thread at a time.

pub mod engine;

use engine::Engine;
use std::ffi::{CStr, CString, c_char};
use std::panic::{AssertUnwindSafe, catch_unwind};
use std::ptr::null_mut;

/// Opens a city pack. Returns null if the data is not a usable pack.
///
/// # Safety
/// `bytes` must point to `len` readable bytes.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn sm_open(bytes: *const u8, len: usize) -> *mut Engine {
    if bytes.is_null() {
        return null_mut();
    }
    let bytes = unsafe { std::slice::from_raw_parts(bytes, len) };
    match catch_unwind(|| Engine::open(bytes)) {
        Ok(Ok(engine)) => Box::into_raw(Box::new(engine)),
        _ => null_mut(),
    }
}

/// Runs one JSON command and returns a JSON answer for `sm_free_text`.
///
/// # Safety
/// `engine` must come from `sm_open` and `request` be a zero-terminated text.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn sm_call(engine: *mut Engine, request: *const c_char) -> *mut c_char {
    if engine.is_null() || request.is_null() {
        return null_mut();
    }
    let engine = unsafe { &mut *engine };
    let request = unsafe { CStr::from_ptr(request) }.to_string_lossy();
    // A panic must not cross into Dart.
    let answer = catch_unwind(AssertUnwindSafe(|| engine.call(&request)))
        .unwrap_or_else(|_| r#"{"error":"crash"}"#.to_owned());
    CString::new(answer).map_or(null_mut(), CString::into_raw)
}

/// # Safety
/// `text` must come from `sm_call` and not be used afterwards.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn sm_free_text(text: *mut c_char) {
    if !text.is_null() {
        drop(unsafe { CString::from_raw(text) });
    }
}

/// # Safety
/// `engine` must come from `sm_open` and not be used afterwards.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn sm_close(engine: *mut Engine) {
    if !engine.is_null() {
        drop(unsafe { Box::from_raw(engine) });
    }
}
