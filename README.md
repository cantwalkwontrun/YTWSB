<div lang="en-GB">

![YTWSB](assets/ytwsb-logo.png)

YTWSB downloads YouTube videos, playlists and channels on Windows. It offers SponsorBlock category selection, MP3 or Opus audio, and MP4 or HEVC in MKV video.

## Run YTWSB

Keep `YTWSB.ps1` and `YTWSB.cmd` together. Open the launcher for the interactive menu, or run the script from Windows PowerShell 5.1 or PowerShell 7.

```powershell
.\YTWSB.ps1
```

Choose a download folder on the first run. YTWSB remembers it and offers the saved location on later runs. Use `-OutputPath` to set a location for one run.

Use the script directly when supplying URLs, IDs, handles or other parameters. To list its options, run `Get-Help .\YTWSB.ps1 -Full`.

During a download, press **Ctrl+C** and choose **Y** to stop or **N** to continue. Press **Q** to exit from a menu. Use `-Verbose` for detailed yt-dlp output or add `-Log` to save a transcript.

## Dependencies

YTWSB checks Chocolatey, yt-dlp, FFmpeg, ffprobe and Deno at startup. It asks before installing Chocolatey and requests administrator approval when package changes need it.

Use `-SkipDependencyUpdate` with existing tools on your PATH. FFmpeg and ffprobe must be in the same directory. yt-dlp uses a JavaScript runtime such as Deno or Node.js for YouTube.

## Windows execution policy

The optional launcher can use `RemoteSigned` for its own session on a personal PC with the `Restricted` policy. If Windows blocks a trusted downloaded copy under `RemoteSigned`, review the script and use **Unblock** in its file properties. Organisation policies and signature requirements still apply.

</div>
