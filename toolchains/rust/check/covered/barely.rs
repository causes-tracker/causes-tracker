pub fn run() -> u32 {
    1
}

pub fn not_run(n: u32) -> u32 {
    let mut total = 0;
    for i in 0..n {
        total += i;
    }
    if total > 10 {
        total -= 10;
    }
    total *= 2;
    total
}
