use assert_cmd::Command;
use predicates::prelude::*;
use std::fs::File;
use tempfile::tempdir;

#[test]
fn test_cli_help_flag() {
    let mut cmd = Command::cargo_bin("ffez").unwrap();
    cmd.arg("--help")
        .assert()
        .success()
        .code(0)
        .stdout(predicate::str::contains("ffez"))
        .stdout(predicate::str::contains("Commands:"))
        .stdout(predicate::str::contains("mute"))
        .stdout(predicate::str::contains("audio"))
        .stdout(predicate::str::contains("compress"))
        .stdout(predicate::str::contains("platform"));

    // Short flag -h
    let mut short_cmd = Command::cargo_bin("ffez").unwrap();
    short_cmd.arg("-h").assert().success().code(0);
}

#[test]
fn test_cli_version_flag() {
    let mut cmd = Command::cargo_bin("ffez").unwrap();
    cmd.arg("--version")
        .assert()
        .success()
        .code(0)
        .stdout(predicate::str::contains("ffez 0.2.0"));

    // Short flag -V
    let mut short_cmd = Command::cargo_bin("ffez").unwrap();
    short_cmd
        .arg("-V")
        .assert()
        .success()
        .code(0)
        .stdout(predicate::str::contains("ffez 0.2.0"));
}

#[test]
fn test_subcommand_mute_help() {
    let mut cmd = Command::cargo_bin("ffez").unwrap();
    cmd.args(["mute", "--help"])
        .assert()
        .success()
        .code(0)
        .stdout(predicate::str::contains("Removes all audio streams"))
        .stdout(predicate::str::contains("-o, --output"))
        .stdout(predicate::str::contains("-y, --overwrite"));

    // Short help contains the brief 'about'
    let mut short_cmd = Command::cargo_bin("ffez").unwrap();
    short_cmd
        .args(["mute", "-h"])
        .assert()
        .success()
        .code(0)
        .stdout(predicate::str::contains("Mute a video"));
}

#[test]
fn test_subcommand_audio_help() {
    let mut cmd = Command::cargo_bin("ffez").unwrap();
    cmd.args(["audio", "--help"])
        .assert()
        .success()
        .code(0)
        .stdout(predicate::str::contains(
            "Extracts audio from a video file into mp3",
        ))
        .stdout(predicate::str::contains("-f, --format"))
        .stdout(predicate::str::contains("mp3"))
        .stdout(predicate::str::contains("wav"))
        .stdout(predicate::str::contains("m4a"))
        .stdout(predicate::str::contains("flac"));

    // Short help contains the brief 'about'
    let mut short_cmd = Command::cargo_bin("ffez").unwrap();
    short_cmd
        .args(["audio", "-h"])
        .assert()
        .success()
        .code(0)
        .stdout(predicate::str::contains(
            "Extract the audio track from a video file",
        ));
}

#[test]
fn test_cli_no_args_fails_with_code_2() {
    let mut cmd = Command::cargo_bin("ffez").unwrap();
    cmd.assert()
        .failure()
        .code(2)
        .stderr(predicate::str::contains("Usage:"));
}

#[test]
fn test_cli_mute_missing_input_fails_with_code_2() {
    let mut cmd = Command::cargo_bin("ffez").unwrap();
    cmd.arg("mute")
        .assert()
        .failure()
        .code(2)
        .stderr(predicate::str::contains("<INPUT>"));
}

#[test]
fn test_cli_compress_help() {
    let mut cmd = Command::cargo_bin("ffez").unwrap();
    cmd.args(["compress", "--help"])
        .assert()
        .success()
        .code(0)
        .stdout(predicate::str::contains("ffprobe"))
        .stdout(predicate::str::contains("--size"))
        .stdout(predicate::str::contains("--for"))
        .stdout(predicate::str::contains("--fast"))
        .stdout(predicate::str::contains("--quality"))
        .stdout(predicate::str::contains("--gpu"))
        .stdout(predicate::str::contains("-y, --overwrite"));

    let mut short_cmd = Command::cargo_bin("ffez").unwrap();
    short_cmd
        .args(["compress", "-h"])
        .assert()
        .success()
        .code(0)
        .stdout(predicate::str::contains(
            "Compress a video to a target file size",
        ));
}

#[test]
fn test_cli_audio_missing_input_fails_with_code_2() {
    let mut cmd = Command::cargo_bin("ffez").unwrap();
    cmd.arg("audio")
        .assert()
        .failure()
        .code(2)
        .stderr(predicate::str::contains("<INPUT>"));
}

#[test]
fn test_cli_compress_missing_size_fails_with_code_2() {
    let mut cmd = Command::cargo_bin("ffez").unwrap();
    cmd.args(["compress", "video.mp4"])
        .assert()
        .failure()
        .code(2)
        .stderr(predicate::str::contains("--size").or(predicate::str::contains("--for")));
}

#[test]
fn test_cli_compress_size_and_for_conflict() {
    let mut cmd = Command::cargo_bin("ffez").unwrap();
    cmd.args(["compress", "video.mp4", "--size", "25M", "--for", "discord"])
        .assert()
        .failure()
        .code(2)
        .stderr(predicate::str::contains("cannot be used with"));
}

#[test]
fn test_cli_compress_for_discord_dry_run_uses_free_limit_without_a_terminal() {
    let dir = tempdir().unwrap();
    let input = dir.path().join("clip.mp4");

    if which::which("ffmpeg").is_err() {
        eprintln!(
            "Skipping test_cli_compress_for_discord_dry_run_uses_free_limit_without_a_terminal: FFmpeg is not available."
        );
        return;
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
            "testsrc=duration=1:size=320x240:rate=1",
            "-c:v",
            "libx264",
            "-pix_fmt",
            "yuv420p",
        ])
        .arg(&input)
        .status();
    if !matches!(status, Ok(s) if s.success()) {
        eprintln!(
            "Skipping test_cli_compress_for_discord_dry_run_uses_free_limit_without_a_terminal: could not create a fixture."
        );
        return;
    }

    let mut cmd = Command::cargo_bin("ffez").unwrap();
    cmd.args([
        "compress",
        input.to_str().unwrap(),
        "--for",
        "discord",
        "--dry-run",
    ])
    .env("NO_COLOR", "1")
    .assert()
    .success()
    .code(0)
    .stdout(predicate::str::contains("20.0 MB"))
    .stdout(predicate::str::contains("clip_compressed.mp4"));
}

#[test]
fn test_cli_compress_invalid_size_fails_with_code_2() {
    let mut cmd = Command::cargo_bin("ffez").unwrap();
    cmd.args(["compress", "video.mp4", "--size", "nope"])
        .assert()
        .failure()
        .code(2)
        .stderr(predicate::str::contains("invalid size 'nope'"))
        .stderr(predicate::str::contains("25M"));
}

#[test]
fn test_cli_compress_zero_size_fails_with_code_2() {
    let mut cmd = Command::cargo_bin("ffez").unwrap();
    cmd.args(["compress", "video.mp4", "--size", "0"])
        .assert()
        .failure()
        .code(2)
        .stderr(predicate::str::contains(
            "target size must be greater than zero",
        ));
}

#[test]
fn test_cli_compress_missing_input_file_exits_with_code_1() {
    let mut cmd = Command::cargo_bin("ffez").unwrap();
    cmd.args(["compress", "non_existent_file_xyz_123.mp4", "--size", "25M"])
        .assert()
        .failure()
        .code(1)
        .stderr(predicate::str::contains(
            "Input file not found: 'non_existent_file_xyz_123.mp4'",
        ));
}

#[test]
fn test_cli_audio_invalid_format_enum_fails_with_code_2() {
    let mut cmd = Command::cargo_bin("ffez").unwrap();
    cmd.args(["audio", "video.mp4", "-f", "ogg"])
        .assert()
        .failure()
        .code(2)
        .stderr(predicate::str::contains("invalid value 'ogg'"))
        .stderr(predicate::str::contains(
            "[possible values: mp3, wav, m4a, flac]",
        ));
}

#[test]
fn test_cli_unknown_option_fails_with_code_2() {
    let mut cmd = Command::cargo_bin("ffez").unwrap();
    cmd.args(["mute", "video.mp4", "--nonexistent-option"])
        .assert()
        .failure()
        .code(2)
        .stderr(predicate::str::contains(
            "unexpected argument '--nonexistent-option'",
        ));
}

#[test]
fn test_cli_missing_input_file_exits_with_code_1() {
    let mut cmd = Command::cargo_bin("ffez").unwrap();
    cmd.args(["mute", "non_existent_file_xyz_123.mp4"])
        .assert()
        .failure()
        .code(1)
        .stderr(predicate::str::contains(
            "Input file not found: 'non_existent_file_xyz_123.mp4'",
        ));
}

#[test]
fn test_cli_output_exists_without_overwrite_exits_with_code_1() {
    let dir = tempdir().unwrap();
    let input_path = dir.path().join("input.mp4");
    let output_path = dir.path().join("output.mp4");

    File::create(&input_path).unwrap();
    File::create(&output_path).unwrap();

    let mut cmd = Command::cargo_bin("ffez").unwrap();
    cmd.args([
        "mute",
        input_path.to_str().unwrap(),
        "-o",
        output_path.to_str().unwrap(),
    ])
    .assert()
    .failure()
    .code(1)
    .stderr(predicate::str::contains("Output file already exists"))
    .stderr(predicate::str::contains(
        "Pass --overwrite (-y) to replace it.",
    ));
}

#[test]
fn test_cli_input_equals_output_exits_with_code_1() {
    let dir = tempdir().unwrap();
    let input_path = dir.path().join("same_video.mp4");
    File::create(&input_path).unwrap();

    let mut cmd = Command::cargo_bin("ffez").unwrap();
    cmd.args([
        "mute",
        input_path.to_str().unwrap(),
        "-o",
        input_path.to_str().unwrap(),
        "-y",
    ])
    .assert()
    .failure()
    .code(1)
    .stderr(predicate::str::contains(
        "Output path cannot be the same as input path",
    ));
}

#[test]
fn test_cli_dry_run_mute() {
    let mut cmd = Command::cargo_bin("ffez").unwrap();
    cmd.args(["mute", "clip.mp4", "--dry-run"])
        .assert()
        .success()
        .code(0)
        .stdout(predicate::str::contains(
            "ffmpeg -y -hide_banner -loglevel error -i clip.mp4 -c:v copy -an -movflags +faststart clip_muted.mp4",
        ));
}

#[test]
fn test_cli_dry_run_global_flag_before_subcommand() {
    let mut cmd = Command::cargo_bin("ffez").unwrap();
    cmd.args(["--dry-run", "mute", "clip.mp4"])
        .assert()
        .success()
        .code(0)
        .stdout(predicate::str::contains("ffmpeg -y -hide_banner"))
        .stdout(predicate::str::contains("clip_muted.mp4"));
}

#[test]
fn test_cli_dry_run_audio_explicit_format() {
    let mut cmd = Command::cargo_bin("ffez").unwrap();
    cmd.args(["audio", "clip.mp4", "-f", "wav", "--dry-run"])
        .assert()
        .success()
        .code(0)
        .stdout(predicate::str::contains("-vn"))
        .stdout(predicate::str::contains("-c:a pcm_s16le"))
        .stdout(predicate::str::contains("clip.wav"));
}

#[test]
fn test_cli_dry_run_audio_inferred_format_from_output() {
    let mut cmd = Command::cargo_bin("ffez").unwrap();
    cmd.args(["audio", "clip.mp4", "-o", "extracted.flac", "--dry-run"])
        .assert()
        .success()
        .code(0)
        .stdout(predicate::str::contains("-vn"))
        .stdout(predicate::str::contains("-c:a flac"))
        .stdout(predicate::str::contains("extracted.flac"));
}

#[test]
fn test_cli_dry_run_quotes_paths_with_spaces() {
    let mut cmd = Command::cargo_bin("ffez").unwrap();
    cmd.args([
        "mute",
        "raw vacation video.mp4",
        "-o",
        "silent vacation video.mp4",
        "--dry-run",
    ])
    .assert()
    .success()
    .code(0)
    .stdout(predicate::str::contains("\"raw vacation video.mp4\""))
    .stdout(predicate::str::contains("\"silent vacation video.mp4\""));
}

#[test]
fn test_cli_platform_help() {
    let mut cmd = Command::cargo_bin("ffez").unwrap();
    cmd.args(["platform", "--help"])
        .assert()
        .success()
        .code(0)
        .stdout(predicate::str::contains("--target"))
        .stdout(predicate::str::contains("discord"))
        .stdout(predicate::str::contains("instagram"))
        .stdout(predicate::str::contains("-y, --overwrite"));
}

#[test]
fn test_cli_platform_requires_target() {
    let mut cmd = Command::cargo_bin("ffez").unwrap();
    cmd.args(["platform", "video.mp4"])
        .assert()
        .failure()
        .code(2)
        .stderr(predicate::str::contains("--target"));
}

#[test]
fn test_cli_platform_rejects_unknown_target() {
    let mut cmd = Command::cargo_bin("ffez").unwrap();
    cmd.args(["platform", "video.mp4", "--target", "twitter"])
        .assert()
        .failure()
        .code(2)
        .stderr(predicate::str::contains("invalid value 'twitter'"))
        .stderr(predicate::str::contains("discord"))
        .stderr(predicate::str::contains("instagram"));
}

#[test]
fn test_cli_platform_missing_input_file_exits_with_code_1() {
    let mut cmd = Command::cargo_bin("ffez").unwrap();
    cmd.args([
        "platform",
        "non_existent_file_xyz_123.mp4",
        "--target",
        "instagram",
    ])
    .assert()
    .failure()
    .code(1)
    .stderr(predicate::str::contains(
        "Input file not found: 'non_existent_file_xyz_123.mp4'",
    ));
}

#[test]
fn test_cli_platform_copy_dry_run_for_small_file() {
    let dir = tempdir().unwrap();
    let input = dir.path().join("clip.mp4");
    File::create(&input).unwrap();
    std::fs::write(&input, b"tiny").unwrap();

    let mut cmd = Command::cargo_bin("ffez").unwrap();
    cmd.args([
        "platform",
        input.to_str().unwrap(),
        "--target",
        "instagram",
        "--dry-run",
    ])
    .env("NO_COLOR", "1")
    .assert()
    .success()
    .code(0)
    .stdout(predicate::str::contains("Dry run  Platform"))
    .stdout(predicate::str::contains(
        "Copy. The file is already under the limit.",
    ))
    .stdout(predicate::str::contains("clip_instagram.mp4"));

    assert!(!dir.path().join("clip_instagram.mp4").exists());
}

#[test]
fn test_cli_platform_discord_defaults_to_free_limit_without_a_terminal() {
    let dir = tempdir().unwrap();
    let input = dir.path().join("clip.mp4");
    std::fs::write(&input, b"tiny").unwrap();

    let mut cmd = Command::cargo_bin("ffez").unwrap();
    cmd.args([
        "platform",
        input.to_str().unwrap(),
        "--target",
        "discord",
        "--dry-run",
    ])
    .env("NO_COLOR", "1")
    .assert()
    .success()
    .code(0)
    .stdout(predicate::str::contains("20.0 MB"))
    .stdout(predicate::str::contains("clip_discord.mp4"));
}
