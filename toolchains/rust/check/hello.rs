//! Prints the greeting, the proc macro's expansion and whether debug assertions are on.

fn main() {
    println!(
        "{} {} debug_assertions={}",
        greet::greeting(),
        answer::answer!(),
        cfg!(debug_assertions)
    );
}
