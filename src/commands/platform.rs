use crate::cli::Platform;
use crate::commands;
use crate::error::FfezError;
use crate::planner::{self, CompressMode};
use crate::runner;
use std::fs;
use std::path::Path;

pub fn run(
    input: &Path,
    target: Platform,
    output: Option<&Path>,
    overwrite: bool,
    dry_run: bool,
) -> Result<(), FfezError> {
    if !input.exists() {
        return Err(FfezError::InputNotFound(input.to_path_buf()));
    }

    let size = planner::resolve_limit(target)?;
    let input_bytes = fs::metadata(input)?.len();

    if input_bytes <= size.as_u64() {
        return copy_under_limit(input, target, output, overwrite, dry_run, size, input_bytes);
    }

    let final_output = planner::encode_output_path(input, output, target)?;
    let gpu = runner::ensure_nvidia_encoder().is_ok();
    commands::compress::run(
        input,
        Some(&final_output),
        size,
        CompressMode::Fast,
        gpu,
        overwrite,
        dry_run,
    )
}

fn copy_under_limit(
    input: &Path,
    target: Platform,
    output: Option<&Path>,
    overwrite: bool,
    dry_run: bool,
    size: bytesize::ByteSize,
    input_bytes: u64,
) -> Result<(), FfezError> {
    let final_output = planner::copy_output_path(input, output, target)?;
    if !dry_run && final_output.exists() && !overwrite {
        return Err(FfezError::OutputExists(final_output));
    }

    if dry_run {
        println!(
            "{}",
            runner::format_platform_copy_dry_run(input, &final_output, size, input_bytes)
        );
        return Ok(());
    }

    runner::copy_atomic(input, &final_output, overwrite)?;
    println!("✔ Platform video saved to: {}", final_output.display());
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::fs::File;
    use std::io::Write;
    use std::path::Path;

    #[test]
    fn test_missing_input_fails_before_limit_selection() {
        let err = run(
            Path::new("missing-clip.mp4"),
            Platform::Discord,
            None,
            false,
            true,
        )
        .unwrap_err();
        assert!(matches!(err, FfezError::InputNotFound(_)));
    }

    #[test]
    fn test_copy_dry_run_succeeds_for_a_small_file() {
        let dir = tempfile::tempdir().unwrap();
        let input = dir.path().join("clip.mp4");
        File::create(&input).unwrap().write_all(b"tiny").unwrap();

        run(&input, Platform::Instagram, None, false, true).unwrap();
        assert!(!dir.path().join("clip_instagram.mp4").exists());
    }

    #[test]
    fn test_copy_writes_default_output() {
        let dir = tempfile::tempdir().unwrap();
        let input = dir.path().join("clip.mp4");
        File::create(&input).unwrap().write_all(b"tiny").unwrap();

        run(&input, Platform::Instagram, None, false, false).unwrap();
        let output = dir.path().join("clip_instagram.mp4");
        assert_eq!(fs::read(&output).unwrap(), b"tiny");
    }
}
