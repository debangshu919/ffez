# Unreleased

- Add `ffez compress --for discord` and `--for instagram` as upload-limit presets.
- Add `ffez platform` for Discord and Instagram upload limits.
- Ask for the Discord limit with an arrow-key menu, and use Free 20 MB when stdin is not a terminal.
- Copy a platform file through when it already fits, otherwise compress it with `--fast` and the GPU when NVENC is available.
- Add a shell installer for Linux and macOS.
- Default the FFmpeg install prompt to yes.

# v0.2.0

- Add `ffez compress`, a two-pass encode that targets a file size.
- Keep variable frame timing while compress runs, and repair equal timestamps that the analysis pass cannot mux.
- Add `ffez compress --fast` and `ffez compress --quality`.
- Add `ffez compress --gpu` to encode with NVIDIA NVENC when the driver is available.
- Retry a bitrate encode at a lower rate when the first result lands over `--size`. Decode on the CPU when `--gpu` encodes with NVENC.
- Color dry-run output on a terminal, and label each compress pass.
- Lay out the dry-run preview with a title, a summary, and one flag per line.
- Drop the background fill from the dry-run title.

# v0.1.0

Initial release with `audio` and `mute` commands.
