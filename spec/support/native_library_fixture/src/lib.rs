//! A stand-in engine for the gem's specs: the C ABI of logifos-ffi over
//! answers a spec selects through `LOGIFOS_FIXTURE_*` environment variables,
//! with the calls received readable through `logifos_fixture_state`.
//!
//! Every answer is read on each call, so a spec can change the behaviour
//! between calls; `LOGIFOS_FIXTURE_RESPONSES_HEX` answers a call sequence
//! (semicolon-separated, the last repeating) when set. The recorded state
//! belongs to the process; `logifos_fixture_reset` zeroes it.

use std::cell::RefCell;
use std::ffi::{c_char, CString};
use std::ptr;
use std::sync::atomic::{AtomicUsize, Ordering};
use std::sync::Mutex;

#[repr(C)]
pub struct LogifosBuffer {
    ptr: *mut u8,
    len: usize,
}

const INVALID_REQUEST: u32 = 1;

static REQUESTS: AtomicUsize = AtomicUsize::new(0);
static FREES: AtomicUsize = AtomicUsize::new(0);
static NULL_FREES: AtomicUsize = AtomicUsize::new(0);
static FOREIGN_FREES: AtomicUsize = AtomicUsize::new(0);
static LEAKS: AtomicUsize = AtomicUsize::new(0);
static LIVE_PTR: AtomicUsize = AtomicUsize::new(0);
static LIVE_LEN: AtomicUsize = AtomicUsize::new(0);
static ALLOCATED_PTR: AtomicUsize = AtomicUsize::new(0);
static ALLOCATED_LEN: AtomicUsize = AtomicUsize::new(0);
static FREED_PTR: AtomicUsize = AtomicUsize::new(0);
static FREED_LEN: AtomicUsize = AtomicUsize::new(0);
static SEQUENCE: AtomicUsize = AtomicUsize::new(0);
static LAST_INPUT_HEX: Mutex<String> = Mutex::new(String::new());
static INPUTS: Mutex<Vec<String>> = Mutex::new(Vec::new());

fn answer(name: &str, default: &str) -> String {
    std::env::var(name).unwrap_or_else(|_| default.to_owned())
}

fn number(name: &str, default: u64) -> u64 {
    answer(name, &default.to_string())
        .trim()
        .parse()
        .unwrap_or(default)
}

fn decode_hex(text: &str) -> Vec<u8> {
    if !text.is_ascii() || !text.len().is_multiple_of(2) {
        return Vec::new();
    }
    (0..text.len() / 2)
        .map(|index| u8::from_str_radix(&text[index * 2..index * 2 + 2], 16).unwrap_or(0))
        .collect()
}

fn hex(name: &str) -> Vec<u8> {
    decode_hex(&answer(name, ""))
}

/// The response sequence: `LOGIFOS_FIXTURE_RESPONSES_FILE` when set (a long
/// sequence outgrows the Windows environment size), else
/// `LOGIFOS_FIXTURE_RESPONSES_HEX`.
fn sequence() -> String {
    let path = answer("LOGIFOS_FIXTURE_RESPONSES_FILE", "");
    if !path.is_empty() {
        return std::fs::read_to_string(path).unwrap_or_default();
    }
    answer("LOGIFOS_FIXTURE_RESPONSES_HEX", "")
}

/// The response for this call: the next entry of the sequence
/// (semicolon-separated hex, the last repeating) when set, else the single
/// `LOGIFOS_FIXTURE_RESPONSE_HEX`.
fn response() -> Vec<u8> {
    let sequence = sequence();
    if sequence.trim().is_empty() {
        return hex("LOGIFOS_FIXTURE_RESPONSE_HEX");
    }
    let responses: Vec<&str> = sequence.trim().split(';').collect();
    let index = SEQUENCE
        .fetch_add(1, Ordering::SeqCst)
        .min(responses.len() - 1);
    decode_hex(responses[index])
}

fn to_hex(bytes: &[u8]) -> String {
    bytes.iter().map(|byte| format!("{byte:02x}")).collect()
}

#[no_mangle]
pub extern "C" fn logifos_abi_version() -> u32 {
    number("LOGIFOS_FIXTURE_ABI", 1) as u32
}

#[no_mangle]
pub extern "C" fn logifos_schema_version() -> u32 {
    number("LOGIFOS_FIXTURE_SCHEMA", 1) as u32
}

#[no_mangle]
pub extern "C" fn logifos_features() -> u64 {
    number("LOGIFOS_FIXTURE_FEATURES", 3)
}

#[no_mangle]
pub extern "C" fn logifos_engine_version() -> *const c_char {
    thread_local! {
        static VERSION: RefCell<Option<CString>> = const { RefCell::new(None) };
    }
    // The string lives until the next call on this thread.
    VERSION.with(|slot| {
        let version = CString::new(answer("LOGIFOS_FIXTURE_ENGINE_VERSION", "9.0.0"))
            .expect("the engine version holds no NUL");
        *slot.borrow_mut() = Some(version);
        slot.borrow()
            .as_ref()
            .map_or(ptr::null(), |value| value.as_ptr())
    })
}

/// Records the request and answers with the selected status and response.
/// A refusal returns no allocation; a response is an owned allocation that
/// only `logifos_buffer_free_v1` releases.
///
/// # Safety
///
/// `input` must address `len` readable bytes and `out` must address a
/// writable `LogifosBuffer`.
#[no_mangle]
pub unsafe extern "C" fn logifos_request_v1(
    input: *const u8,
    len: usize,
    out: *mut LogifosBuffer,
) -> u32 {
    REQUESTS.fetch_add(1, Ordering::SeqCst);
    if out.is_null() || (input.is_null() && len > 0) {
        return INVALID_REQUEST;
    }
    let bytes: Vec<u8> = if len == 0 {
        Vec::new()
    } else {
        std::slice::from_raw_parts(input, len).to_vec()
    };
    let input_hex = to_hex(&bytes);
    *LAST_INPUT_HEX
        .lock()
        .expect("the input record is not poisoned") = input_hex.clone();
    INPUTS
        .lock()
        .expect("the inputs record is not poisoned")
        .push(input_hex);

    let status = number("LOGIFOS_FIXTURE_STATUS", 0) as u32;
    if status != 0 {
        (*out).ptr = ptr::null_mut();
        (*out).len = 0;
        return status;
    }

    if LIVE_PTR.load(Ordering::SeqCst) != 0 {
        LEAKS.fetch_add(1, Ordering::SeqCst);
    }
    let mut response = response().into_boxed_slice();
    let buffer_ptr = response.as_mut_ptr();
    let buffer_len = response.len();
    std::mem::forget(response);
    LIVE_PTR.store(buffer_ptr as usize, Ordering::SeqCst);
    LIVE_LEN.store(buffer_len, Ordering::SeqCst);
    ALLOCATED_PTR.store(buffer_ptr as usize, Ordering::SeqCst);
    ALLOCATED_LEN.store(buffer_len, Ordering::SeqCst);
    (*out).ptr = buffer_ptr;
    (*out).len = buffer_len;
    0
}

/// Releases the response this library allocated, matching pointer and
/// length; any other buffer is counted and left alone.
///
/// # Safety
///
/// `buffer.ptr` must address `buffer.len` live bytes when it is not null.
#[no_mangle]
pub unsafe extern "C" fn logifos_buffer_free_v1(buffer: LogifosBuffer) {
    if buffer.ptr.is_null() {
        NULL_FREES.fetch_add(1, Ordering::SeqCst);
        return;
    }
    if (
        LIVE_PTR.load(Ordering::SeqCst),
        LIVE_LEN.load(Ordering::SeqCst),
    ) != (buffer.ptr as usize, buffer.len)
    {
        // not this library's outstanding allocation: keep it, do not crash
        FOREIGN_FREES.fetch_add(1, Ordering::SeqCst);
        return;
    }
    drop(Vec::from_raw_parts(buffer.ptr, buffer.len, buffer.len));
    LIVE_PTR.store(0, Ordering::SeqCst);
    LIVE_LEN.store(0, Ordering::SeqCst);
    FREED_PTR.store(buffer.ptr as usize, Ordering::SeqCst);
    FREED_LEN.store(buffer.len, Ordering::SeqCst);
    FREES.fetch_add(1, Ordering::SeqCst);
}

/// The calls received since the last reset, as JSON. Free the string with
/// `logifos_fixture_string_free`.
#[no_mangle]
pub extern "C" fn logifos_fixture_state() -> *mut c_char {
    let counters = [
        ("requests", &REQUESTS),
        ("frees", &FREES),
        ("null_frees", &NULL_FREES),
        ("foreign_frees", &FOREIGN_FREES),
        ("leaks", &LEAKS),
    ]
    .map(|(name, counter)| format!("\"{name}\":{}", counter.load(Ordering::SeqCst)))
    .join(",");
    let allocation = [
        ("allocated", &ALLOCATED_PTR, &ALLOCATED_LEN),
        ("freed", &FREED_PTR, &FREED_LEN),
    ]
    .map(|(name, pointer, len)| {
        format!(
            "\"{name}\":\"{:#x}\",\"{name}_len\":{}",
            pointer.load(Ordering::SeqCst),
            len.load(Ordering::SeqCst)
        )
    })
    .join(",");
    let input = LAST_INPUT_HEX
        .lock()
        .expect("the input record is not poisoned")
        .clone();
    let inputs = INPUTS
        .lock()
        .expect("the inputs record is not poisoned")
        .iter()
        .map(|hex| format!("\"{hex}\""))
        .collect::<Vec<_>>()
        .join(",");
    let state =
        format!("{{{counters},{allocation},\"last_input_hex\":\"{input}\",\"inputs\":[{inputs}]}}");
    CString::new(state)
        .expect("the state holds no NUL")
        .into_raw()
}

/// # Safety
///
/// `value` must be a string `logifos_fixture_state` returned, freed once.
#[no_mangle]
pub unsafe extern "C" fn logifos_fixture_string_free(value: *mut c_char) {
    if !value.is_null() {
        drop(CString::from_raw(value));
    }
}

#[no_mangle]
pub extern "C" fn logifos_fixture_reset() {
    for counter in [
        &REQUESTS,
        &FREES,
        &NULL_FREES,
        &FOREIGN_FREES,
        &LEAKS,
        &LIVE_PTR,
        &LIVE_LEN,
        &ALLOCATED_PTR,
        &ALLOCATED_LEN,
        &FREED_PTR,
        &FREED_LEN,
        &SEQUENCE,
    ] {
        counter.store(0, Ordering::SeqCst);
    }
    LAST_INPUT_HEX
        .lock()
        .expect("the input record is not poisoned")
        .clear();
    INPUTS
        .lock()
        .expect("the inputs record is not poisoned")
        .clear();
}
