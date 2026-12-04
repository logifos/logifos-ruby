//! Logifos Native Extension
//!
//! The MRI tier of logifos-ruby: it compiles the engine's logifos-ffi
//! transport with its magnus bindings enabled.

use magnus::{Error, Ruby};

/// Initialize the Logifos native extension
///
/// This sets up Logifos::Native with the transport queries and the v1
/// request from logifos-rs.
#[magnus::init]
fn init(ruby: &Ruby) -> Result<(), Error> {
    // The native surface is Ractor-callable: a request is bytes in, bytes
    // out, through per-call owned buffers. The engine keeps no mutable
    // global state (its statics are immutable tables) and no Ruby object
    // is retained across a call.
    unsafe { rb_sys::rb_ext_ractor_safe(true) };

    logifos_ffi::ruby::init(ruby)
}
