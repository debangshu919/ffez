pub mod audio;
pub mod compress;
pub mod mute;
pub mod platform;
pub mod utils;

use std::ffi::OsString;
use std::path::PathBuf;

pub use audio::plan_audio;
pub use compress::{
    CompressMode, CompressPlan, PlannedEncode, QualitySearch, VideoEncoder, VideoSource,
    compress_output_path, plan_compress, plan_compress_mode, plan_retry_after_overshoot,
};
pub use mute::plan_mute;
pub use platform::{
    choose_discord_limit, copy_output_path, discord_free_limit, encode_output_path,
    instagram_limit, resolve_limit,
};

#[derive(Debug, PartialEq)]
pub struct ExecutionPlan {
    pub input: PathBuf,
    pub final_output: PathBuf,
    pub overwrite: bool,
    pub ffmpeg_args: Vec<OsString>,
}
