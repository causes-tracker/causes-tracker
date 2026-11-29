//! Prints the greeting and the proc macro's expansion.

fn main() {
    println!("{} {}", greet::greeting(), answer::answer!());
}
