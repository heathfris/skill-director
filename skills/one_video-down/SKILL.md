---
name: one_video-down
description: >-
  使用本地 yt-dlp（D:\project_github\yt-dlp）下载 YouTube（油管）、B站等平台视频并自动合并最高画质音视频，支持提取音频。
  Download videos using the local yt-dlp setup at D:\project_github\yt-dlp.
  Use whenever the user says「下载视频」「保存视频」「下载油管/YouTube/B站视频」「提取音频」or asks to
  download a video, save a video from a URL, or extract video/audio from YouTube,
  Bilibili, or other supported sites. Defaults to the highest available quality
  and automatically merges separate video and audio streams into a single file.
---

# One Video Down (`yt-dlp`)

Use the local portable `yt-dlp` installation at `D:\project_github\yt-dlp` to download videos with highest available quality and automatic audio/video merging.

## Paths & Environment

- **Working directory**: `D:\project_github\yt-dlp`
- **Executable**: `D:\project_github\yt-dlp\yt-dlp.exe`
- **Config file**: `D:\project_github\yt-dlp\yt-dlp.conf` (loaded automatically when running from `D:\project_github\yt-dlp`; configures `--ignore-config`, Node.js runtime, FFmpeg location, and `--no-playlist`)
- **Output directory**: Default to `$HOME\Downloads` (or `D:\idm下载` if it exists on the current machine, or any folder specified by the user)

## Download Procedure

1. **Confirm the video URL** from the user's request. If no URL was provided, ask the user for it.
2. **Run `yt-dlp.exe` from `D:\project_github\yt-dlp`** using PowerShell:
   - **Default (highest quality + auto-merge separate audio/video into one file)**:
     ```powershell
     $outDir = if (Test-Path 'D:\idm下载') { 'D:\idm下载' } else { Join-Path $HOME 'Downloads' }
     Set-Location 'D:\project_github\yt-dlp'
     .\yt-dlp.exe -P $outDir -f "bv*+ba/b" "<VIDEO_URL>"
     ```
   - Try sandboxed execution first. If it fails due to network or local proxy access restrictions, re-run with `BypassSandbox: true`.
3. **Optional overrides** (only when the user explicitly requests them):
   - **Prefer MP4 container/codecs**: `.\yt-dlp.exe -t mp4 "<VIDEO_URL>"`
   - **Cap resolution (e.g., 1080p)**: `.\yt-dlp.exe -f "bv*+ba/b" -S "res:1080" "<VIDEO_URL>"`
   - **Audio only (MP3)**: `.\yt-dlp.exe -x --audio-format mp3 "<VIDEO_URL>"`
   - **Download entire playlist**: `.\yt-dlp.exe -f "bv*+ba/b" --yes-playlist "<PLAYLIST_URL>"`
4. **Verify the result**:
   - Ensure `yt-dlp.exe` exited with code `0`.
   - List the output directory (`$outDir`) to confirm a single merged output file was created (and no unmerged partial `.f*` streams remain).
   - Report the downloaded file path (as a clickable link), filename, and file size to the user.

## Troubleshooting

- **Network / connection error**: Check that the network or system/TUN proxy is active, or pass `--proxy "<PROXY_URL>"` if a specific proxy is needed.
- **HTTP 403 / extractor failure**: Suggest or run `.\yt-dlp.exe -U` in `D:\project_github\yt-dlp` to update `yt-dlp.exe`, then retry.
- **Login / age-restricted / bot-check videos**: Inform the user that the local config does not read browser cookies or PO Token plugins.
