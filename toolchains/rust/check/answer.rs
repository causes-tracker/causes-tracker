//! A proc macro, which rustc loads as a shared library.

use proc_macro::TokenStream;

#[proc_macro]
pub fn answer(_: TokenStream) -> TokenStream {
    "42".parse().expect("42 is a token")
}
