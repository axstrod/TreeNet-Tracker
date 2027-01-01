//! The C interface the Swift app calls. `include/location_core.h` declares it.
//!
//! Every function blocks, so call them off the main thread.

use std::{
    ffi::{CStr, c_char, c_int},
    path::PathBuf,
};

use crate::session::{Failure, Request, Session, check_pairing};

const OK: c_int = 0;

fn code(failure: &Failure) -> c_int {
    match failure {
        Failure::Pairing(_) => 1,
        Failure::Unreachable(_) => 2,
        Failure::ImageNeeded => 3,
        Failure::Image(_) => 4,
        Failure::Lost(_) => 5,
    }
}

/// Copies the failure's detail into the caller's buffer, cut to fit, and returns its code.
///
/// # Safety
/// `message` must be null or point to `capacity` writable bytes.
unsafe fn report(result: Result<(), Failure>, message: *mut c_char, capacity: usize) -> c_int {
    let (code, text) = match &result {
        Ok(()) => (OK, ""),
        Err(e) => (
            code(e),
            match e {
                Failure::Pairing(t)
                | Failure::Unreachable(t)
                | Failure::Image(t)
                | Failure::Lost(t) => t.as_str(),
                Failure::ImageNeeded => "",
            },
        ),
    };
    if !message.is_null() && capacity > 0 {
        let length = text.floor_char_boundary(capacity - 1);
        unsafe {
            std::ptr::copy_nonoverlapping(text.as_ptr().cast(), message, length);
            *message.add(length) = 0;
        }
    }
    code
}

/// # Safety
/// `bytes` must point to `length` readable bytes, and `message` to `capacity` writable ones.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn lc_check_pairing(
    bytes: *const u8,
    length: usize,
    message: *mut c_char,
    capacity: usize,
) -> c_int {
    let result = if bytes.is_null() {
        Err(Failure::Pairing("empty file".into()))
    } else {
        check_pairing(unsafe { std::slice::from_raw_parts(bytes, length) })
    };
    unsafe { report(result, message, capacity) }
}

/// # Safety
/// The pointers must be valid for the lengths given, `address` and `image_folder` must be C strings, and
/// `out` must be writable. On success `*out` must later go to `lc_close`.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn lc_open(
    pairing: *const u8,
    pairing_length: usize,
    address: *const c_char,
    ports: *const u16,
    port_count: usize,
    image_folder: *const c_char,
    cryptex: bool,
    out: *mut *mut Session,
    message: *mut c_char,
    capacity: usize,
) -> c_int {
    let open = || {
        if pairing.is_null() || address.is_null() || ports.is_null() || image_folder.is_null() {
            return Err(Failure::Lost("missing argument".into()));
        }
        let address = unsafe { CStr::from_ptr(address) }
            .to_str()
            .ok()
            .and_then(|a| a.parse().ok())
            .ok_or_else(|| Failure::Unreachable("bad address".into()))?;
        let folder = unsafe { CStr::from_ptr(image_folder) }
            .to_str()
            .map_err(|_| Failure::Image("bad folder".into()))?;
        Session::open(Request {
            pairing_file: unsafe { std::slice::from_raw_parts(pairing, pairing_length) }.to_vec(),
            address,
            ports: unsafe { std::slice::from_raw_parts(ports, port_count) }.to_vec(),
            image_folder: PathBuf::from(folder),
            cryptex,
        })
    };
    let result = open().map(|session| unsafe { *out = Box::into_raw(Box::new(session)) });
    unsafe { report(result, message, capacity) }
}

/// # Safety
/// `session` must come from `lc_open` and not have been closed.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn lc_set(
    session: *const Session,
    latitude: f64,
    longitude: f64,
    message: *mut c_char,
    capacity: usize,
) -> c_int {
    unsafe { report((*session).set(latitude, longitude), message, capacity) }
}

/// # Safety
/// `session` must come from `lc_open` and not have been closed.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn lc_clear(
    session: *const Session,
    message: *mut c_char,
    capacity: usize,
) -> c_int {
    unsafe { report((*session).clear(), message, capacity) }
}

/// # Safety
/// `session` must be null or come from `lc_open`, and must not be used again.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn lc_close(session: *mut Session) {
    if !session.is_null() {
        drop(unsafe { Box::from_raw(session) });
    }
}
