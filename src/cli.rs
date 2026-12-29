use bytesize::ByteSize;
use clap::{Parser, Subcommand, ValueEnum};
use std::path::PathBuf;

#[derive(Parser, Debug)]
#[command(
    name = "ffez",
    version,
    about,
    long_about = "ffez is a fast, ergonomic FFmpeg CLI wrapper built for everyday media tasks.\n\
                  It simplifies common audio and video operations into clean, memorable commands\n\
                  so you don't have to remember complex FFmpeg flags.\n\n\
                  All operations write to a temporary file before moving to the final destination,\n\
                  protecting your files from partial or interrupted writes. Use --dry-run to inspect\n\
                  the exact FFmpeg command before executing it.",
    author
)]
pub struct Cli {
    #[command(subcommand)]
    pub command: Commands,

    /// Print the underlying ffmpeg command without running it
    #[arg(long, global = true)]
    pub dry_run: bool,
}

#[derive(Subcommand, Debug)]
pub enum Commands {
    /// Mute a video
    #[command(
        about = "Mute a video",
        long_about = "Removes all audio streams from a video file.\n\n\
                      Uses stream copy (-c:v copy) to instantly produce lossless video output\n\
                      without re-encoding."
    )]
    Mute {
        /// Input video file
        input: PathBuf,

        /// Optional output file path (defaults to <input>_muted.<ext>)
        #[arg(short, long)]
        output: Option<PathBuf>,

        /// Overwrite output file if it already exists
        #[arg(short = 'y', long)]
        overwrite: bool,
    },

    /// Extract the audio track from a video file
    #[command(
        about = "Extract the audio track from a video file",
        long_about = "Extracts audio from a video file into mp3, wav, m4a, or flac.\n\n\
                      If --format is omitted, it will be inferred from the output filename's\n\
                      extension (e.g., -o song.wav). If no extension is found or provided,\n\
                      it defaults to mp3."
    )]
    Audio {
        /// Input video file
        input: PathBuf,

        /// Audio format to extract into (inferred from --output if omitted, otherwise defaults to mp3)
        #[arg(short, long, value_enum)]
        format: Option<AudioFormat>,

        /// Optional output file path (defaults to <input>.<format>)
        #[arg(short, long)]
        output: Option<PathBuf>,

        /// Overwrite output file if it already exists
        #[arg(short = 'y', long)]
        overwrite: bool,
    },

    /// Compress a video to a target file size
    #[command(
        about = "Compress a video to a target file size",
        long_about = "Re-encodes a video so the output file lands under the requested size.\n\n\
                      Probes the duration with ffprobe, reserves bitrate for AAC audio, and\n\
                      spends the rest on a two-pass H.264 encode. A small share of --size is\n\
                      held back so container overhead still fits under the cap. When the\n\
                      bitrate would be too low for the current resolution, the picture is\n\
                      scaled down. --fast uses one quick pass. --quality searches for the\n\
                      best picture that still fits. --gpu encodes with NVIDIA NVENC when the\n\
                      driver is available. --for discord or --for instagram uses that platform's\n\
                      upload limit instead of --size. Discord asks which limit to use: Free 20 MB,\n\
                      Nitro Basic 50 MB, or Nitro 1 GB. --dry-run probes the input, so the file\n\
                      has to exist."
    )]
    Compress {
        /// Input video file
        input: PathBuf,

        /// Target file size (for example 25M, 15MB, 800KB)
        #[arg(
            short,
            long,
            value_parser = parse_target_size,
            required_unless_present = "for_platform",
            conflicts_with = "for_platform"
        )]
        size: Option<ByteSize>,

        /// Platform upload limit to compress for
        #[arg(long = "for", value_enum, required_unless_present = "size")]
        for_platform: Option<Platform>,

        /// One fast pass. Quicker, with a softer picture and a less exact size
        #[arg(long, conflicts_with = "quality")]
        fast: bool,

        /// Search for the best quality that still fits under the size cap
        #[arg(long, conflicts_with = "fast")]
        quality: bool,

        /// Encode with an NVIDIA GPU when h264_nvenc is available
        #[arg(long)]
        gpu: bool,

        /// Optional output file path (defaults to <input>_compressed.mp4)
        #[arg(short, long)]
        output: Option<PathBuf>,

        /// Overwrite output file if it already exists
        #[arg(short = 'y', long)]
        overwrite: bool,
    },

    /// Fit a video to a platform upload limit
    #[command(
        about = "Fit a video to a platform upload limit",
        long_about = "Copies or re-encodes a video so it fits Discord or Instagram.\n\n\
                      Discord asks which upload limit to use: Free 20 MB, Nitro Basic 50 MB,\n\
                      or Nitro 1 GB. On a terminal, move with the arrow keys and press Enter.\n\
                      When stdin is not a terminal, Discord uses the Free 20 MB limit.\n\
                      Instagram uses 25 MB. If the file is already under the chosen cap, ffez\n\
                      copies it through. Larger files are compressed with a fast encode, using\n\
                      the GPU when NVIDIA NVENC is available. --dry-run needs the input file,\n\
                      because the copy-or-compress choice depends on its size."
    )]
    Platform {
        /// Input video file
        input: PathBuf,

        /// Platform whose upload limit should be applied
        #[arg(long, value_enum)]
        target: Platform,

        /// Optional output file path
        #[arg(short, long)]
        output: Option<PathBuf>,

        /// Overwrite output file if it already exists
        #[arg(short = 'y', long)]
        overwrite: bool,
    },
}

fn parse_target_size(raw: &str) -> Result<ByteSize, String> {
    let size = raw
        .parse::<ByteSize>()
        .map_err(|_| format!("invalid size '{raw}'. Expected a value like 25M, 15MB, or 800KB"))?;
    if size.as_u64() == 0 {
        return Err("target size must be greater than zero".to_string());
    }
    Ok(size)
}

#[derive(ValueEnum, Clone, Copy, Debug, PartialEq, Eq)]
pub enum AudioFormat {
    Mp3,
    Wav,
    M4a,
    Flac,
}

impl AudioFormat {
    pub fn extension(&self) -> &'static str {
        match self {
            AudioFormat::Mp3 => "mp3",
            AudioFormat::Wav => "wav",
            AudioFormat::M4a => "m4a",
            AudioFormat::Flac => "flac",
        }
    }

    pub fn from_extension(ext: &str) -> Option<Self> {
        match ext.to_ascii_lowercase().as_str() {
            "mp3" => Some(AudioFormat::Mp3),
            "wav" => Some(AudioFormat::Wav),
            "m4a" | "aac" => Some(AudioFormat::M4a),
            "flac" => Some(AudioFormat::Flac),
            _ => None,
        }
    }
}

#[derive(ValueEnum, Clone, Copy, Debug, PartialEq, Eq)]
pub enum Platform {
    Discord,
    Instagram,
}

impl Platform {
    pub fn suffix(self) -> &'static str {
        match self {
            Platform::Discord => "discord",
            Platform::Instagram => "instagram",
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_audio_format_extensions() {
        assert_eq!(AudioFormat::Mp3.extension(), "mp3");
        assert_eq!(AudioFormat::Wav.extension(), "wav");
        assert_eq!(AudioFormat::M4a.extension(), "m4a");
        assert_eq!(AudioFormat::Flac.extension(), "flac");
    }

    #[test]
    fn test_audio_format_from_extension() {
        // Lowercase
        assert_eq!(AudioFormat::from_extension("mp3"), Some(AudioFormat::Mp3));
        assert_eq!(AudioFormat::from_extension("wav"), Some(AudioFormat::Wav));
        assert_eq!(AudioFormat::from_extension("m4a"), Some(AudioFormat::M4a));
        assert_eq!(AudioFormat::from_extension("aac"), Some(AudioFormat::M4a));
        assert_eq!(AudioFormat::from_extension("flac"), Some(AudioFormat::Flac));

        // Case-insensitivity
        assert_eq!(AudioFormat::from_extension("MP3"), Some(AudioFormat::Mp3));
        assert_eq!(AudioFormat::from_extension("Wav"), Some(AudioFormat::Wav));
        assert_eq!(AudioFormat::from_extension("M4A"), Some(AudioFormat::M4a));
        assert_eq!(AudioFormat::from_extension("AAC"), Some(AudioFormat::M4a));
        assert_eq!(AudioFormat::from_extension("FLAC"), Some(AudioFormat::Flac));

        // Unsupported or invalid extensions
        assert_eq!(AudioFormat::from_extension("ogg"), None);
        assert_eq!(AudioFormat::from_extension("opus"), None);
        assert_eq!(AudioFormat::from_extension("mp4"), None);
        assert_eq!(AudioFormat::from_extension(""), None);
    }

    #[test]
    fn test_parse_mute_minimal() {
        let cli = Cli::try_parse_from(["ffez", "mute", "clip.mp4"]).unwrap();
        assert!(!cli.dry_run);
        match cli.command {
            Commands::Mute {
                input,
                output,
                overwrite,
            } => {
                assert_eq!(input, PathBuf::from("clip.mp4"));
                assert_eq!(output, None);
                assert!(!overwrite);
            }
            _ => panic!("Expected Commands::Mute"),
        }
    }

    #[test]
    fn test_parse_mute_with_all_options() {
        let cli = Cli::try_parse_from(["ffez", "mute", "clip.mp4", "-o", "out_silent.mp4", "-y"])
            .unwrap();

        match cli.command {
            Commands::Mute {
                input,
                output,
                overwrite,
            } => {
                assert_eq!(input, PathBuf::from("clip.mp4"));
                assert_eq!(output, Some(PathBuf::from("out_silent.mp4")));
                assert!(overwrite);
            }
            _ => panic!("Expected Commands::Mute"),
        }
    }

    #[test]
    fn test_parse_mute_long_overwrite_flag() {
        let cli = Cli::try_parse_from(["ffez", "mute", "clip.mp4", "--overwrite"]).unwrap();
        match cli.command {
            Commands::Mute { overwrite, .. } => assert!(overwrite),
            _ => panic!("Expected Commands::Mute"),
        }
    }

    #[test]
    fn test_parse_audio_minimal() {
        let cli = Cli::try_parse_from(["ffez", "audio", "video.mkv"]).unwrap();
        assert!(!cli.dry_run);
        match cli.command {
            Commands::Audio {
                input,
                format,
                output,
                overwrite,
            } => {
                assert_eq!(input, PathBuf::from("video.mkv"));
                assert_eq!(format, None);
                assert_eq!(output, None);
                assert!(!overwrite);
            }
            _ => panic!("Expected Commands::Audio"),
        }
    }

    #[test]
    fn test_parse_audio_all_formats() {
        let formats = [
            ("mp3", AudioFormat::Mp3),
            ("wav", AudioFormat::Wav),
            ("m4a", AudioFormat::M4a),
            ("flac", AudioFormat::Flac),
        ];

        for (format_str, expected_format) in formats {
            let cli = Cli::try_parse_from([
                "ffez",
                "audio",
                "video.mp4",
                "-f",
                format_str,
                "-o",
                "audio_out",
                "-y",
            ])
            .unwrap();

            match cli.command {
                Commands::Audio {
                    input,
                    format,
                    output,
                    overwrite,
                } => {
                    assert_eq!(input, PathBuf::from("video.mp4"));
                    assert_eq!(format, Some(expected_format));
                    assert_eq!(output, Some(PathBuf::from("audio_out")));
                    assert!(overwrite);
                }
                _ => panic!("Expected Commands::Audio"),
            }
        }
    }

    #[test]
    fn test_parse_dry_run_global_flag() {
        // Dry run before subcommand
        let cli1 = Cli::try_parse_from(["ffez", "--dry-run", "mute", "video.mp4"]).unwrap();
        assert!(cli1.dry_run);

        // Dry run after subcommand
        let cli2 = Cli::try_parse_from(["ffez", "mute", "video.mp4", "--dry-run"]).unwrap();
        assert!(cli2.dry_run);

        // Dry run on audio command
        let cli3 = Cli::try_parse_from(["ffez", "audio", "video.mp4", "--dry-run"]).unwrap();
        assert!(cli3.dry_run);
    }

    #[test]
    fn test_parse_missing_subcommand_fails() {
        assert!(Cli::try_parse_from(["ffez"]).is_err());
    }

    #[test]
    fn test_parse_missing_input_fails() {
        assert!(Cli::try_parse_from(["ffez", "mute"]).is_err());
        assert!(Cli::try_parse_from(["ffez", "audio"]).is_err());
    }

    #[test]
    fn test_parse_invalid_audio_format_fails() {
        assert!(Cli::try_parse_from(["ffez", "audio", "video.mp4", "-f", "ogg"]).is_err());
        assert!(Cli::try_parse_from(["ffez", "audio", "video.mp4", "-f", "opus"]).is_err());
    }

    #[test]
    fn test_parse_unknown_flag_fails() {
        assert!(Cli::try_parse_from(["ffez", "mute", "video.mp4", "--unknown-flag"]).is_err());
    }

    #[test]
    fn test_parse_compress_size_units() {
        let cases = [
            ("25M", 25_000_000),
            ("15MB", 15_000_000),
            ("800KB", 800_000),
            ("1.5KB", 1_500),
        ];

        for (raw, bytes) in cases {
            let cli = Cli::try_parse_from([
                "ffez",
                "compress",
                "clip.mp4",
                "--size",
                raw,
                "-o",
                "small.mp4",
                "-y",
            ])
            .unwrap();
            match cli.command {
                Commands::Compress {
                    input,
                    size,
                    for_platform,
                    fast,
                    quality,
                    gpu,
                    output,
                    overwrite,
                } => {
                    assert_eq!(input, PathBuf::from("clip.mp4"));
                    assert_eq!(size.unwrap().as_u64(), bytes);
                    assert_eq!(for_platform, None);
                    assert!(!fast);
                    assert!(!quality);
                    assert!(!gpu);
                    assert_eq!(output, Some(PathBuf::from("small.mp4")));
                    assert!(overwrite);
                }
                _ => panic!("Expected Commands::Compress"),
            }
        }
    }

    #[test]
    fn test_parse_compress_short_size_flag() {
        let cli = Cli::try_parse_from(["ffez", "compress", "clip.mp4", "-s", "25M"]).unwrap();
        match cli.command {
            Commands::Compress { size, output, .. } => {
                assert_eq!(size.unwrap().as_u64(), 25_000_000);
                assert_eq!(output, None);
            }
            _ => panic!("Expected Commands::Compress"),
        }
    }

    #[test]
    fn test_parse_compress_requires_a_positive_size() {
        assert!(Cli::try_parse_from(["ffez", "compress", "clip.mp4"]).is_err());
        assert!(Cli::try_parse_from(["ffez", "compress", "--size", "25M"]).is_err());
        assert!(Cli::try_parse_from(["ffez", "compress", "clip.mp4", "--size", "nope"]).is_err());
        assert!(Cli::try_parse_from(["ffez", "compress", "clip.mp4", "--size", "0"]).is_err());
        assert!(Cli::try_parse_from(["ffez", "compress", "clip.mp4", "--size", "0B"]).is_err());
        assert!(
            Cli::try_parse_from([
                "ffez", "compress", "clip.mp4", "--size", "25M", "--for", "discord"
            ])
            .is_err()
        );
    }

    #[test]
    fn test_parse_compress_for_discord_and_instagram() {
        let discord =
            Cli::try_parse_from(["ffez", "compress", "clip.mp4", "--for", "discord"]).unwrap();
        match discord.command {
            Commands::Compress {
                input,
                size,
                for_platform,
                ..
            } => {
                assert_eq!(input, PathBuf::from("clip.mp4"));
                assert_eq!(size, None);
                assert_eq!(for_platform, Some(Platform::Discord));
            }
            _ => panic!("Expected Commands::Compress"),
        }

        let instagram = Cli::try_parse_from([
            "ffez",
            "compress",
            "clip.mp4",
            "--for",
            "instagram",
            "--fast",
            "--gpu",
        ])
        .unwrap();
        match instagram.command {
            Commands::Compress {
                size,
                for_platform,
                fast,
                gpu,
                ..
            } => {
                assert_eq!(size, None);
                assert_eq!(for_platform, Some(Platform::Instagram));
                assert!(fast);
                assert!(gpu);
            }
            _ => panic!("Expected Commands::Compress"),
        }

        assert!(Cli::try_parse_from(["ffez", "compress", "clip.mp4", "--for", "twitter"]).is_err());
    }

    #[test]
    fn test_parse_compress_fast_and_quality_conflict() {
        let fast =
            Cli::try_parse_from(["ffez", "compress", "clip.mp4", "-s", "25M", "--fast"]).unwrap();
        match fast.command {
            Commands::Compress { fast, quality, .. } => {
                assert!(fast);
                assert!(!quality);
            }
            _ => panic!("Expected Commands::Compress"),
        }

        let quality =
            Cli::try_parse_from(["ffez", "compress", "clip.mp4", "-s", "25M", "--quality"])
                .unwrap();
        match quality.command {
            Commands::Compress { fast, quality, .. } => {
                assert!(!fast);
                assert!(quality);
            }
            _ => panic!("Expected Commands::Compress"),
        }

        assert!(
            Cli::try_parse_from([
                "ffez",
                "compress",
                "clip.mp4",
                "-s",
                "25M",
                "--fast",
                "--quality"
            ])
            .is_err()
        );
    }

    #[test]
    fn test_parse_compress_gpu_flag() {
        let cli = Cli::try_parse_from([
            "ffez", "compress", "clip.mp4", "-s", "25M", "--gpu", "--fast",
        ])
        .unwrap();
        match cli.command {
            Commands::Compress {
                gpu, fast, quality, ..
            } => {
                assert!(gpu);
                assert!(fast);
                assert!(!quality);
            }
            _ => panic!("Expected Commands::Compress"),
        }
    }

    #[test]
    fn test_parse_platform_discord_and_instagram() {
        let discord =
            Cli::try_parse_from(["ffez", "platform", "clip.mp4", "--target", "discord"]).unwrap();
        match discord.command {
            Commands::Platform {
                input,
                target,
                output,
                overwrite,
            } => {
                assert_eq!(input, PathBuf::from("clip.mp4"));
                assert_eq!(target, Platform::Discord);
                assert_eq!(output, None);
                assert!(!overwrite);
            }
            _ => panic!("Expected Commands::Platform"),
        }

        let instagram = Cli::try_parse_from([
            "ffez",
            "platform",
            "clip.mp4",
            "--target",
            "instagram",
            "-o",
            "small.mp4",
            "-y",
        ])
        .unwrap();
        match instagram.command {
            Commands::Platform {
                target,
                output,
                overwrite,
                ..
            } => {
                assert_eq!(target, Platform::Instagram);
                assert_eq!(output, Some(PathBuf::from("small.mp4")));
                assert!(overwrite);
            }
            _ => panic!("Expected Commands::Platform"),
        }
    }

    #[test]
    fn test_parse_platform_requires_target() {
        assert!(Cli::try_parse_from(["ffez", "platform", "clip.mp4"]).is_err());
        assert!(
            Cli::try_parse_from(["ffez", "platform", "clip.mp4", "--target", "twitter"]).is_err()
        );
    }
}
