use indicatif::{MultiProgress, ProgressBar};
use std::sync::OnceLock;

/// Print a line without corrupting active progress bars.
#[macro_export]
macro_rules! cli_println {
    ($($arg:tt)*) => {
        $crate::progress::println(format_args!($($arg)*))
    };
}

/// Print a line to stderr without corrupting active progress bars.
#[macro_export]
macro_rules! cli_eprintln {
    ($($arg:tt)*) => {
        $crate::progress::eprintln(format_args!($($arg)*))
    };
}

fn multi() -> &'static MultiProgress {
    static MULTI: OnceLock<MultiProgress> = OnceLock::new();
    MULTI.get_or_init(MultiProgress::new)
}

/// Add a progress bar to the shared multi-progress display so concurrent
/// downloads stack on separate lines instead of overwriting each other.
pub(crate) fn add(bar: ProgressBar) -> ProgressBar {
    multi().add(bar)
}

/// Print a line to stdout without corrupting active progress bars.
pub(crate) fn println(args: std::fmt::Arguments<'_>) {
    multi().suspend(|| println!("{args}"));
}

/// Print a line to stderr without corrupting active progress bars.
pub(crate) fn eprintln(args: std::fmt::Arguments<'_>) {
    multi().suspend(|| eprintln!("{args}"));
}
