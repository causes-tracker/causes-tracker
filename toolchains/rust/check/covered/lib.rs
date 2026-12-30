//! A crate whose test runs all of this file and little of `barely`.

pub mod barely;

#[cfg(test)]
mod tests {
    #[test]
    fn runs_one_function() {
        assert_eq!(super::barely::run(), 1);
    }
}
