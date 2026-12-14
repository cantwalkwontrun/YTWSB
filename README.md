<div lang="en-GB">

<p align="center">
  <img src="assets/ytwsb-logo.gif" alt="YTWSB">
</p>

YTWSB downloads YouTube videos, playlists and channels on Windows. It offers SponsorBlock category selection, MP3 or Opus audio, and MP4 or HEVC in MKV video.

## Run YTWSB

Download the Windows ZIP from the [latest release](https://github.com/cantwalkwontrun/YTWSB/releases/latest). [Check the download](SECURITY.md#verify-a-download), then extract the whole ZIP to a folder you control.

Keep `YTWSB.ps1` and `YTWSB.cmd` together. Open the launcher for the interactive menu, or run the script from Windows PowerShell 5.1 or PowerShell 7.

```powershell
.\YTWSB.ps1
```

Choose a download folder on the first run. YTWSB remembers it and offers the saved location on later runs.

- `-OutputPath` sets the download folder for one run.
- `-Verbose` shows detailed yt-dlp output.
- `-Log` saves a short session summary in `%LOCALAPPDATA%\YTWSB\logs`. URLs, command lines and personal paths stay out of the log, including with `-Verbose`.
- `-LogPath` writes the same summary to a file you choose.

Use the script directly when supplying URLs, IDs, handles or other parameters. This command lists all available options.

```powershell
Get-Help .\YTWSB.ps1 -Full
```

- During a download, press **Ctrl+C** and choose **Y** to stop or **N** to continue.
- Press **Q** to exit from a menu.

## How files are saved

YTWSB uses the saved library only while that folder exists. If a drive or share goes missing, reconnect it or select **New location**.

Channel and playlist downloads skip broadcasts that are live, scheduled or still being processed. Run the batch again once the replay is ready. Choose **Single** for a direct live video.

Each download runs in a temporary folder on the selected drive. YTWSB ignores external yt-dlp configuration, stops on missing fragments and uses FFprobe to check the format and read the media packets before saving. Existing files are kept. Silent videos have a `[silent]` suffix and duplicate names get a number such as `(2)`. **Best available** ranks resolution before container.

`-DownloadArchive` skips IDs already recorded in the file you supply. Use a different archive for each format or set of cuts you want to keep. Keep the archive and log in separate UTF-8 text files. YTWSB reserves write access to the archive during the download. If a file is saved but the archive update fails, check its entry before retrying to avoid duplicates.

Use `-SponsorBlock none -MarkSponsorBlock` to mark the default categories as chapters without cutting them. A failed SponsorBlock request leaves that item available for retry. Successful items in the same batch are still saved. Check any entries created by older versions separately.

When SponsorBlock removes a segment from an Opus download, YTWSB rebuilds the audio timeline at 160 kb/s to keep joins in order. If `-Mode BestAudio` selects Opus, this step uses the original audio, so allow extra temporary space. YTWSB checks for leftover media when a cut reaches the end of a file. These checks run before saving the file and updating the archive. Previously saved files stay unchanged.

## Dependencies

YTWSB checks Chocolatey, yt-dlp, FFmpeg, ffprobe and Deno at startup. It asks before installing Chocolatey and requests administrator approval when package changes need it.

`-SkipDependencyUpdate` uses existing tools on your PATH. FFmpeg and ffprobe must be in the same directory. yt-dlp uses a JavaScript runtime such as Deno or Node.js for YouTube.

## Windows execution policy

The optional launcher can use `RemoteSigned` for its own session on a personal PC with the `Restricted` policy. If Windows blocks a trusted downloaded copy under `RemoteSigned`, review the script and use **Unblock** in its file properties. Organisation policies and signature requirements still apply.

</div>
