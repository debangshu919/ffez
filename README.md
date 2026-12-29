<div align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/debangshu919/ffez/refs/heads/main/assets/images/ffez_light.svg" width="200px">
    <source media="(prefers-color-scheme: light)" srcset="https://raw.githubusercontent.com/debangshu919/ffez/refs/heads/main/assets/images/ffez_dark.svg" width="200px">
    <img alt="ffez Logo" src="https://raw.githubusercontent.com/debangshu919/ffez/refs/heads/main/assets/images/ffez_light.svg" width="200px">
  </picture>
  <br/>
  <a href="https://crates.io/crates/ffez"><img alt="Crates.io Version" src="https://img.shields.io/crates/v/ffez?style=for-the-badge"></a>
  <a href="https://github.com/debangshu919/ffez/actions/workflows/ci.yml"><img alt="CI Status" src="https://img.shields.io/github/actions/workflow/status/debangshu919/ffez/ci.yml?branch=main&style=for-the-badge&cacheSeconds=60"></a>
  <a href="https://codecov.io/gh/debangshu919/ffez"><img alt="Codecov" src="https://img.shields.io/codecov/c/gh/debangshu919/ffez?style=for-the-badge&logo=codecov&logoColor=%23F01F7A&cacheSeconds=300"></a>
  <img alt="Crates.io License (version)" src="https://img.shields.io/crates/l/ffez/0.2.0?style=for-the-badge&cacheSeconds=3600">
</div>
<h3 align="center"><b>A minimal FFmpeg CLI wrapper built for your everyday audio and video tasks.</b></h3>

<p align="center">
  No need to memorize complex FFmpeg flags. <b>ffez</b> handles the syntax, ensures safe atomic file writes, and lets you preview underlying commands before running them.
</p>

<p align="center">
  <a href="#prerequisites">Prerequisites</a> •
  <a href="#installation">Installation</a> •
  <a href="#usage">How to Use</a> •
  <a href="#command-reference">Command Reference</a>
</p>

---

## Prerequisites

- Rust and Cargo for installation via Cargo.
- [FFmpeg](https://ffmpeg.org/download.html) must be installed and available in your system `PATH` (`ffmpeg` and `ffprobe`).

---

## Installation

Install using Cargo
```bash
cargo install ffez
```

On Linux or macOS, install the latest GitHub Release with the shell installer:
```bash
curl -fsSL https://raw.githubusercontent.com/debangshu919/ffez/main/install.sh | sh
```

Pin a version or choose an install directory:
```bash
curl -fsSL https://raw.githubusercontent.com/debangshu919/ffez/main/install.sh | sh -s -- --version 0.2.0
sh ./install.sh --install-dir "$HOME/.local/bin" --force
```

On Windows, run `install.ps1` from this repository.

Make sure FFmpeg is installed and available on your system's PATH.

---

## Usage

### Mute a Video

Strips audio tracks without re-encoding video for instant, lossless output.

```bash
# Saves output to <input>_muted.<ext>
ffez mute video.mp4

# Specify a custom output path
ffez mute video.mp4 -o silent.mp4

# Overwrite existing destination file
ffez mute video.mp4 -y
```

### Extract Audio

Extracts the audio track from a video file. Supports `mp3` (default), `wav`, `m4a`, and `flac`.

```bash
# Extracts to <input>.mp3
ffez audio video.mp4

# Specify format explicitly
ffez audio video.mp4 -f wav

# Automatically infers format from the output extension
ffez audio video.mp4 -o soundtrack.flac
```

### Compress a Video

Re-encodes a video so the whole file lands under a size cap. ffez probes the duration with ffprobe, reserves bitrate for AAC audio, and runs a two-pass H.264 encode. A small share of the target is held back so container overhead still fits. If the bitrate would be too low for the current resolution, the picture is scaled down.

```bash
# Saves output to <input>_compressed.mp4
ffez compress video.mp4 --size 25M

# Custom output path
ffez compress video.mp4 --size 8MB -o small.mp4

# Overwrite an existing destination
ffez compress video.mp4 -s 25M -y

# One quick pass. The size is a little less exact
ffez compress video.mp4 --size 25M --fast

# Search for the best quality that still fits
ffez compress video.mp4 --size 25M --quality

# NVIDIA NVENC, when the driver is available. Combines with --fast or --quality
ffez compress video.mp4 --size 25M --gpu

# Use a platform upload limit instead of --size
ffez compress video.mp4 --for discord
ffez compress video.mp4 --for instagram --fast
```

`--size` accepts values like `25M`, `15MB`, `800KB`, and `1.5GiB`. `--for` accepts `discord` or `instagram` and cannot be combined with `--size`. Discord asks which limit to use: Free 20 MB, Nitro Basic 50 MB, or Nitro 1 GB. Instagram uses 25 MB. `--fast` and `--quality` cannot be combined. Without either flag, compress runs a two-pass encode. `--gpu` keeps that choice and encodes with `h264_nvenc`. If a bitrate encode lands over the cap, ffez retries at a lower bitrate before giving up.

### Fit a Platform Limit

Copies or compresses a video so it fits Discord or Instagram.

```bash
# Discord asks which limit to use: Free 20 MB, Nitro Basic 50 MB, or Nitro 1 GB
ffez platform video.mp4 --target discord

# Instagram uses 25 MB
ffez platform video.mp4 --target instagram

# Custom output path
ffez platform video.mp4 --target instagram -o small.mp4
```

On a terminal, choose the Discord limit with the arrow keys and Enter. When stdin is not a terminal, Discord uses Free 20 MB. If the file is already under the chosen cap, ffez copies it through. Larger files are compressed with a fast encode, using the GPU when NVIDIA NVENC is available.

### Dry Run Preview

Inspect the exact FFmpeg command that would be executed without running it:

```bash
ffez mute video.mp4 --dry-run
ffez audio video.mp4 -o track.wav --dry-run
ffez compress video.mp4 --size 25M --dry-run
ffez compress video.mp4 --for discord --dry-run
ffez platform video.mp4 --target instagram --dry-run
```

`compress` and `platform` need the input file during a dry run. `mute` and `audio` only print flags. The preview shows a summary and one flag per line, then a copyable FFmpeg command. On a terminal the title and paths are colored. Set `NO_COLOR` to turn that off.

---

## Command Reference

| Command | Description | Default Output |
| :--- | :--- | :--- |
| `ffez mute <INPUT>` | Strips audio from video (lossless copy) | `<input>_muted.<ext>` |
| `ffez audio <INPUT>` | Extracts audio track (`mp3`, `wav`, `m4a`, `flac`) | `<input>.<format>` |
| `ffez compress <INPUT> --size <SIZE>` | Re-encodes video under a target size | `<input>_compressed.mp4` |
| `ffez compress <INPUT> --for <PLATFORM>` | Re-encodes video under a Discord or Instagram upload limit | `<input>_compressed.mp4` |
| `ffez platform <INPUT> --target <PLATFORM>` | Fits Discord or Instagram upload limits | `<input>_discord.<ext>` or `<input>_instagram.<ext>` when copied; `.mp4` when compressed |

### Common Flags

| Flag | Description |
| :--- | :--- |
| `-o, --output <PATH>` | Custom output file path |
| `-y, --overwrite` | Overwrite destination file if it already exists |
| `--dry-run` | Print the underlying FFmpeg command without executing it |
| `-h, --help` | Print help information |
| `-V, --version` | Print version |

---

## License

Copyright (c) 2026 [Debangshu Das](https://debangshu.dev).

`ffez` is made available under the terms of either the MIT License or the Apache License 2.0, at your option.

See the [LICENSE-APACHE](LICENSE-APACHE) and [LICENSE-MIT](LICENSE-MIT) files for license details.
