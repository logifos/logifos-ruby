/*
 * rb-sys 0.9 has a Rust stable API through Ruby 4.0 only; compiled for a
 * Ruby without one (4.1) its Rust code calls impl_rstring_len and
 * impl_rstring_ptr. rb-sys's own compiled C stable API archive is unusable
 * on the darwin cross build (logifos-ruby#116), so the extension compiles
 * these two shims and links the object directly (build.rs).
 */
#include <ruby.h>

long impl_rstring_len(VALUE obj) { return RSTRING_LEN(obj); }
char *impl_rstring_ptr(VALUE obj) { return RSTRING_PTR(obj); }
