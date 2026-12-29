use assert_cmd::Command;
use predicates::prelude::*;
use std::fs;
use std::path::Path;
use tempfile::tempdir;

/// Generates a valid 1-second video with both video and audio streams using FFmpeg's lavfi test sources.
/// Returns false if FFmpeg is not installed or if generation fails.
fn create_synthetic_video(output_path: &Path) -> bool {
    if which::which("ffmpeg").is_err() {
        return false;
    }

    let status = std::process::Command::new("ffmpeg")
        .args([
            "-y",
            "-hide_banner",
            "-loglevel",
            "error",
            "-f",
            "lavfi",
            "-i",
            "testsrc=duration=1:size=320x240:rate=1",
            "-f",
            "lavfi",
            "-i",
            "sine=duration=1:frequency=440",
            "-c:v",
            "libx264",
            "-pix_fmt",
            "yuv420p",
            "-c:a",
            "aac",
        ])
        .arg(output_path)
        .status();

    match status {
        Ok(s) => s.success() && output_path.exists(),
        Err(_) => false,
    }
}

/// Helper to ensure no leftover atomic temporary files remain in the target directory
fn assert_no_temp_files(dir: &Path) {
    let entries = fs::read_dir(dir).expect("Failed to read directory");
    for entry in entries {
        let entry = entry.expect("Invalid entry");
        let name = entry.file_name().to_string_lossy().into_owned();
        assert!(
            !name.starts_with(".ffez_tmp_"),
            "Leftover temporary file detected: {name}"
        );
    }
}

#[test]
fn test_e2e_mute_video() {
    let dir = tempdir().unwrap();
    let input = dir.path().join("input_sample.mp4");
    let expected_output = dir.path().join("input_sample_muted.mp4");

    if !create_synthetic_video(&input) {
        eprintln!("Skipping test_e2e_mute_video: FFmpeg is not available in PATH.");
        return;
    }

    let mut cmd = Command::cargo_bin("ffez").unwrap();
    cmd.args(["mute", input.to_str().unwrap()])
        .assert()
        .success()
        .code(0)
        .stdout(predicate::str::contains("✔ Muted video saved to:"));

    assert!(
        expected_output.exists(),
        "Expected muted video was not created"
    );
    assert!(
        fs::metadata(&expected_output).unwrap().len() > 0,
        "Muted video file is empty"
    );

    assert_no_temp_files(dir.path());
}

#[test]
fn test_e2e_extract_audio_mp3_and_wav() {
    let dir = tempdir().unwrap();
    let input = dir.path().join("podcast_raw.mp4");
    let expected_mp3 = dir.path().join("podcast_raw.mp3");
    let expected_wav = dir.path().join("podcast_raw.wav");

    if !create_synthetic_video(&input) {
        eprintln!("Skipping test_e2e_extract_audio_mp3_and_wav: FFmpeg is not available in PATH.");
        return;
    }

    // 1. Extract MP3
    let mut cmd_mp3 = Command::cargo_bin("ffez").unwrap();
    cmd_mp3
        .args(["audio", input.to_str().unwrap(), "-f", "mp3"])
        .assert()
        .success()
        .code(0)
        .stdout(predicate::str::contains("✔ Audio saved to:"));

    assert!(expected_mp3.exists(), "Expected MP3 file was not created");
    assert!(
        fs::metadata(&expected_mp3).unwrap().len() > 0,
        "MP3 file is empty"
    );

    // 2. Extract WAV
    let mut cmd_wav = Command::cargo_bin("ffez").unwrap();
    cmd_wav
        .args(["audio", input.to_str().unwrap(), "-f", "wav"])
        .assert()
        .success()
        .code(0)
        .stdout(predicate::str::contains("✔ Audio saved to:"));

    assert!(expected_wav.exists(), "Expected WAV file was not created");
    assert!(
        fs::metadata(&expected_wav).unwrap().len() > 0,
        "WAV file is empty"
    );

    assert_no_temp_files(dir.path());
}

#[test]
fn test_e2e_custom_output_and_overwrite_protection() {
    let dir = tempdir().unwrap();
    let input = dir.path().join("lecture.mp4");
    let custom_output = dir.path().join("custom_muted_lecture.mp4");

    if !create_synthetic_video(&input) {
        eprintln!("Skipping test: FFmpeg is not available in PATH.");
        return;
    }

    // First run creates custom output
    let mut cmd1 = Command::cargo_bin("ffez").unwrap();
    cmd1.args([
        "mute",
        input.to_str().unwrap(),
        "-o",
        custom_output.to_str().unwrap(),
    ])
    .assert()
    .success()
    .code(0);

    assert!(custom_output.exists());

    // Second run without -y must fail because output already exists
    let mut cmd2 = Command::cargo_bin("ffez").unwrap();
    cmd2.args([
        "mute",
        input.to_str().unwrap(),
        "-o",
        custom_output.to_str().unwrap(),
    ])
    .assert()
    .failure()
    .code(1)
    .stderr(predicate::str::contains("Output file already exists"));

    // Third run with -y must overwrite successfully
    let mut cmd3 = Command::cargo_bin("ffez").unwrap();
    cmd3.args([
        "mute",
        input.to_str().unwrap(),
        "-o",
        custom_output.to_str().unwrap(),
        "-y",
    ])
    .assert()
    .success()
    .code(0)
    .stdout(predicate::str::contains("✔ Muted video saved to:"));

    assert_no_temp_files(dir.path());
}

#[test]
fn test_e2e_audio_format_inferred_from_output_extension() {
    let dir = tempdir().unwrap();
    let input = dir.path().join("song.mp4");
    let flac_output = dir.path().join("extracted_lossless.flac");

    if !create_synthetic_video(&input) {
        eprintln!("Skipping test: FFmpeg is not available in PATH.");
        return;
    }

    let mut cmd = Command::cargo_bin("ffez").unwrap();
    cmd.args([
        "audio",
        input.to_str().unwrap(),
        "-o",
        flac_output.to_str().unwrap(),
    ])
    .assert()
    .success()
    .code(0)
    .stdout(predicate::str::contains("✔ Audio saved to:"));

    assert!(flac_output.exists(), "Inferred FLAC output was not created");
    assert!(fs::metadata(&flac_output).unwrap().len() > 0);
    assert_no_temp_files(dir.path());
}

/// A short real-time clip. Two-pass rate control needs more than one frame.
fn create_compressible_video(output_path: &Path) -> bool {
    if which::which("ffmpeg").is_err() {
        return false;
    }

    let status = std::process::Command::new("ffmpeg")
        .args([
            "-y",
            "-nostdin",
            "-hide_banner",
            "-loglevel",
            "error",
            "-f",
            "lavfi",
            "-i",
            "testsrc=duration=2:size=320x240:rate=24",
            "-f",
            "lavfi",
            "-i",
            "sine=duration=2:frequency=440",
            "-c:v",
            "libx264",
            "-pix_fmt",
            "yuv420p",
            "-c:a",
            "aac",
        ])
        .arg(output_path)
        .status();

    match status {
        Ok(status) => status.success() && output_path.exists(),
        Err(_) => false,
    }
}

#[test]
fn test_e2e_compress_lands_under_the_size_cap() {
    let dir = tempdir().unwrap();
    let input = dir.path().join("talk.mp4");
    let output = dir.path().join("talk_compressed.mp4");

    if !create_compressible_video(&input) {
        eprintln!("Skipping test_e2e_compress_lands_under_the_size_cap: FFmpeg is not available.");
        return;
    }

    let mut cmd = Command::cargo_bin("ffez").unwrap();
    cmd.args(["compress", input.to_str().unwrap(), "--size", "500KB"])
        .assert()
        .success()
        .code(0)
        .stdout(predicate::str::contains("pass 1 of 2"))
        .stdout(predicate::str::contains("pass 2 of 2"))
        .stdout(predicate::str::contains("✔ Compressed video saved to:"));

    let actual = fs::metadata(&output).unwrap().len();
    assert!(actual > 0, "compressed file is empty");
    assert!(
        actual <= 500_000,
        "compressed file is {actual} bytes, above the 500000 byte cap"
    );
    assert_no_temp_files(dir.path());
}

#[test]
fn test_e2e_compress_dry_run_probes_without_writing() {
    let dir = tempdir().unwrap();
    let input = dir.path().join("talk.mp4");
    let output = dir.path().join("preview.mp4");

    if !create_compressible_video(&input) {
        eprintln!(
            "Skipping test_e2e_compress_dry_run_probes_without_writing: FFmpeg is not available."
        );
        return;
    }

    let mut cmd = Command::cargo_bin("ffez").unwrap();
    cmd.args([
        "compress",
        input.to_str().unwrap(),
        "--size",
        "25M",
        "-o",
        output.to_str().unwrap(),
        "--dry-run",
    ])
    .assert()
    .success()
    .code(0)
    .stdout(predicate::str::contains("-pass 1"))
    .stdout(predicate::str::contains("-pass 2"))
    .stdout(predicate::str::contains("-c:v libx264"))
    .stdout(predicate::str::contains("-b:v"));

    assert!(!output.exists(), "dry run wrote an output file");
    assert_no_temp_files(dir.path());
}

#[test]
fn test_e2e_compress_rejects_an_impossible_size() {
    let dir = tempdir().unwrap();
    let input = dir.path().join("talk.mp4");

    if !create_synthetic_video(&input) {
        eprintln!(
            "Skipping test_e2e_compress_rejects_an_impossible_size: FFmpeg is not available."
        );
        return;
    }

    let mut cmd = Command::cargo_bin("ffez").unwrap();
    cmd.args(["compress", input.to_str().unwrap(), "--size", "1KB"])
        .assert()
        .failure()
        .code(1)
        .stderr(predicate::str::contains("too small"));

    assert_no_temp_files(dir.path());
}

#[test]
fn test_e2e_compress_overwrite_protection() {
    let dir = tempdir().unwrap();
    let input = dir.path().join("talk.mp4");
    let output = dir.path().join("small.mp4");

    if !create_compressible_video(&input) {
        eprintln!("Skipping test_e2e_compress_overwrite_protection: FFmpeg is not available.");
        return;
    }

    let mut created = Command::cargo_bin("ffez").unwrap();
    created
        .args([
            "compress",
            input.to_str().unwrap(),
            "--size",
            "500KB",
            "-o",
            output.to_str().unwrap(),
        ])
        .assert()
        .success()
        .code(0);

    let mut blocked = Command::cargo_bin("ffez").unwrap();
    blocked
        .args([
            "compress",
            input.to_str().unwrap(),
            "--size",
            "500KB",
            "-o",
            output.to_str().unwrap(),
        ])
        .assert()
        .failure()
        .code(1)
        .stderr(predicate::str::contains("Output file already exists"));

    let mut replaced = Command::cargo_bin("ffez").unwrap();
    replaced
        .args([
            "compress",
            input.to_str().unwrap(),
            "--size",
            "500KB",
            "-o",
            output.to_str().unwrap(),
            "-y",
        ])
        .assert()
        .success()
        .code(0)
        .stdout(predicate::str::contains("✔ Compressed video saved to:"));

    assert!(fs::metadata(&output).unwrap().len() <= 500_000);
    assert_no_temp_files(dir.path());
}

#[test]
fn test_e2e_compress_fast_stays_under_the_cap() {
    let dir = tempdir().unwrap();
    let input = dir.path().join("talk.mp4");
    let output = dir.path().join("talk_compressed.mp4");

    if !create_compressible_video(&input) {
        eprintln!("Skipping test_e2e_compress_fast_stays_under_the_cap: FFmpeg is not available.");
        return;
    }

    let mut cmd = Command::cargo_bin("ffez").unwrap();
    cmd.args([
        "compress",
        input.to_str().unwrap(),
        "--size",
        "500KB",
        "--fast",
    ])
    .assert()
    .success()
    .code(0)
    .stdout(predicate::str::contains("Encoding video..."))
    .stdout(predicate::str::contains("✔ Compressed video saved to:"));

    let actual = fs::metadata(&output).unwrap().len();
    assert!(actual > 0, "compressed file is empty");
    assert!(
        actual <= 500_000,
        "fast compress wrote {actual} bytes, above the 500000 byte cap"
    );
    assert_no_temp_files(dir.path());
}

#[test]
fn test_e2e_compress_quality_stays_under_the_cap() {
    let dir = tempdir().unwrap();
    let input = dir.path().join("talk.mp4");
    let output = dir.path().join("talk_compressed.mp4");

    if !create_compressible_video(&input) {
        eprintln!(
            "Skipping test_e2e_compress_quality_stays_under_the_cap: FFmpeg is not available."
        );
        return;
    }

    let mut cmd = Command::cargo_bin("ffez").unwrap();
    cmd.args([
        "compress",
        input.to_str().unwrap(),
        "--size",
        "500KB",
        "--quality",
    ])
    .assert()
    .success()
    .code(0)
    .stdout(predicate::str::contains("Trying CRF"))
    .stdout(predicate::str::contains("✔ Compressed video saved to:"));

    let actual = fs::metadata(&output).unwrap().len();
    assert!(actual > 0, "compressed file is empty");
    assert!(
        actual <= 500_000,
        "quality compress wrote {actual} bytes, above the 500000 byte cap"
    );
    assert_no_temp_files(dir.path());
}

#[test]
fn test_e2e_compress_gpu_fast_when_nvidia_is_available() {
    let dir = tempdir().unwrap();
    let input = dir.path().join("talk.mp4");

    if !create_compressible_video(&input) {
        eprintln!(
            "Skipping test_e2e_compress_gpu_fast_when_nvidia_is_available: FFmpeg is not available."
        );
        return;
    }
    if ffez::runner::ensure_nvidia_encoder().is_err() {
        eprintln!(
            "Skipping test_e2e_compress_gpu_fast_when_nvidia_is_available: NVIDIA NVENC is not available."
        );
        return;
    }

    let output = dir.path().join("talk_compressed.mp4");
    let mut cmd = Command::cargo_bin("ffez").unwrap();
    cmd.args([
        "compress",
        input.to_str().unwrap(),
        "--size",
        "500KB",
        "--gpu",
        "--fast",
    ])
    .assert()
    .success()
    .code(0)
    .stdout(predicate::str::contains("✔ Compressed video saved to:"));

    assert!(fs::metadata(&output).unwrap().len() <= 500_000);
    assert_no_temp_files(dir.path());
}

#[test]
fn test_e2e_platform_copies_when_already_under_instagram_limit() {
    let dir = tempdir().unwrap();
    let input = dir.path().join("talk.mp4");
    let output = dir.path().join("talk_instagram.mp4");

    if !create_synthetic_video(&input) {
        eprintln!(
            "Skipping test_e2e_platform_copies_when_already_under_instagram_limit: FFmpeg is not available."
        );
        return;
    }

    let input_bytes = fs::read(&input).unwrap();
    assert!(
        (input_bytes.len() as u64) <= 25_000_000,
        "synthetic fixture is larger than the Instagram cap"
    );

    let mut cmd = Command::cargo_bin("ffez").unwrap();
    cmd.args(["platform", input.to_str().unwrap(), "--target", "instagram"])
        .assert()
        .success()
        .code(0)
        .stdout(predicate::str::contains("✔ Platform video saved to:"));

    assert_eq!(fs::read(&output).unwrap(), input_bytes);
    assert_no_temp_files(dir.path());
}

#[test]
fn test_e2e_platform_discord_defaults_to_free_and_copies_small_files() {
    let dir = tempdir().unwrap();
    let input = dir.path().join("talk.mp4");
    let output = dir.path().join("talk_discord.mp4");

    if !create_synthetic_video(&input) {
        eprintln!(
            "Skipping test_e2e_platform_discord_defaults_to_free_and_copies_small_files: FFmpeg is not available."
        );
        return;
    }

    let mut cmd = Command::cargo_bin("ffez").unwrap();
    cmd.args(["platform", input.to_str().unwrap(), "--target", "discord"])
        .assert()
        .success()
        .code(0)
        .stdout(predicate::str::contains("✔ Platform video saved to:"));

    assert_eq!(fs::read(&output).unwrap(), fs::read(&input).unwrap());
    assert_no_temp_files(dir.path());
}

/// High-bitrate clip that lands over Discord Free 20 MB.
fn create_oversize_video(output_path: &Path) -> bool {
    if which::which("ffmpeg").is_err() {
        return false;
    }

    let status = std::process::Command::new("ffmpeg")
        .args([
            "-y",
            "-nostdin",
            "-hide_banner",
            "-loglevel",
            "error",
            "-f",
            "lavfi",
            "-i",
            "testsrc=duration=3:size=1280x720:rate=30",
            "-f",
            "lavfi",
            "-i",
            "sine=duration=3:frequency=440",
            "-c:v",
            "libx264",
            "-qp",
            "0",
            "-pix_fmt",
            "yuv420p",
            "-c:a",
            "aac",
        ])
        .arg(output_path)
        .status();

    match status {
        Ok(status) => {
            status.success()
                && output_path.exists()
                && fs::metadata(output_path)
                    .map(|meta| meta.len() > 20_000_000)
                    .unwrap_or(false)
        }
        Err(_) => false,
    }
}

#[test]
fn test_e2e_platform_compresses_when_over_discord_free_limit() {
    let dir = tempdir().unwrap();
    let input = dir.path().join("talk.mp4");
    let output = dir.path().join("talk_discord.mp4");

    if !create_oversize_video(&input) {
        eprintln!(
            "Skipping test_e2e_platform_compresses_when_over_discord_free_limit: could not create a clip over 20 MB."
        );
        return;
    }

    let mut cmd = Command::cargo_bin("ffez").unwrap();
    cmd.args(["platform", input.to_str().unwrap(), "--target", "discord"])
        .assert()
        .success()
        .code(0)
        .stdout(predicate::str::contains("Encoding video..."))
        .stdout(predicate::str::contains("✔ Compressed video saved to:"));

    let actual = fs::metadata(&output).unwrap().len();
    assert!(actual > 0, "platform output is empty");
    assert!(
        actual <= 20_000_000,
        "platform output is {actual} bytes, above the 20 MB Discord Free cap"
    );
    assert_no_temp_files(dir.path());
}

#[test]
fn test_e2e_platform_encode_dry_run_uses_fast_mode() {
    let dir = tempdir().unwrap();
    let input = dir.path().join("talk.mp4");
    let output = dir.path().join("preview.mp4");

    if !create_oversize_video(&input) {
        eprintln!(
            "Skipping test_e2e_platform_encode_dry_run_uses_fast_mode: could not create a clip over 20 MB."
        );
        return;
    }

    let gpu = ffez::runner::ensure_nvidia_encoder().is_ok();
    let encoder = if gpu { "h264_nvenc" } else { "libx264" };

    let mut cmd = Command::cargo_bin("ffez").unwrap();
    cmd.args([
        "platform",
        input.to_str().unwrap(),
        "--target",
        "discord",
        "-o",
        output.to_str().unwrap(),
        "--dry-run",
    ])
    .env("NO_COLOR", "1")
    .assert()
    .success()
    .code(0)
    .stdout(predicate::str::contains("Mode      Fast"))
    .stdout(predicate::str::contains(encoder))
    .stdout(predicate::str::contains("20.0 MB"));

    assert!(!output.exists(), "dry run wrote an output file");
    assert_no_temp_files(dir.path());
}

#[test]
fn test_e2e_compress_for_discord_lands_under_free_limit() {
    let dir = tempdir().unwrap();
    let input = dir.path().join("talk.mp4");
    let output = dir.path().join("talk_compressed.mp4");

    if !create_oversize_video(&input) {
        eprintln!(
            "Skipping test_e2e_compress_for_discord_lands_under_free_limit: could not create a clip over 20 MB."
        );
        return;
    }

    let mut cmd = Command::cargo_bin("ffez").unwrap();
    cmd.args(["compress", input.to_str().unwrap(), "--for", "discord"])
        .assert()
        .success()
        .code(0)
        .stdout(predicate::str::contains("✔ Compressed video saved to:"));

    let actual = fs::metadata(&output).unwrap().len();
    assert!(actual > 0, "compressed file is empty");
    assert!(
        actual <= 20_000_000,
        "compressed file is {actual} bytes, above the 20 MB Discord Free cap"
    );
    assert_no_temp_files(dir.path());
}
