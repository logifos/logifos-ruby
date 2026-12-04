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
    logifos_ffi::ruby::init(ruby)
}
