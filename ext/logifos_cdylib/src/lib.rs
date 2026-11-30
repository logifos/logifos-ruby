//! Vendored cdylib twin of logifos-rs's `logifos-ffi` crate, living in
//! the gem's ext workspace so the cross-gem build matrix can compile it
//! per platform triple. Mirrors logifos-ffi: linking the rlib publishes
//! the `#[no_mangle] logifos_*` exports; no wrappers.

// Force the dependency into the link even under aggressive stripping.
// Keep in sync with logifos-rs logifos-ffi/src/lib.rs.
#[allow(unused_imports)]
use logifos_ffi::{
    logifos_abi_version, logifos_buffer_free_v1, logifos_engine_version, logifos_features,
    logifos_request_json, logifos_request_v1, logifos_schema_version,
};
