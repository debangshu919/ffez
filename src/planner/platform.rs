use crate::cli::Platform;
use crate::error::FfezError;
use crate::planner::utils::{derive_suffixed_output, ensure_extension};
use bytesize::ByteSize;
use dialoguer::Select;
use std::io::{IsTerminal, stderr, stdin};
use std::path::{Path, PathBuf};

const DISCORD_MENU: [&str; 3] = [
    "Free         20 MB",
    "Nitro Basic  50 MB",
    "Nitro         1 GB",
];

/// Discord Free upload cap.
pub fn discord_free_limit() -> ByteSize {
    ByteSize::mb(20)
}

fn discord_nitro_basic_limit() -> ByteSize {
    ByteSize::mb(50)
}

fn discord_nitro_limit() -> ByteSize {
    ByteSize::gb(1)
}

/// Instagram upload cap used by `ffez platform`.
pub fn instagram_limit() -> ByteSize {
    ByteSize::mb(25)
}

fn discord_limit_from_index(index: usize) -> ByteSize {
    match index {
        0 => discord_free_limit(),
        1 => discord_nitro_basic_limit(),
        _ => discord_nitro_limit(),
    }
}

/// Resolve the size cap for `target`. Discord asks on a terminal.
pub fn resolve_limit(target: Platform) -> Result<ByteSize, FfezError> {
    match target {
        Platform::Instagram => Ok(instagram_limit()),
        Platform::Discord => choose_discord_limit(),
    }
}

/// Ask which Discord upload limit to use.
///
/// Arrow keys move the selection and Enter confirms it. When stdin or stderr is
/// not a terminal, Discord Free 20 MB is used.
pub fn choose_discord_limit() -> Result<ByteSize, FfezError> {
    if !stdin().is_terminal() || !stderr().is_terminal() {
        return Ok(discord_free_limit());
    }

    let selection = Select::new()
        .with_prompt("Discord upload limit")
        .items(DISCORD_MENU)
        .default(0)
        .interact_opt()
        .map_err(|err| FfezError::DiscordLimitPrompt(err.to_string()))?;

    match selection {
        Some(index) => Ok(discord_limit_from_index(index)),
        None => Err(FfezError::DiscordLimitCancelled),
    }
}

/// Output path used when the input is already under the cap.
pub fn copy_output_path(
    input: &Path,
    output: Option<&Path>,
    target: Platform,
) -> Result<PathBuf, FfezError> {
    let input_ext = input.extension().and_then(|e| e.to_str()).unwrap_or("mp4");
    let final_output = match output {
        Some(out) => ensure_extension(out, input_ext),
        None => derive_suffixed_output(input, target.suffix(), input_ext)?,
    };
    if final_output == input {
        return Err(FfezError::InputOutputSame(final_output));
    }
    Ok(final_output)
}

/// Output path used when the input has to be re-encoded.
pub fn encode_output_path(
    input: &Path,
    output: Option<&Path>,
    target: Platform,
) -> Result<PathBuf, FfezError> {
    let final_output = match output {
        Some(out) => ensure_extension(out, "mp4"),
        None => derive_suffixed_output(input, target.suffix(), "mp4")?,
    };
    if final_output == input {
        return Err(FfezError::InputOutputSame(final_output));
    }
    Ok(final_output)
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::path::PathBuf;

    #[test]
    fn test_platform_limits_match_upload_caps() {
        assert_eq!(discord_free_limit().as_u64(), 20_000_000);
        assert_eq!(discord_nitro_basic_limit().as_u64(), 50_000_000);
        assert_eq!(discord_nitro_limit().as_u64(), 1_000_000_000);
        assert_eq!(instagram_limit().as_u64(), 25_000_000);
        assert_eq!(discord_limit_from_index(0), discord_free_limit());
        assert_eq!(discord_limit_from_index(1), discord_nitro_basic_limit());
        assert_eq!(discord_limit_from_index(2), discord_nitro_limit());
    }

    #[test]
    fn test_instagram_limit_does_not_prompt() {
        assert_eq!(
            resolve_limit(Platform::Instagram).unwrap(),
            instagram_limit()
        );
    }

    #[test]
    fn test_copy_output_keeps_the_input_extension() {
        let path = copy_output_path(Path::new("clips/talk.mkv"), None, Platform::Discord).unwrap();
        assert_eq!(path, PathBuf::from("clips/talk_discord.mkv"));
    }

    #[test]
    fn test_encode_output_uses_mp4() {
        let path =
            encode_output_path(Path::new("clips/talk.mkv"), None, Platform::Instagram).unwrap();
        assert_eq!(path, PathBuf::from("clips/talk_instagram.mp4"));
    }

    #[test]
    fn test_custom_copy_output_appends_input_extension() {
        let path = copy_output_path(
            Path::new("talk.mov"),
            Some(Path::new("ready")),
            Platform::Discord,
        )
        .unwrap();
        assert_eq!(path, PathBuf::from("ready.mov"));
    }

    #[test]
    fn test_rejects_copy_output_identical_to_input() {
        let err = copy_output_path(
            Path::new("video.mp4"),
            Some(Path::new("video.mp4")),
            Platform::Discord,
        )
        .unwrap_err();
        assert!(matches!(err, FfezError::InputOutputSame(_)));
    }
}
