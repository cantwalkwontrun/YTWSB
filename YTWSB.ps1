#Requires -Version 5.1

<#
.SYNOPSIS
YTWSB
.PARAMETER Url
One or more full URLs, YouTube video, playlist or channel IDs, or channel @handles.
.PARAMETER UrlFile
A text file with URLs, IDs or @handles. Use one bare ID or handle per line.
URLs can also appear in text. UTF-8, Unicode BOMs and the Windows ANSI encoding
are supported. Blank lines and lines starting with # are skipped.
.PARAMETER PlaylistId
A YouTube playlist ID or full playlist URL. A video link containing a playlist also
selects that playlist. This parameter can be combined with Url and UrlFile.
.PARAMETER Mode
Video (or Both) includes video and audio. VideoOnly requests a video-only stream.
MP3 extracts and converts audio to MP3. Opus prefers an original Opus stream and
converts other audio to Opus at 160 kbit/s when needed. BestAudio retains the legacy
command-line option to keep the best available audio format.
.PARAMETER VideoFormat
MP4 is the default. Interactive video downloads offer MP4 or HEVC in MKV.
.PARAMETER Resolution
Choose Best, 480, 720, 1080, 1440, 2160 or 4320. A numbered resolution prefers
the best available at or below that size, or the smallest available if none qualify.
.PARAMETER OutputPath
Set the exact output root for this run. Supports %VARIABLE% environment variable expansion.
The interactive menu remembers the selected YTWSB folder. Command-line downloads use
that folder, or Desktop\YTWSB until a location has been saved. Downloads are grouped
by channel name and @handle, falling back to the channel ID when a handle is unavailable.
.PARAMETER DownloadType
Auto recognises standard YouTube IDs and @handles and passes full URLs to yt-dlp.
Single selects one video. Playlist selects the whole playlist. Channel downloads
available uploads, including Shorts and completed broadcasts, from a channel URL,
UC ID or @handle. Collections skip live, upcoming and still-processing streams.
Selected playlists use a named subfolder by default. Mixed-channel playlists are
grouped under each item's uploader.
.PARAMETER SponsorBlock
Use all, default, none, or some with SponsorBlockCategories. Interactive some opens
the numbered skip list. These choices select categories, not individual timestamps.
.PARAMETER SponsorBlockCategories
Specific removable SponsorBlock categories. Supplying this parameter alone implies
SponsorBlock some. Highlight and chapter markers cannot be selected for removal.
.PARAMETER VideoProfile
Best preserves the selected video streams without re-encoding. HEVC encodes H.265
(CRF 22, medium preset) and AAC in MKV; VideoOnly omits audio. VP9AAC retains the
legacy VP9 (CRF 18) and AAC profile. Encoding is lossy and slower than remuxing.
HEVC and VP9AAC infer MKV unless VideoFormat was explicitly supplied.
.PARAMETER UpdateTools
Retained for compatibility. Dependency checks and required updates now happen by default.
.PARAMETER DownloadArchive
An optional yt-dlp archive used to skip items recorded by previous downloads.
.PARAMETER PlaylistFolders
Group playlist downloads by title or ID, or use None to omit the playlist subfolder.
.PARAMETER MarkSponsorBlock
Include SponsorBlock chapter markers using the selected policy.
.PARAMETER Metadata
Embed metadata in the output file.
.PARAMETER Subtitles
Download subtitles. Embed them in video and save them as separate SRT files for audio.
.PARAMETER Thumbnails
Save and embed thumbnails where the output format supports it.
.PARAMETER WriteInfoJson
Save yt-dlp metadata as a separate JSON file.
.PARAMETER Log
Save a summary in the current user's local YTWSB logs folder. Add -Verbose for console details.
.PARAMETER LogPath
Write the same summary to a specific file. URLs, paths and command lines are omitted.
.PARAMETER SkipDependencyUpdate
Skip dependency checks/updates and use existing tools on PATH. Useful when offline.
.INPUTS
None. Supply URLs, IDs or handles through the parameters or the interactive menu.
.OUTPUTS
None. The script writes media files and reports progress to the console.
.NOTES
Runs on Windows PowerShell 5.1 and PowerShell 7 on Windows. yt-dlp downloads
the media and FFmpeg handles encoding because PowerShell has no built-in equivalents.
Use -Verbose for yt-dlp's routine output. During downloads, Ctrl+C asks before stopping.
#>
[CmdletBinding()]
param (
    [string[]]$Url,
    [string]$UrlFile,
    [ValidateNotNullOrEmpty()]
    [string]$PlaylistId,
    [ValidateSet('Video', 'Both', 'VideoOnly', 'MP3', 'Opus', 'BestAudio')]
    [string]$Mode = 'Video',
    [ValidateSet('MKV', 'MP4')]
    [string]$VideoFormat = 'MP4',
    [ValidateSet('Best', 'VP9AAC', 'HEVC')]
    [string]$VideoProfile = 'Best',
    [string]$OutputPath,
    [string]$DownloadArchive,
    [ValidateSet('None', 'Title', 'Id')]
    [string]$PlaylistFolders = 'None',
    [ValidateSet('all', 'default', 'none', 'some')]
    [string]$SponsorBlock = 'all',
    [ValidateSet('sponsor', 'intro', 'outro', 'selfpromo', 'preview', 'filler',
        'interaction', 'music_offtopic', 'hook')]
    [string[]]$SponsorBlockCategories = @(),
    [switch]$MarkSponsorBlock,
    [switch]$Metadata,
    [switch]$Subtitles,
    [switch]$Thumbnails,
    [switch]$WriteInfoJson,
    [switch]$Log,
    [string]$LogPath,
    [switch]$UpdateTools,
    [ValidateSet('Auto', 'Single', 'Playlist', 'Channel')]
    [string]$DownloadType = 'Auto',
    [switch]$SkipDependencyUpdate,
    [ValidateSet('Best', '480', '720', '1080', '1440', '2160', '4320')]
    [string]$Resolution = 'Best'
)

$ErrorActionPreference = 'Stop'
$managedToolDirectory = $null
$restartParameters = @{}
foreach ($entry in $PSBoundParameters.GetEnumerator()) {
    $restartParameters[$entry.Key] = if ($entry.Value -is [System.Management.Automation.SwitchParameter]) {
        [bool]$entry.Value
    } else {
        , $entry.Value
    }
}
# Default SponsorBlock palette: https://github.com/ajayyy/SponsorBlock/blob/master/src/config.ts
$consoleOutputRedirected = [Console]::IsOutputRedirected
$useTrueColour = $Host.UI.SupportsVirtualTerminal -and -not $consoleOutputRedirected -and $env:TERM -ne 'dumb'
$skipCategories = @(
    [pscustomobject]@{ Id = 'sponsor'; Label = 'Paid sponsorships'; Hex = '#00d400'; Colour = 'Green' },
    [pscustomobject]@{ Id = 'intro'; Label = 'Intro animations'; Hex = '#00ffff'; Colour = 'Cyan' },
    [pscustomobject]@{ Id = 'outro'; Label = 'Endcards and credits'; Hex = '#0202ed'; Colour = 'Blue' },
    [pscustomobject]@{ Id = 'selfpromo'; Label = 'Unpaid/self promotion'; Hex = '#ffff00'; Colour = 'Yellow' },
    [pscustomobject]@{ Id = 'preview'; Label = 'Previews and recaps'; Hex = '#008fd6'; Colour = 'DarkCyan' },
    [pscustomobject]@{ Id = 'filler'; Label = 'Filler/tangents'; Hex = '#7300ff'; Colour = 'DarkMagenta' },
    [pscustomobject]@{
        Id = 'interaction'
        Label = 'Like/subscribe reminders'
        Hex = '#cc00ff'
        Colour = 'Magenta'
    },
    [pscustomobject]@{
        Id = 'music_offtopic'
        Label = 'Non-music sections in music videos'
        Hex = '#ff9900'
        Colour = 'DarkYellow'
    },
    [pscustomobject]@{ Id = 'hook'; Label = 'Hook segments'; Hex = '#395699'; Colour = 'DarkBlue' }
)


function Write-UiLine {
    <#
    .SYNOPSIS
        Write a coloured line to the interactive console.
    #>
    # The console owns this output so callers can capture returned data separately.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '')]
    [CmdletBinding()]
    param (
        # The text to display.
        [string]$Text = '',

        # The colour for consoles without true colour support.
        [ConsoleColor]$Colour = 'Gray',

        # The optional RGB colour as a hexadecimal string.
        [string]$Hex,

        # Show the RGB colour in a swatch after the text.
        [switch]$Swatch
    )

    if ($consoleOutputRedirected -or $env:NO_COLOR -or $env:TERM -eq 'dumb') {
        Write-Host -Object $Text
        return
    }
    if ($useTrueColour -and $Hex) {
        $red = [Convert]::ToInt32($Hex.Substring(1, 2), 16)
        $green = [Convert]::ToInt32($Hex.Substring(3, 2), 16)
        $blue = [Convert]::ToInt32($Hex.Substring(5, 2), 16)
        $escape = [char]27
        if ($Swatch) {
            # Keep the label readable; show the exact category colour in a small block.
            Write-Host -Object ("$Text  ${escape}[48;2;$red;$green;${blue}m  ${escape}[0m")
        } else {
            Write-Host -Object ("${escape}[38;2;$red;$green;${blue}m$Text${escape}[0m")
        }
    } elseif ($Swatch) {
        # Basic terminals use a native colour chip and keep the label readable.
        Write-Host -Object "$Text  " -NoNewline
        Write-Host -Object '  ' -BackgroundColor $Colour
    } elseif ($Colour -in @('Gray', 'White')) {
        # Body labels follow the user's configured foreground, including light themes.
        Write-Host -Object $Text
    } else {
        Write-Host -Object $Text -ForegroundColor $Colour
    }
}


function Read-UiInput {
    <#
    .SYNOPSIS
        Read a trimmed menu response, preserving end of input.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param (
        # The prompt displayed for this input.
        [string]$Prompt
    )

    $answer = Read-Host -Prompt $Prompt
    if ($null -ne $answer) {
        $answer.Trim()
    }
}


function Get-DownloaderArtwork {
    <#
    .SYNOPSIS
        Get the logo pixel rows at the available console width.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param (
        # The console width in character cells.
        [int]$Width = 80
    )

    # Two square pixels per terminal cell avoid stretched full-height blocks.
    # ASCII storage: . transparent, 4 YouTube red, w downward white triangle,
    # n white application lettering.
    $rows = @'
............4444444444444444444444444444444444444444.............
..........44444444444444444444444444444444444444444444...........
.........4444444444444444444444444444444444444444444444..........
.........4444444444444444444444444444444444444444444444..........
........444444444444444444444444444444444444444444444444.........
........444444444444444444444444444444444444444444444444.........
........444444444444444444444444444444444444444444444444.........
........444444444444444444444444444444444444444444444444.........
........444444444444444444444444444444444444444444444444.........
........4444444444444444wwwwwwwwwwwwwwww4444444444444444.........
........44444444444444444wwwwwwwwwwwwww44444444444444444.........
........44444444444444444wwwwwwwwwwwwww44444444444444444.........
........444444444444444444wwwwwwwwwwww444444444444444444.........
........444444444444444444wwwwwwwwwwww444444444444444444.........
........4444444444444444444wwwwwwwwww4444444444444444444.........
........4444444444444444444wwwwwwwwww4444444444444444444.........
........44444444444444444444wwwwwwww44444444444444444444.........
........444444444444444444444wwwwww444444444444444444444.........
........444444444444444444444wwwwww444444444444444444444.........
........4444444444444444444444wwww4444444444444444444444.........
........4444444444444444444444wwww4444444444444444444444.........
........44444444444444444444444ww44444444444444444444444.........
........44444444444444444444444ww44444444444444444444444.........
........444444444444444444444444444444444444444444444444.........
........444444444444444444444444444444444444444444444444.........
........444444444444444444444444444444444444444444444444.........
.........4444444444444444444444444444444444444444444444..........
.........4444444444444444444444444444444444444444444444..........
..........44444444444444444444444444444444444444444444...........
............4444444444444444444444444444444444444444.............
.................................................................
.................................................................
........nn....nn..nnnnnnnn..nn....nn....nnnnnn..nnnnnn...........
........nn....nn.....nn.....nn....nn..nn........nn....nn.........
.........nn..nn......nn.....nn....nn..nn........nn....nn.........
..........nnnn.......nn.....nn.nn.nn....nnnn....nnnnnn...........
...........nn........nn.....nn.nn.nn........nn..nn....nn.........
...........nn........nn.....nn.nn.nn........nn..nn....nn.........
...........nn........nn......nn..nn...nnnnnn....nnnnnn...........
.................................................................
'@ -split '\r?\n'
    if ($Width -ge 65) {
        return $rows
    }
    if ($Width -ge 28) {
        $targetWidth = [Math]::Min(48, $Width)
        $targetHeight = [int][Math]::Round(30 * $targetWidth / 48)
        $padding = '.' * [int][Math]::Floor(($Width - $targetWidth) / 2)
        $result = @()
        for ($y = 0; $y -lt $targetHeight; $y++) {
            $sourceY = [int][Math]::Floor(($y + 0.5) * 30 / $targetHeight)
            $line = New-Object Text.StringBuilder
            $null = $line.Append($padding)
            for ($x = 0; $x -lt $targetWidth; $x++) {
                $sourceX = [int][Math]::Floor(($x + 0.5) * 48 / $targetWidth)
                $null = $line.Append($rows[$sourceY][$sourceX + 8])
            }
            $result += $line.ToString()
        }
        return $result
    }
}


function Write-DownloaderArtwork {
    <#
    .SYNOPSIS
        Render the logo using half-height block characters.
    #>
    # The console owns this output so callers can capture returned data separately.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '')]
    [CmdletBinding()]
    param (
        # Pixel rows generated by Get-DownloaderArtwork.
        [string[]]$Rows
    )

    $plain = $consoleOutputRedirected -or $env:NO_COLOR -or $env:TERM -eq 'dumb'
    $palette = @{
        '4' = @{ Rgb = '255;0;0'; Colour = 'Red' }
        'w' = @{ Rgb = '238;238;238'; Colour = 'White' }
    }
    $escape = [char]27
    for ($y = 0; $y -lt $Rows.Count; $y += 2) {
        $top = $Rows[$y]
        $bottom = if ($y + 1 -lt $Rows.Count) {
            $Rows[$y + 1]
        } else {
            ''
        }
        $width = [Math]::Max($top.Length, $bottom.Length)
        $segments = New-Object 'Collections.Generic.List[object]'
        $segment = $null
        for ($x = 0; $x -lt $width; $x++) {
            $upper = if ($x -lt $top.Length) {
                [string]$top[$x]
            } else {
                '.'
            }
            $lower = if ($x -lt $bottom.Length) {
                [string]$bottom[$x]
            } else {
                '.'
            }
            if ($plain) {
                # Monochrome play triangles become negative space; lettering stays visible.
                $upper = if ($upper -in @('.', 'w')) {
                    '.'
                } else {
                    '4'
                }
                $lower = if ($lower -in @('.', 'w')) {
                    '.'
                } else {
                    '4'
                }
            } else {
                if ($upper -eq 'n') {
                    $upper = 'w'
                }
                if ($lower -eq 'n') {
                    $lower = 'w'
                }
            }
            $background = '.'
            if ($upper -eq '.' -and $lower -eq '.') {
                $foreground = '.'
                $glyph = ' '
            } elseif ($upper -eq $lower) {
                $foreground = $upper
                $glyph = [string][char]0x2588
            } elseif ($upper -eq '.') {
                $foreground = $lower
                $glyph = [string][char]0x2584
            } elseif ($lower -eq '.') {
                $foreground = $upper
                $glyph = [string][char]0x2580
            } else {
                $foreground = $upper
                $background = $lower
                $glyph = [string][char]0x2580
            }
            if ($null -eq $segment -or $segment.Foreground -ne $foreground -or
                $segment.Background -ne $background) {
                $segment = [pscustomobject]@{
                    Foreground = $foreground
                    Background = $background
                    Text = New-Object -TypeName Text.StringBuilder
                }
                $segments.Add($segment)
            }
            $null = $segment.Text.Append($glyph)
        }
        if ($plain) {
            Write-Host -Object (($segments | ForEach-Object { $_.Text.ToString() }) -join '')
        } elseif ($useTrueColour) {
            $line = New-Object Text.StringBuilder
            foreach ($part in $segments) {
                $null = $line.Append("${escape}[0m")
                if ($part.Foreground -ne '.') {
                    $null = $line.Append(('{0}[38;2;{1}m' -f $escape, $palette[$part.Foreground].Rgb))
                }
                if ($part.Background -ne '.') {
                    $null = $line.Append(('{0}[48;2;{1}m' -f $escape, $palette[$part.Background].Rgb))
                }
                $null = $line.Append($part.Text.ToString())
            }
            $null = $line.Append("${escape}[0m")
            Write-Host -Object $line.ToString()
        } else {
            # Foreground/background half-blocks also work in Windows PowerShell 5.1.
            foreach ($part in $segments) {
                $options = @{ Object = $part.Text.ToString(); NoNewline = $true }
                if ($part.Foreground -ne '.') {
                    $options.ForegroundColor = $palette[$part.Foreground].Colour
                }
                if ($part.Background -ne '.') {
                    $options.BackgroundColor = $palette[$part.Background].Colour
                }
                Write-Host @options
            }
            Write-Host -Object ''
        }
    }
}


function Show-DownloaderAnimation {
    <#
    .SYNOPSIS
        Play the embedded falling-block banner once in an interactive console.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param ()

    if (-not $useTrueColour -or $env:NO_COLOR -or $Host.Name -ne 'ConsoleHost' -or [Console]::IsInputRedirected) {
        return $false
    }

    if ($PSVersionTable.PSVersion -ge [version]'7.2' -and $PSStyle.OutputRendering -eq 'PlainText') {
        return $false
    }

    $frameWidth = 64
    $frameHeight = 22
    $frameInterval = 40
    $escape = [char]27
    $compressed = $gzip = $reader = $null
    $cursorHidden = $false
    try {
        $window = $Host.UI.RawUI.WindowSize
        # Leave room for the cursor below the frame and avoid automatic line wrapping.
        if ($window.Width -le $frameWidth -or $window.Height -le $frameHeight) {
            return $false
        }

        # Gzip-compressed block frames generated from the static artwork with ascii.rest.
        $packedFrames = @'
H4sIAAAAAAACCu2d220jORBF/xfYCAwMHILlkb0GFIpjUA7+8IcicICOZCFLslr9LLIeJFtn0Lszo5HZrBK7ee9hNfXwvn3bPe82
29Oxf1T+enh/2v/7zwOt0iqt0iqthrb68P73+Prz8f+n//bfX4fvr8PxHy9/+v76uByHn+P81+s7uu/9/Dk+esflHbcvH98rDH+0
p6cenc54+DlLty/XP57P1A/o8/e4vrf76qXrws9nNplTHev+1nvbMLuajnRD6f7t+vmcXxv78KZe9R+5f7h4aZVWaZVWERwIDgQH
goNWaZVWaZVWERwIjvsSHJfAX152T7un/e2ovQ4/7hi0Squ0SqvoEfQIesRJjwzUyDFp5x+/vHh+z+Zts3v+b/f39ZyYy0l+X768
b/O627zunrf7buRpbV46Pto9y9vBqBqT9VXYYw8xN6Ehl07FvZ1WaZVWUWOoMdRYZWpMoUT6J7iouIEcu/00RlobUX9qmZOW2xk8
Nt/fa5zn971sd5un3UYk14ZtjujOeYFloD270SSp6ly9nKs+8+Wx/QSCFqZVWqVV9CX6En051eyE1pgTP33hOJRV3cF5+tv8j4pU
lvbCd43UNUq1VLaK1DnK9MvBIFK7zhtK/dHOZHXJSDtfz49qoFVaReWiclG5TahcA366xNyEpHG5p9u51oW90K6kjwEy6QfYRq7r
zXPKpVJ/rmvOs9I7+uW6F8eM16wiiybLOKo+mlhX5xwZONtTD/yc7fy6CM4Wp0CrtIpbxC2u1i3mlJhkrIh0f5kR9eEELkuj+/qP
+zpQtjdNj3QYk37tQGH49LVPCpecUyjltITXkJnNKchKNVjrdaU2WgcLigXFgtIqrWLrsHVrt3UBD7IaLf/Vt0R1OyUtf4DtLLXW
vUQluVSqWpKaMvuFl6gyEUiQH0gkJLUu7scBFPMVcwAKAAWAUiFA6d4bGuciAc+gBnETnj/l+VMgB5ADyFEZ5BjeXAV3wuS9IZZ+
Je4dsTxDJF4O3fusr7DPAAmZ20po2EugtPcjK3IBIWMmoKj5/MCd4E5wJ7hTjdxJdjvIugXURpUEeESLSFxRkPXQNh7SrjTIfmiH
DelcXGQ4tD2G9KPlDsAp1UMhW/zeX/UQqAZU0yyqKWbIHc259LKtwySWMI1pN7bSjrC0Q1y6NB0coaVDzIZ1UcDS2SFmYaSCuDK+
MkEKiO6HquXpShAaCA2EBkIDoYHQRmIt/yVSJnf+AQOsj4vV/z2lQCOgUdv1Pd3ZOq198dgbmywlc44mIWMTk2QST4uoO5+JppaK
CZxkzs4ETimVYw0TOsfis3vBdY/AOmAdsA5YVxGsm7s3NMbgIjaUtvH8aojndUUEYaw0iGc82mdYwZSeN8ZdBtsoj44+Qa2LnlUZ
fK/O1U33j76ZdcFk8wcIBgQDgjHZR6a58rgMn307c+YjI+ETYyMjNYvn+D3VZSOkclmMqzoyZS0y1bRMCtaITuQ3A0gJpCTlIl4Q
/3OzQWO4ROz7RdXxrq5IxULsr5SJMdJ1CdfxknkmjQ9T7t6tqVcW+qm8wu1EjJACUXJHqWAojA0LO1ig/G6rq987CI5T952+/umQ
feDGceO48Tty422Rg/RSj3S0ICn4SOtvUrVEOpwYKyd0ewRqpLtmVinp2VFDMbi8+0/+81HOiCQhZf5O66MIScnSQqM/VDdQMXhq
IDk1oY4raBMp2QWmWM0KRhr2O0sJLzh9ijwQh2KTKPtnGpIc7Yy7jUMeqq9l0zwSobKw7ghEzoHyRrCphbdCIqrSIU0Iksc1YBIw
CZjEHTEJ0XJSg9sYJS2BuJ00tUAriNVkLgos+N76EI9B8dzcw1FNoyF1btaOigzXgsbSVjEayh5XZmlK60k0SrInI+Zrjc60JB0x
mZMSr5TZ05Psr9DLKZHX5iGXcWTXSaUt8KcUAeRXKblkV644sOBYcCx4hRa8pH+1tpJZlllunxt6zslgQcHpMTNthZmy4C1vWp7O
SfITLCH1eDPnjd83xSnInG4V3H7FbTE5aMG5kr1a/FacY1alXTdscV+W9nEK3kvX+WxEt1htNPnIJyinhW1nFhKRn36uihEQ//Dm
FsTx4fhwfHh1PrygS8UoVvhkVEWdcRbSq+mUs5YZv9ZUz5z6Ev/shQlvjZzUyXz0UWTBRUVqhKlIggTBn/BcXXRyv6NIRoHRMmHA
C3GLqBExN1LU+8CW636cTsbh4fBweK2tQWEt1mYt6lHvbVmLGmueGuhkYQFvUI8Xp6RV6wPxMrif41S781iDdn9U7UxZsPO9QLId
1KGSAweFg8JB4aCMHRSSfD1AHWnuK83rVbttS/PCgmqdnR71ExXIWN1O9/XpcYJoIwicHc4OZ4ezuwtn14BPAXwDvlu2BBXkeTrn
iXrusxZr8ImqJgiCIAicJk4Tp4nTxGlW7TRZdcBi+Gzt6Jt7pBRBEARBEARB4FZxq7hV3Cpudc1uFS9ViZf6rGmOZL2JIAiCIAiC
IAgCV4urxdXianG1uFp/V9v6HZrJniAIgiAIgiAIgiBwtjhbnC3OFmdb1Nn+bkm+3W3ejr+/7odJmz/6varP/P5uIt4NMvGH1V8I
EjDZZsZpcu5YTZEcqdWJw6XT1H74N9fr8iXYa0b6xWvt6Et1nkIzVE6EK/IUnaGiTkWUp4gUYDoJgiBgGDAMGAYMA4YBw1jZ6ryR
wxM2byxZw/CGW5YiXE0oAzLPU5DviyZIhnmKc8Zl0IoAtq0EjsxGuiq8MREp/IIgCIIg4BfwC/gF/AJ+Ab+QOanBoPEuIYlHEBOX
aUyRRXwhSWqk7RaSyCNdWSFJ76qlkESfp7suJBHliUKSkdmSQhKCIAgYBgwDhgHDgGHAMNghoSUME6gHADGAGEAMIAYQA4gBxGD/
CQKGAcOAYcAwYBgwDHZ5LDvZA2IAMYAYQAwgBhADiAHEwDBgGDAMGAYMA4YBw4BhMNkHgxilvyu26UPZrVUM8nQXW6uo8nRHW6tk
5ukutlaZh21r2lplKtL1ba0yjBR+QRDwC/gF/AJ+Ab+AX8AvCIJCEgpJKCShkIRCEgpJKCShkASGAcOAYcAwYBgwDBgGDAOGAcOA
YcAwYBgwDBgGDAOGAcOAYcAwYBgtMoz/AQzbxQ8OzAEA
'@
        $compressed = [IO.MemoryStream]::new([Convert]::FromBase64String($packedFrames), $false)
        $gzip = [IO.Compression.GZipStream]::new($compressed, [IO.Compression.CompressionMode]::Decompress)
        $reader = [IO.StreamReader]::new($gzip, [Text.Encoding]::UTF8)
        $frames = $reader.ReadToEnd().Split([char]30)

        $moveToFrame = "${escape}[$($frameHeight)F"
        $position = ''
        $Host.UI.Write("${escape}[?25l")
        $cursorHidden = $true
        $clock = [Diagnostics.Stopwatch]::StartNew()
        for ($index = 0; $index -lt $frames.Count; $index++) {
            $wait = $index * $frameInterval - $clock.ElapsedMilliseconds
            if ($wait -gt 0) {
                Start-Sleep -Milliseconds $wait
            }
            $currentWindow = $Host.UI.RawUI.WindowSize
            if ($currentWindow.Width -ne $window.Width -or $currentWindow.Height -ne $window.Height) {
                return $false
            }
            $Host.UI.Write($position + $frames[$index])
            $position = $moveToFrame
        }
        return $true
    } catch {
        Write-Debug -Message "Using the static banner. $($_.Exception.Message)"
        return $false
    } finally {
        if ($cursorHidden) {
            try {
                $Host.UI.Write("${escape}[0m${escape}[?25h")
            } catch {
                Write-Debug -Message "Could not restore the console cursor. $($_.Exception.Message)"
            }
        }
        foreach ($stream in $reader, $gzip, $compressed) {
            if ($null -ne $stream) {
                $stream.Dispose()
            }
        }
    }
}


function Get-DownloaderBannerWidth {
    <#
    .SYNOPSIS
        Get the number of console columns available for the banner.
    #>
    [CmdletBinding()]
    [OutputType([int])]
    param ()

    try {
        $width = $Host.UI.RawUI.WindowSize.Width
        if ($width -gt 0) {
            return ($width - 1)
        }
    } catch {
        Write-Debug -Message "Using the default console width. $($_.Exception.Message)"
    }
    return 80
}


function Show-DownloaderBanner {
    <#
    .SYNOPSIS
        Show the YTWSB logo.
    #>
    [CmdletBinding()]
    param ()

    $width = Get-DownloaderBannerWidth
    $divider = '-' * [Math]::Max(11, [Math]::Min(65, $width))
    Write-UiLine -Text $divider -Colour DarkGray
    Write-UiLine
    if (-not (Show-DownloaderAnimation)) {
        # Fit the fallback to the current window if the console resized during playback.
        $width = Get-DownloaderBannerWidth
        Write-DownloaderArtwork -Rows @(Get-DownloaderArtwork -Width $width)
        if ($width -lt 65) {
            Write-UiLine -Text 'YTWSB' -Colour White -Hex '#eeeeee'
        }
        $divider = '-' * [Math]::Max(11, [Math]::Min(65, $width))
    }
    Write-UiLine -Text $divider -Colour DarkGray
}


function Resolve-DownloadUrl {
    <#
    .SYNOPSIS
        Resolve one URL, YouTube ID or handle and check it against the requested scope.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param (
        # A full URL, a bare YouTube ID or a channel @handle.
        [string]$Value,

        # The requested download scope.
        [string]$Type,

        # Return the canonical YouTube playlist URL for the dedicated PlaylistId parameter.
        [switch]$YouTubePlaylist
    )

    $Value = $Value.Trim()
    if ($Value -match '[\x00-\x1f\x7f]') {
        throw 'Supply one URL, YouTube ID or @handle per item.'
    }
    $site = 'https://www.youtube.com'
    $videoIdPattern = '[A-Za-z0-9_-]{11}'
    if ($Value -notmatch '^https?://') {
        # Prefixes are case-sensitive. An 11-character video ID can itself start with PL or UC.
        $playlistPattern = '^(?:(?:PL|LL|EC|UU|FL|RD|UL|TL|PU|OLAK5uy_)[A-Za-z0-9_-]{10,}|RDMM|WL|LL|LM)$'
        if ($Value -cmatch "^$videoIdPattern$") {
            $Value = "$site/watch?v=$Value"
        } elseif ($Value -cmatch '^UC[A-Za-z0-9_-]{22}$') {
            $Value = "$site/channel/$Value"
        } elseif ($Value -match '^@[^\s/@\\?#&%]+$') {
            $Value = "$site/@" + [Uri]::EscapeDataString($Value.Substring(1))
        } elseif ($Value -cmatch $playlistPattern -or
            ($Type -eq 'Playlist' -and $Value -cmatch '^[A-Za-z0-9_-]+$')) {
            # An explicit playlist scope can also resolve older, unprefixed playlist IDs.
            $Value = "$site/playlist?list=$Value"
        } else {
            throw 'Expected an HTTP or HTTPS URL, a YouTube video, playlist or channel ID, or an @handle.'
        }
    }

    $uri = $null
    if (-not [Uri]::TryCreate($Value, [UriKind]::Absolute, [ref]$uri) -or
        $uri.Scheme -notin @('http', 'https') -or -not $uri.Host) {
        throw 'Expected a full HTTP or HTTPS URL.'
    }
    if ($Type -eq 'Auto') {
        return $Value
    }
    $isYouTube = $uri.DnsSafeHost -match '(^|\.)youtube\.com$'
    if ($Type -eq 'Channel') {
        $channelPattern = '^(/(?:@[^/]+|(?:channel|user|c)/[^/]+))' +
            '(?:/(?:featured|videos|shorts|streams|live|playlists|community|posts|about|releases|podcasts|courses))?/?$'
        if (-not $isYouTube -or $uri.AbsolutePath -notmatch $channelPattern) {
            throw 'Channel mode requires a YouTube channel URL, a channel ID starting with UC, or an @handle.'
        }
        # A channel root lets yt-dlp collect uploads from every tab.
        return $site + $Matches[1]
    }

    $isShortLink = $uri.DnsSafeHost -match '^(?:www\.)?youtu\.be$'
    $isEmbedHost = $uri.DnsSafeHost -match '(^|\.)youtube-nocookie\.com$'
    if (-not ($isYouTube -or $isShortLink -or $isEmbedHost)) {
        if ($YouTubePlaylist) {
            throw 'PlaylistId requires a YouTube playlist URL or ID.'
        }
        return $Value
    }

    $path = $uri.AbsolutePath.TrimEnd('/')
    # Windows PowerShell's URI parser can drop a trailing dot from an HTTP path.
    $inputPath = $Value.Split([char[]]'?#', 2)[0].TrimEnd('/')
    if ($inputPath.EndsWith('.') -and -not $path.EndsWith('.')) {
        $path += '.'
    }
    $isPlaylistEmbed = $path -ceq '/embed/videoseries'
    $isVideo = if ($isShortLink) {
        $path -cmatch "^/$videoIdPattern$"
    } else {
        ($path -ceq '/watch' -and $uri.Query -cmatch "(?:^\?|&)v=$videoIdPattern(?:&|$)") -or
            (-not $isPlaylistEmbed -and $path -cmatch "^/(?:shorts|live|embed|v)/$videoIdPattern$") -or
            $path -cmatch '^/clip/[A-Za-z0-9_-]+$'
    }
    if ($Type -eq 'Single') {
        if (-not $isVideo) {
            throw 'Single video requires a video URL or an 11-character video ID.'
        }
        return $Value
    }

    $list = [regex]::Match($uri.Query, '(?:^\?|&)list=([A-Za-z0-9_-]+)(?:&|$)')
    $playlistPage = -not $isShortLink -and ($path -cin @('/playlist', '/watch') -or $isPlaylistEmbed)
    if (-not $list.Success -or -not ($isVideo -or $playlistPage)) {
        throw 'Playlist requires a playlist URL, a video link containing list=, or a playlist ID.'
    }
    if ($YouTubePlaylist -or $isEmbedHost -or $isPlaylistEmbed -or -not $playlistPage) {
        return "$site/playlist?list=" + $list.Groups[1].Value
    }
    $Value
}


function Read-DownloadRequest {
    <#
    .SYNOPSIS
        Read the download scope and its URL, ID or handle from the console.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject], [string])]
    param (
        # The starting download scope.
        [string]$Type,

        # Offer the download scope menu.
        [switch]$ChooseType,

        # Resume directly at the input prompt.
        [switch]$ReturnToUrl,

        # Allow Back from the first scope or input prompt to the download folder.
        [switch]$CanChangeFolder
    )

    :request while ($true) {
        if ($ChooseType -and -not $ReturnToUrl) {
            while ($true) {
                Write-UiLine -Text ''
                Write-UiLine -Text 'Download scope' -Colour Cyan
                Write-UiLine -Text '  1. Single video [default]' -Colour White
                Write-UiLine -Text '  2. Entire playlist' -Colour White
                Write-UiLine -Text '  3. Entire YouTube channel' -Colour White
                if ($CanChangeFolder) {
                    Write-UiLine -Text '  B. Back   Q. Exit' -Colour Yellow
                } else {
                    Write-UiLine -Text '  Q. Exit' -Colour Gray
                }
                $choice = Read-UiInput -Prompt 'Choose scope [1]'
                if ($null -eq $choice -or $choice -in @('exit', 'q')) {
                    return $null
                }
                if ($choice -in @('b', 'back')) {
                    if ($CanChangeFolder) {
                        return 'Back'
                    }
                    Write-Warning -Message 'This is the first editable step.'
                    continue
                }
                if ($choice -in @('', '1')) {
                    $Type = 'Single'
                    break
                }
                if ($choice -eq '2') {
                    $Type = 'Playlist'
                    break
                }
                if ($choice -eq '3') {
                    $Type = 'Channel'
                    break
                }
                Write-Warning -Message 'Choose 1, 2 or 3.'
            }
        }
        $ReturnToUrl = $false
        $prompt = switch ($Type) {
            'Single' {
                'Video URL or ID'
            }
            'Playlist' {
                'Playlist URL or ID'
            }
            'Channel' {
                'Channel URL, ID or @handle'
            }
            default {
                'Video, playlist or channel URL, ID or @handle'
            }
        }
        while ($true) {
            if ($ChooseType -or $CanChangeFolder) {
                Write-UiLine -Text '  B. Back   Q. Exit' -Colour Yellow
            } else {
                Write-UiLine -Text '  Q. Exit' -Colour Gray
            }
            $entry = Read-UiInput -Prompt $prompt
            if ($null -eq $entry -or $entry -in @('exit', 'q')) {
                return $null
            }
            if ($entry -match '^(?i:b|back)$') {
                if ($ChooseType) {
                    continue request
                }
                if ($CanChangeFolder) {
                    return 'Back'
                }
                Write-Warning -Message 'This is the first editable step; DownloadType was supplied on the command line.'
                continue
            }
            try {
                $urls = @(Get-DownloadUrl -Values @($entry) -Type $Type)
                if (-not $urls.Count) {
                    throw 'Enter a URL, YouTube ID or channel @handle.'
                }
                return [pscustomobject]@{ Type = $Type; Urls = $urls }
            } catch {
                Write-Warning -Message $_.Exception.Message
            }
        }
    }
}


function Read-DownloadMode {
    <#
    .SYNOPSIS
        Read the requested media type and audio format.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param (
        # Resume at the audio format menu.
        [switch]$ReturnToAudio,

        # Honour a video encoder selected on the command line.
        [string]$FixedProfile
    )

    $allowSilent = $FixedProfile -ne 'VP9AAC'
    $allowAudio = $FixedProfile -notin @('HEVC', 'VP9AAC')

    while ($true) {
        if ($ReturnToAudio) {
            $choice = '2'
            $ReturnToAudio = $false
        } else {
            Write-UiLine
            Write-UiLine -Text 'Media to download' -Colour Cyan
            if ($allowSilent) {
                Write-UiLine -Text '  1. Video only (no audio)' -Colour White
            }
            if ($allowAudio) {
                Write-UiLine -Text '  2. Audio only (MP3 or Opus)' -Colour White
            } else {
                Write-UiLine -Text "  Selected video profile is $FixedProfile." -Colour Cyan
            }
            Write-UiLine -Text '  3. Video with audio [default]' -Colour White
            Write-UiLine -Text '  B. Back   Q. Exit' -Colour Yellow
            $choice = Read-UiInput -Prompt 'Choose media [3]'
            if ($null -eq $choice) {
                return $null
            }
        }
        switch ($choice) {
            '1' {
                if ($allowSilent) {
                    return 'VideoOnly'
                }
                Write-Warning -Message "$FixedProfile requires video with audio. Choose 3 or go back."
            }
            '3' {
                return 'Video'
            }
            '' {
                return 'Video'
            }
            'exit' {
                return $null
            }
            'q' {
                return $null
            }
            'b' {
                return 'Back'
            }
            'back' {
                return 'Back'
            }
            '2' {
                if (-not $allowAudio) {
                    Write-Warning -Message "$FixedProfile requires video. Choose a listed option or go back."
                    break
                }
                while ($true) {
                    Write-UiLine -Text 'Audio format' -Colour Cyan
                    Write-UiLine -Text '  1. MP3 [default; widest compatibility]' -Colour White
                    Write-UiLine -Text '  2. Opus [more efficient compression]' -Colour White
                    Write-UiLine -Text '  B. Back   Q. Exit' -Colour Yellow
                    $audioChoice = Read-UiInput -Prompt 'Choose audio format [1]'
                    if ($null -eq $audioChoice -or $audioChoice -in @('exit', 'q')) {
                        return $null
                    }
                    if ($audioChoice -in @('b', 'back')) {
                        break
                    }
                    if ($audioChoice -in @('', '1')) {
                        return 'MP3'
                    }
                    if ($audioChoice -eq '2') {
                        return 'Opus'
                    }
                    Write-Warning -Message 'Choose 1 or 2.'
                }
            }
            default {
                Write-Warning -Message 'Choose one of the listed media options.'
            }
        }
    }
}


function Read-VideoOutput {
    <#
    .SYNOPSIS
        Read the requested video format and encoding profile.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject], [string])]
    param ()

    while ($true) {
        Write-UiLine -Text 'Video format' -Colour Cyan
        Write-UiLine -Text '  1. MP4 [default]' -Colour White
        Write-UiLine -Text '  2. HEVC/H.265 in MKV (slower re-encode)' -Colour White
        Write-UiLine -Text '  B. Back   Q. Exit' -Colour Yellow
        $choice = Read-UiInput -Prompt 'Choose video format [1]'
        if ($null -eq $choice -or $choice -in @('exit', 'q')) {
            return $null
        }
        if ($choice -in @('b', 'back')) {
            return 'Back'
        }
        if ($choice -in @('', '1')) {
            return [pscustomobject]@{ Format = 'MP4'; Profile = 'Best' }
        }
        if ($choice -eq '2') {
            return [pscustomobject]@{ Format = 'MKV'; Profile = 'HEVC' }
        }
        Write-Warning -Message 'Choose 1 or 2.'
    }
}


function Read-SponsorBlockCategory {
    <#
    .SYNOPSIS
        Read the SponsorBlock categories to remove.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param ()

    while ($true) {
        Write-UiLine
        Write-UiLine -Text 'SponsorBlock skip list' -Colour Cyan
        for ($index = 0; $index -lt $skipCategories.Count; $index++) {
            $category = $skipCategories[$index]
            $line = '  {0}. {1} ({2})' -f ($index + 1), $category.Label, $category.Id
            Write-UiLine -Text $line -Colour $category.Colour -Hex $category.Hex -Swatch
        }
        Write-UiLine -Text '  B. Back   Q. Exit' -Colour Yellow
        $answer = Read-UiInput -Prompt 'Category numbers or names (commas or spaces)'
        if ($null -eq $answer -or $answer -in @('exit', 'q')) {
            return $null
        }
        if ($answer -match '^(?i:b|back)$') {
            return 'Back'
        }
        $tokens = @($answer -split '[,;\s]+' | Where-Object { $_ })
        $selected = @()
        $invalid = $tokens.Count -eq 0
        foreach ($token in $tokens) {
            $number = 0
            if ([int]::TryParse($token, [ref]$number) -and $number -ge 1 -and $number -le $skipCategories.Count) {
                $selected += $skipCategories[$number - 1].Id
            } else {
                $category = $skipCategories | Where-Object Id -EQ $token | Select-Object -First 1
                if ($category) {
                    $selected += $category.Id
                } else {
                    $invalid = $true
                }
            }
        }
        if ($invalid) {
            Write-Warning -Message 'Choose at least one valid category; no selection was applied.'
            continue
        }
        $selected | Select-Object -Unique
        return
    }
}


function Read-SponsorBlockSelection {
    <#
    .SYNOPSIS
        Read the SponsorBlock policy and optional categories.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject], [string])]
    param ()

    :sponsor while ($true) {
        while ($true) {
            Write-UiLine -Text 'SponsorBlock' -Colour Cyan
            Write-UiLine -Text '  B. Back   Q. Exit' -Colour Yellow
            $answer = Read-UiInput -Prompt 'Skip sponsored or unwanted segments? [Y/n]'
            if ($null -eq $answer -or $answer -in @('exit', 'q')) {
                return $null
            }
            if ($answer -in @('b', 'back')) {
                return 'Back'
            }
            if ($answer -in @('n', 'no')) {
                return [pscustomobject]@{ Policy = 'none'; Categories = @() }
            }
            if ($answer -in @('', 'y', 'yes')) {
                break
            }
            Write-Warning -Message 'Enter Y or N.'
        }
        while ($true) {
            Write-UiLine -Text 'Segments to skip' -Colour Cyan
            Write-UiLine -Text '  1. All removable categories [default]' -Colour White
            Write-UiLine -Text '  2. Choose categories' -Colour White
            Write-UiLine -Text '  B. Back   Q. Exit' -Colour Yellow
            $answer = Read-UiInput -Prompt 'Choose categories [1]'
            if ($null -eq $answer -or $answer -in @('exit', 'q')) {
                return $null
            }
            if ($answer -in @('b', 'back')) {
                continue sponsor
            }
            if ($answer -in @('', '1', 'all')) {
                return [pscustomobject]@{ Policy = 'all'; Categories = @() }
            }
            if ($answer -in @('2', 'some')) {
                $categories = Read-SponsorBlockCategory
                if (-not $categories) {
                    return $null
                }
                if ($categories -eq 'Back') {
                    continue
                }
                return [pscustomobject]@{ Policy = 'some'; Categories = @($categories) }
            }
            Write-Warning -Message 'Choose 1 or 2.'
        }
    }
}


function Read-VideoResolution {
    <#
    .SYNOPSIS
        Read the preferred video resolution.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param ()

    $choices = @('Best', '480', '720', '1080', '1440', '2160', '4320')
    while ($true) {
        Write-UiLine -Text 'Preferred resolution per video' -Colour Cyan
        Write-UiLine -Text '  1. Best available [default]' -Colour White
        Write-UiLine -Text '  2. 480p   3. 720p   4. 1080p' -Colour White
        Write-UiLine -Text '  5. 1440p  6. 2160p (4K)  7. 4320p (8K)' -Colour White
        Write-UiLine -Text '  B. Back   Q. Exit' -Colour Yellow
        $answer = Read-UiInput -Prompt 'Choose 1-7 or enter a resolution [1]'
        if ($null -eq $answer -or $answer -in @('exit', 'q')) {
            return $null
        }
        if ($answer -in @('b', 'back')) {
            return 'Back'
        }
        if ($answer -in @('', 'best')) {
            return 'Best'
        }
        if ($answer -match '^[1-7]$') {
            return $choices[([int]$answer - 1)]
        }
        if ($answer -eq '4k') {
            return '2160'
        }
        if ($answer -eq '8k') {
            return '4320'
        }
        $resolution = $answer -replace 'p$', ''
        if ($resolution -in $choices[1..6]) {
            return $resolution
        }
        Write-Warning -Message 'Choose 1 to 7 or enter one of the listed resolutions.'
    }
}


function Read-DownloadSelection {
    <#
    .SYNOPSIS
        Collect the media, resolution and SponsorBlock settings.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject], [string])]
    param (
        # Offer the media type menu.
        [switch]$ChooseMode,

        # Offer the video format menu.
        [switch]$ChooseVideoOutput,

        # Offer the video resolution menu.
        [switch]$ChooseResolution,

        # Offer the SponsorBlock menu.
        [switch]$ChooseSponsorBlock
    )

    $selectedMode = $Mode
    $selectedFormat = $VideoFormat
    $selectedProfile = $VideoProfile
    $selectedResolution = $Resolution
    $selectedPolicy = $SponsorBlock
    $selectedCategories = @($SponsorBlockCategories)
    if (-not $ChooseSponsorBlock -and $selectedPolicy -eq 'some' -and
        -not $restartParameters.ContainsKey('SponsorBlockCategories')) {
        # A previous menu answer applies to that download only.
        $selectedCategories = @()
    }
    $fixedProfile = if (-not $ChooseVideoOutput) { $VideoProfile }
    $returnToAudio = $false
    $step = 'Mode'
    :selection while ($true) {
        switch ($step) {
            'Mode' {
                if ($ChooseMode) {
                    $selectedMode = Read-DownloadMode -ReturnToAudio:$returnToAudio -FixedProfile $fixedProfile
                    $returnToAudio = $false
                    if (-not $selectedMode) {
                        return $null
                    }
                    if ($selectedMode -eq 'Back') {
                        return 'Back'
                    }
                }
                $step = 'Output'
            }
            'Output' {
                if ($ChooseVideoOutput) {
                    # Each download gets a fresh output choice; audio must not inherit a video encode.
                    $selectedFormat = 'MP4'
                    $selectedProfile = 'Best'
                    if ($selectedMode -in @('Video', 'Both', 'VideoOnly')) {
                        $videoOutput = Read-VideoOutput
                        if ($null -eq $videoOutput) {
                            return $null
                        }
                        if ($videoOutput -eq 'Back') {
                            if ($ChooseMode) {
                                $step = 'Mode'
                                continue selection
                            }
                            return 'Back'
                        }
                        $selectedFormat = $videoOutput.Format
                        $selectedProfile = $videoOutput.Profile
                    }
                }
                $step = 'Resolution'
            }
            'Resolution' {
                if ($ChooseResolution -and $selectedMode -in @('Video', 'Both', 'VideoOnly')) {
                    $resolutionChoice = Read-VideoResolution
                    if ($null -eq $resolutionChoice) {
                        return $null
                    }
                    if ($resolutionChoice -eq 'Back') {
                        if ($ChooseVideoOutput) {
                            $step = 'Output'
                            continue selection
                        }
                        if ($ChooseMode) {
                            $step = 'Mode'
                            continue selection
                        }
                        return 'Back'
                    }
                    $selectedResolution = $resolutionChoice
                }
                $step = 'SponsorBlock'
            }
            'SponsorBlock' {
                $choice = [pscustomobject]@{ Policy = $selectedPolicy; Categories = $selectedCategories }
                if ($ChooseSponsorBlock) {
                    $choice = Read-SponsorBlockSelection
                } elseif ($selectedPolicy -eq 'some' -and -not $selectedCategories.Count) {
                    $categories = Read-SponsorBlockCategory
                    if (-not $categories) {
                        return $null
                    }
                    $choice = if ($categories -eq 'Back') {
                        'Back'
                    } else {
                        [pscustomobject]@{ Policy = 'some'; Categories = @($categories) }
                    }
                }
                if ($null -eq $choice) {
                    return $null
                }
                if ($choice -eq 'Back') {
                    if ($ChooseResolution -and $selectedMode -in @('Video', 'Both', 'VideoOnly')) {
                        $step = 'Resolution'
                        continue selection
                    }
                    if ($ChooseVideoOutput -and $selectedMode -in @('Video', 'Both', 'VideoOnly')) {
                        $step = 'Output'
                        continue selection
                    }
                    if ($ChooseMode) {
                        $returnToAudio = $selectedMode -in @('MP3', 'Opus')
                        $step = 'Mode'
                        continue selection
                    }
                    return 'Back'
                }
                return [pscustomobject]@{
                    Mode = $selectedMode
                    Format = $selectedFormat
                    Profile = $selectedProfile
                    Resolution = $selectedResolution
                    Policy = $choice.Policy
                    Categories = @($choice.Categories)
                }
            }
        }
    }
}


function Read-DownloadSetup {
    <#
    .SYNOPSIS
        Collect one interactive download request.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param (
        # Offer the download scope menu.
        [switch]$ChooseType,

        # Offer the media type menu.
        [switch]$ChooseMode,

        # Offer the video format menu.
        [switch]$ChooseVideoOutput,

        # Offer the video resolution menu.
        [switch]$ChooseResolution,

        # Offer the SponsorBlock menu.
        [switch]$ChooseSponsorBlock,

        # Offer the library location once, before the first download in this session.
        [switch]$ChooseFolder,

        # The previously selected library root, if any.
        [string]$SavedFolder
    )

    $selectedType = $DownloadType
    $returnToUrl = $false
    $folder = $SavedFolder
    $location = @{}
    $readFolder = $ChooseFolder
    while ($true) {
        if ($readFolder) {
            $folder = Read-DownloadLocation -CurrentFolder $folder -Selection $location
            if (-not $folder) {
                return $null
            }
            $readFolder = $false
        }
        $requestOptions = @{
            Type = $selectedType
            ChooseType = $ChooseType
            ReturnToUrl = $returnToUrl
            CanChangeFolder = $ChooseFolder
        }
        $request = Read-DownloadRequest @requestOptions
        if ($null -eq $request) {
            return $null
        }
        if ($request -eq 'Back') {
            $readFolder = $true
            $returnToUrl = $false
            continue
        }
        $selectedType = $request.Type
        $selectionOptions = @{
            ChooseMode = $ChooseMode
            ChooseVideoOutput = $ChooseVideoOutput
            ChooseResolution = $ChooseResolution
            ChooseSponsorBlock = $ChooseSponsorBlock
        }
        $selection = Read-DownloadSelection @selectionOptions
        if ($null -eq $selection) {
            return $null
        }
        if ($selection -eq 'Back') {
            $returnToUrl = $true
            continue
        }
        $selection | Add-Member -NotePropertyMembers @{ Type = $selectedType; Urls = $request.Urls; Folder = $folder; NewParent = $location.Parent }
        return $selection
    }
}


function Assert-DownloadSelection {
    <#
    .SYNOPSIS
        Validate the selected format, profile and SponsorBlock combination.
    #>
    [CmdletBinding()]
    param (
        # An interactive skip-list prompt can still supply categories.
        [switch]$AllowCategoryPrompt
    )

    if ($VideoProfile -eq 'HEVC' -and ($Mode -notin @('Video', 'Both', 'VideoOnly') -or $VideoFormat -ne 'MKV')) {
        throw 'The HEVC profile requires a video mode and -VideoFormat MKV.'
    }
    if ($VideoProfile -eq 'VP9AAC' -and ($Mode -notin @('Video', 'Both') -or $VideoFormat -ne 'MKV')) {
        throw 'The VP9AAC profile requires -Mode Video (or Both) and -VideoFormat MKV.'
    }
    if ($SponsorBlock -eq 'some' -and -not $SponsorBlockCategories.Count -and -not $AllowCategoryPrompt) {
        throw 'SponsorBlock some requires at least one SponsorBlockCategories entry.'
    }
    if ($SponsorBlock -ne 'some' -and $SponsorBlockCategories.Count) {
        throw 'SponsorBlockCategories requires -SponsorBlock some, or omit -SponsorBlock to infer some.'
    }
}


function Get-DefaultDownloadPath {
    <#
    .SYNOPSIS
        Get the download folder under the Windows Desktop.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param ()

    $desktop = [Environment]::GetFolderPath('Desktop')
    if (-not $desktop) {
        throw 'Desktop path is unavailable. Supply -OutputPath.'
    }
    Join-Path -Path $desktop -ChildPath 'YTWSB'
}


function Get-SavedDownloadFolder {
    <#
    .SYNOPSIS
        Read the literal library root saved for this Windows user.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param (
        # The per-user preference file.
        [string]$SettingsFile
    )

    try {
        $path = [IO.File]::ReadAllText($SettingsFile, [Text.UTF8Encoding]::new($false, $true)).TrimEnd()
    } catch [IO.FileNotFoundException], [IO.DirectoryNotFoundException] {
        return
    }
    if ($path -notmatch '^(?:[A-Za-z]:[\\/]|\\\\[^\\/]+[\\/][^\\/]+)' -or
        $path.IndexOfAny([IO.Path]::GetInvalidPathChars()) -ge 0) {
        throw 'The saved download location is not an absolute Windows folder path.'
    }
    [IO.Path]::GetFullPath($path)
}


function Test-DownloadFolderAvailable {
    <#
    .SYNOPSIS
        Require the actual saved library, including when its parent is an empty mount point.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param (
        # The literal, absolute library path.
        [string]$Folder
    )

    [IO.Directory]::Exists($Folder)
}


function Save-DownloadFolder {
    <#
    .SYNOPSIS
        Save a confirmed library root without exposing a partially written preference.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param (
        # The per-user preference file.
        [string]$SettingsFile,

        # The exact path of the library folder.
        [string]$Folder
    )

    if (-not $PSCmdlet.ShouldProcess($SettingsFile, 'Save the default YTWSB folder')) {
        return
    }
    $directory = [IO.Path]::GetDirectoryName($SettingsFile)
    $null = [IO.Directory]::CreateDirectory($directory)
    $temporary = [IO.Path]::Combine($directory, [Guid]::NewGuid().ToString('N') + '.tmp')
    try {
        [IO.File]::WriteAllText($temporary, $Folder, [Text.UTF8Encoding]::new($false))
        # Concurrent launches may briefly hold the existing file, or both try the first save.
        for ($attempt = 0; ; $attempt++) {
            try {
                if ([IO.File]::Exists($SettingsFile)) {
                    [IO.File]::Replace($temporary, $SettingsFile, [Management.Automation.Language.NullString]::Value)
                } else {
                    [IO.File]::Move($temporary, $SettingsFile)
                }
                break
            } catch [IO.IOException] {
                if ($attempt -ge 5) {
                    throw
                }
                Start-Sleep -Milliseconds (20 * ($attempt + 1))
            }
        }
    } finally {
        [IO.File]::Delete($temporary)
    }
}


function Show-DownloadFolderPicker {
    <#
    .SYNOPSIS
        Open a Windows folder picker and return the selected parent folder.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param (
        # The folder to show when the picker opens.
        [string]$InitialFolder
    )

    if (-not [Environment]::UserInteractive -or $Host.Name -eq 'ServerRemoteHost' -or
        ($Host.Name -eq 'ConsoleHost' -and [Console]::IsInputRedirected)) {
        throw 'A local interactive desktop is needed for the folder picker.'
    }
    # Windows Forms needs STA even when the caller runs PowerShell with -MTA.
    $runspace = [runspacefactory]::CreateRunspace()
    $shell = [powershell]::Create()
    try {
        $runspace.ApartmentState = 'STA'
        $runspace.ThreadOptions = 'ReuseThread'
        $runspace.Open()
        $shell.Runspace = $runspace
        $browse = {
            param ([string]$StartFolder)
            $ErrorActionPreference = 'Stop'
            Add-Type -AssemblyName System.Windows.Forms
            $dialog = [Windows.Forms.FolderBrowserDialog]::new()
            try {
                $dialog.Description = 'Choose where to create the YTWSB folder'
                $dialog.ShowNewFolderButton = $true
                if ($dialog.PSObject.Properties['UseDescriptionForTitle']) {
                    $dialog.UseDescriptionForTitle = $true
                }
                if ([IO.Directory]::Exists($StartFolder)) {
                    $dialog.SelectedPath = $StartFolder
                }
                if ($dialog.ShowDialog() -eq [Windows.Forms.DialogResult]::OK) {
                    $dialog.SelectedPath
                }
            } finally {
                $dialog.Dispose()
            }
        }
        $null = $shell.AddScript($browse.ToString()).AddArgument($InitialFolder)
        $result = $shell.Invoke()
        if ($shell.HadErrors) {
            throw $shell.Streams.Error[0]
        }
        if ($result.Count) {
            [string]$result[0]
        }
    } finally {
        $shell.Dispose()
        $runspace.Dispose()
    }
}


function Read-DownloadLocation {
    <#
    .SYNOPSIS
        Choose a library root or reuse the displayed location.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param (
        # The saved or currently selected library root.
        [string]$CurrentFolder,
        # Track a new, explicitly chosen parent until the user confirms the setup.
        [hashtable]$Selection = @{}
    )

    $startFolder = [Environment]::GetFolderPath('Desktop')
    while ($true) {
        Write-UiLine
        Write-UiLine -Text 'Download folder' -Colour Cyan
        if ($CurrentFolder) {
            Write-UiLine -Text "  1. Default [Enter]  $CurrentFolder"
            Write-UiLine -Text '  2. New location...'
            Write-UiLine -Text '  Q. Exit' -Colour Yellow
            $answer = Read-Host -Prompt 'Choose location [1]'
            if ($null -eq $answer) {
                return
            }
            $answer = $answer.Trim()
            if ($answer -in @('q', 'exit')) {
                return
            }
            if ($answer -in @('', '1', 'd', 'default')) {
                $pending = $Selection.Parent -and [IO.Directory]::Exists($Selection.Parent) -and
                    $CurrentFolder -eq [IO.Path]::Combine($Selection.Parent, 'YTWSB') -and -not [IO.File]::Exists($CurrentFolder)
                if ($pending -or (Test-DownloadFolderAvailable -Folder $CurrentFolder)) {
                    return $CurrentFolder
                }
                Write-Warning -Message 'That location is unavailable. Reconnect the drive or choose New location.'
                continue
            }
            if ($answer -notin @('2', 'n', 'new')) {
                Write-Warning -Message 'Choose 1 for Default, 2 for New location or Q to exit.'
                continue
            }
            if ([IO.Directory]::Exists($CurrentFolder)) {
                $startFolder = $CurrentFolder
            }
        }
        Write-UiLine -Text 'Choose a parent folder for YTWSB, or select an existing YTWSB folder.'
        try {
            $picked = Show-DownloadFolderPicker -InitialFolder $startFolder
        } catch {
            Write-Debug -Message $_.Exception.Message
            Write-UiLine -Text 'The folder picker is unavailable. Enter an existing folder path.' -Colour Yellow
            while ($true) {
                $entered = Read-Host -Prompt 'Folder path (B to cancel, Q to exit)'
                if ($null -eq $entered -or $entered.Trim() -in @('q', 'exit')) {
                    return
                }
                $entered = $entered.Trim().Trim('"')
                if ($entered -in @('', 'b', 'back')) {
                    $picked = $null
                    break
                }
                try {
                    $picked = Resolve-UserPath -Path $entered -Literal
                    if (-not [IO.Directory]::Exists($picked)) {
                        $picked = Resolve-UserPath -Path $entered
                    }
                    if ([IO.Directory]::Exists($picked)) {
                        break
                    }
                } catch {
                    Write-Debug -Message $_.Exception.Message
                }
                Write-Warning -Message 'Choose an existing folder or enter B to cancel.'
            }
        }
        if (-not $picked) {
            if ($CurrentFolder) {
                continue
            }
            return
        }
        $directory = [IO.DirectoryInfo]::new($picked)
        $root = if ($directory.FullName -match '[\\/]YTWSB[\\/]*$') {
            $directory.FullName.TrimEnd([char[]]'\/')
        } else {
            [IO.Path]::Combine($directory.FullName, 'YTWSB')
        }
        if ([IO.File]::Exists($root)) {
            Write-Warning -Message "A file already uses the name '$root'. Choose another folder."
            continue
        }
        $Selection.Parent = if (-not [IO.Directory]::Exists($root)) { $directory.FullName }
        Write-UiLine -Text "Download folder  $root"
        return $root
    }
}


function Resolve-UserPath {
    <#
    .SYNOPSIS
        Expand environment variables and resolve a supplied path.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param (
        # The path supplied to the downloader.
        [string]$Path,

        # Preserve environment variable syntax in a folder name.
        [switch]$Literal
    )

    if (-not $Literal) {
        $Path = [Environment]::ExpandEnvironmentVariables($Path)
    }
    $provider = $null
    $drive = $null
    $resolved = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path, [ref]$provider, [ref]$drive)
    if ($provider.Name -ne 'FileSystem') {
        throw "Choose a filesystem path. '$Path' belongs to the $($provider.Name) provider."
    }
    $resolved
}


function Get-ManagedToolPath {
    <#
    .SYNOPSIS
        Find an executable in its Chocolatey installation.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param (
        # The directory containing the Chocolatey shims.
        [string]$Directory,

        # The executable filename.
        [string]$Name
    )

    $path = Join-Path -Path $Directory -ChildPath $Name
    if (Test-Path -LiteralPath $path -PathType Leaf) {
        return $path
    }
    if ($Name -eq 'deno.exe') {
        # The Deno package deliberately removes its shim and installs the executable under lib.
        $root = if ((Split-Path -Leaf -Path $Directory) -eq 'bin') {
            Split-Path -Parent -Path $Directory
        } else {
            $Directory
        }
        $path = Join-Path -Path $root -ChildPath 'lib\deno\deno.exe'
        if (Test-Path -LiteralPath $path -PathType Leaf) {
            return $path
        }
    }
}


function Get-ToolPath {
    <#
    .SYNOPSIS
        Locate a managed tool or resolve its executable on PATH.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param (
        # The executable filename.
        [string]$Name,

        # Allow the executable to be absent.
        [switch]$Optional
    )

    if ($managedToolDirectory -and $Name -in @('yt-dlp.exe', 'ffmpeg.exe', 'ffprobe.exe', 'deno.exe')) {
        $managedPath = Get-ManagedToolPath -Directory $managedToolDirectory -Name $Name
        if ($managedPath) {
            return $managedPath
        }
    }
    # PowerShell can append PATHEXT to a name that already ends in .exe.
    # Skip double extensions such as yt-dlp.exe.cmd and try the next match.
    $command = Get-Command -Name $Name -CommandType Application -All -ErrorAction SilentlyContinue |
        Where-Object { $_.Source -and -not [IO.Path]::GetFileName($_.Source).StartsWith("$Name.", [StringComparison]::OrdinalIgnoreCase) } |
        Select-Object -First 1
    if ($command -and (Test-Path -LiteralPath $command.Source -PathType Leaf)) {
        return $command.Source
    }
    if (-not $Optional) {
        throw "Required tool '$Name' was not found on PATH. Install it or correct PATH, then run this script again."
    }
}


function Invoke-CheckedTool {
    <#
    .SYNOPSIS
        Run a native command and validate its exit code.
    #>
    # The console owns this output so callers can capture returned data separately.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '')]
    [CmdletBinding()]
    [OutputType([int])]
    param (
        # The full path to the native command.
        [string]$Executable,

        # The native argument list.
        [string[]]$Arguments,

        # The exit codes treated as successful.
        [int[]]$SuccessCodes = @(0)
    )

    # Native stderr is an ErrorRecord in Windows PowerShell, even when exit code is 0.
    $ErrorActionPreference = 'Continue'
    $PSNativeCommandUseErrorActionPreference = $false
    $global:LASTEXITCODE = $null
    & $Executable @Arguments 2>&1 | ForEach-Object {
        if ($null -ne $_) {
            Write-Host -Object $_.ToString()
        }
    }
    $toolExitCode = $LASTEXITCODE
    if ($null -eq $toolExitCode -or $toolExitCode -notin $SuccessCodes) {
        throw "$(Split-Path -Leaf -Path $Executable) failed (exit code '$toolExitCode'). Check the output above."
    }
    $toolExitCode
}


function Invoke-DependencyQuery {
    <#
    .SYNOPSIS
        Query Chocolatey and emit its response lines.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param (
        # The full path to Chocolatey.
        [string]$Executable,

        # The Chocolatey query arguments.
        [string[]]$Arguments
    )

    $ErrorActionPreference = 'Continue'
    $PSNativeCommandUseErrorActionPreference = $false
    $global:LASTEXITCODE = $null
    $lines = @(& $Executable @Arguments 2>&1 | ForEach-Object { if ($null -ne $_) {
                $_.ToString()
            } })
    if ($null -eq $LASTEXITCODE -or $LASTEXITCODE -notin @(0, 2)) {
        throw "Chocolatey dependency query failed (exit code '$LASTEXITCODE'). Check its sources/network, or use -SkipDependencyUpdate."
    }
    $lines
}


function ConvertTo-DependencyVersion {
    <#
    .SYNOPSIS
        Normalise a numeric Chocolatey version for comparison.
    #>
    [CmdletBinding()]
    [OutputType([version])]
    param (
        # The package version as reported by Chocolatey.
        [string]$Value
    )

    if ($Value -notmatch '^\d+(?:\.\d+){0,3}$') {
        return $null
    }
    $parts = @($Value.Split('.'))
    while ($parts.Count -lt 4) {
        $parts += '0'
    }
    $version = $null
    if ([version]::TryParse(($parts -join '.'), [ref]$version)) {
        return $version
    }
}


function Get-ChocolateyInventory {
    <#
    .SYNOPSIS
        Get the installed versions of the managed packages.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param (
        # The full path to Chocolatey.
        [string]$Executable
    )

    $versions = @(
        Invoke-DependencyQuery -Executable $Executable -Arguments @('--version') |
            Where-Object { $_ -match '^\d+\.\d+\.\d+(?:\.\d+)?(?:-[A-Za-z0-9.-]+)?$' }
    )
    if ($versions.Count -ne 1) {
        throw 'Could not identify the Chocolatey version.'
    }
    $version = ConvertTo-DependencyVersion -Value ($versions[0].Split('-')[0])
    $arguments = @('list', '--limit-output')
    if ($version.Major -lt 2) {
        $arguments += '--local-only'
    }
    $packages = @{}
    foreach ($line in @(Invoke-DependencyQuery -Executable $Executable -Arguments $arguments)) {
        if ($line -match '^([^|]+)\|([^|]+)$' -and $Matches[1] -in @('chocolatey', 'yt-dlp', 'ffmpeg', 'deno')) {
            $packages[$Matches[1].ToLowerInvariant()] = $Matches[2]
        }
    }
    if (-not $packages.ContainsKey('chocolatey')) {
        $packages['chocolatey'] = $versions[0]
    }
    $packages
}


function Get-DependencyUpgradePlan {
    <#
    .SYNOPSIS
        Identify missing or outdated downloader dependencies.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param (
        # The full path to Chocolatey.
        [string]$Executable
    )

    $installed = Get-ChocolateyInventory -Executable $Executable
    $pins = @{}
    foreach ($line in @(Invoke-DependencyQuery -Executable $Executable -Arguments @('pin', 'list', '--limit-output'))) {
        if ($line -match '^([^|]+)\|([^|]+)$') {
            $pins[$Matches[1].ToLowerInvariant()] = $Matches[2]
        }
    }
    $directory = Split-Path -Parent -Path $Executable
    $binDirectory = Join-Path -Path $directory -ChildPath 'bin'
    if ((Split-Path -Leaf -Path $directory) -ne 'bin' -and
        (Test-Path -LiteralPath $binDirectory -PathType Container)) {
        $directory = Join-Path -Path $directory -ChildPath 'bin'
    }
    $definitions = @(
        @{ Id = 'chocolatey'; Files = @() },
        @{ Id = 'yt-dlp'; Files = @('yt-dlp.exe') },
        @{ Id = 'ffmpeg'; Files = @('ffmpeg.exe', 'ffprobe.exe') },
        @{ Id = 'deno'; Files = @('deno.exe') }
    )
    $pending = New-Object 'Collections.Generic.List[object]'
    try {
        for ($index = 0; $index -lt $definitions.Count; $index++) {
            $package = $definitions[$index]
            $id = $package.Id
            Write-Progress -Id 3 -Activity 'Checking dependency updates' -Status $id -PercentComplete ($index * 25)
            if ($pins.ContainsKey($id)) {
                Write-Warning -Message "$id is pinned in Chocolatey; keeping its selected version."
                continue
            }
            $current = if ($installed.ContainsKey($id)) {
                ConvertTo-DependencyVersion -Value $installed[$id]
            } else {
                $null
            }
            if ($installed.ContainsKey($id) -and $null -eq $current) {
                Write-Warning -Message "$id uses a custom/prerelease version; automatic updates will preserve it."
                continue
            }
            $latest = $null
            $latestText = $null
            $searchArguments = @('search', $id, '--exact', '--limit-output')
            foreach ($line in (Invoke-DependencyQuery -Executable $Executable -Arguments $searchArguments)) {
                $match = [regex]::Match($line, ('^(?i:' + [regex]::Escape($id) + ')\|([^|]+)$'))
                if (-not $match.Success) {
                    continue
                }
                $candidateText = $match.Groups[1].Value
                $candidate = ConvertTo-DependencyVersion -Value $candidateText
                if ($null -eq $candidate) {
                    throw "Unsupported Chocolatey version '$candidateText' for $id."
                }
                if ($null -eq $latest -or $candidate -gt $latest) {
                    $latest = $candidate
                    $latestText = $candidateText
                }
            }
            if ($null -eq $latest) {
                throw "Chocolatey could not find $id in its configured sources. Use -SkipDependencyUpdate to use existing tools."
            }
            $missingFile = @($package.Files | Where-Object {
                    -not (Get-ManagedToolPath -Directory $directory -Name $_)
                }).Count -gt 0
            if ($null -eq $current -or $latest -gt $current) {
                $pending.Add([pscustomobject]@{ Id = $id; Version = $latestText; Repair = $false })
            } elseif ($missingFile) {
                $pending.Add([pscustomobject]@{ Id = $id; Version = $installed[$id]; Repair = $true })
            }
        }
    } finally {
        Write-Progress -Id 3 -Activity 'Checking dependency updates' -Completed
    }
    [pscustomobject]@{ Executable = $Executable; Directory = $directory; Pending = $pending.ToArray() }
}


function Get-DependencyUpgradeCommand {
    <#
    .SYNOPSIS
        Build the Chocolatey upgrade command for the selected packages.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param (
        # The full path to Chocolatey.
        [string]$Executable,

        # The package IDs, versions and repair flags in the plan.
        [object[]]$Packages
    )

    $quotedExecutable = $Executable.Replace("'", "''")
    $lines = @('$ErrorActionPreference = ''Stop''', '$PSNativeCommandUseErrorActionPreference = $false', 'try {')
    foreach ($package in $Packages) {
        if ($package.Id -cnotin @('chocolatey', 'yt-dlp', 'ffmpeg', 'deno') -or
            $null -eq (ConvertTo-DependencyVersion -Value $package.Version)) {
            throw 'The dependency updater received an unrecognised package or version.'
        }
        $command = "    & '$quotedExecutable' upgrade '$($package.Id)' --version '$($package.Version)' " +
        '-y --no-progress --use-package-exit-codes --install-if-not-installed'
        if ($package.Repair) {
            $command += ' --force'
        }
        $lines += $command
        $lines += '    if ($null -eq $LASTEXITCODE) { exit 1 }'
        $lines += '    if ($LASTEXITCODE -notin @(0, 2)) { exit $LASTEXITCODE }'
    }
    $lines += @('    exit 0', '} catch { [Console]::Error.WriteLine($_.Exception.Message); exit 1 }')
    $lines -join "`n"
}


function Test-DependencyAdministrator {
    <#
    .SYNOPSIS
        Check whether this process has administrator rights.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param ()

    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    ([Security.Principal.WindowsPrincipal]$identity).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}


function Get-MachineChocolateyRoot {
    <#
    .SYNOPSIS
        Get the machine Chocolatey installation directory.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param (
        # Require the machine-wide ChocolateyInstall variable.
        [switch]$RequireRegistration
    )

    $root = [Environment]::GetEnvironmentVariable('ChocolateyInstall', 'Machine')
    if (-not $root -and $RequireRegistration) {
        return
    }
    if (-not $root) {
        $root = Join-Path -Path ([Environment]::GetFolderPath('CommonApplicationData')) -ChildPath 'chocolatey'
    }
    [IO.Path]::GetFullPath($root)
}


function Get-ChocolateyExecutable {
    <#
    .SYNOPSIS
        Locate the machine Chocolatey executable.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param ()

    $root = Get-MachineChocolateyRoot
    foreach ($relativePath in @('bin\choco.exe', 'choco.exe')) {
        $path = Join-Path -Path $root -ChildPath $relativePath
        if (Test-Path -LiteralPath $path -PathType Leaf) {
            return $path
        }
    }
    Get-ToolPath -Name 'choco.exe' -Optional
}


function Invoke-DependencyMaintenance {
    <#
    .SYNOPSIS
        Run dependency maintenance in a separate administrator process.
    #>
    [CmdletBinding()]
    [OutputType([int])]
    param (
        # The internally generated installer or upgrade command.
        [string]$Command,

        # The message to display while the helper runs.
        [string]$Status
    )

    $root = (Get-MachineChocolateyRoot).Replace("'", "''")
    # Run package maintenance with the Windows PowerShell modules and machine tool directories.
    $preamble = @'
$ErrorActionPreference = 'Stop'
$env:ChocolateyInstall = '__ROOT__'
$env:Path = [Environment]::GetEnvironmentVariable('Path', 'Machine')
$env:PSModulePath = [IO.Path]::Combine($PSHOME, 'Modules')
$tempRoot = Join-Path ([Environment]::GetFolderPath('Windows')) 'Temp'
if ((Get-Item -LiteralPath $tempRoot).Attributes -band [IO.FileAttributes]::ReparsePoint) {
    throw 'The Windows temporary directory is redirected.'
}
$privateTemp = Join-Path $tempRoot ('YTWSB-' + [Guid]::NewGuid().ToString('N'))
$security = New-Object Security.AccessControl.DirectorySecurity
$security.SetAccessRuleProtection($true, $false)
foreach ($sid in @('S-1-5-18', 'S-1-5-32-544')) {
    $identity = New-Object Security.Principal.SecurityIdentifier($sid)
    $rule = New-Object Security.AccessControl.FileSystemAccessRule($identity, 'FullControl', 'ContainerInherit,ObjectInherit', 'None', 'Allow')
    $security.AddAccessRule($rule)
}
$null = [IO.Directory]::CreateDirectory($privateTemp, $security)
$env:TEMP = $env:TMP = $privateTemp
try {
'@
    $cleanup = @'
} finally {
    try {
        $directory = Get-Item -LiteralPath $privateTemp -ErrorAction SilentlyContinue
        if ($directory -and $directory.FullName -eq $privateTemp -and
            $directory.Parent.FullName -eq $tempRoot -and -not ($directory.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            $directory.Delete($true)
        }
    } catch { Write-Warning 'Could not remove temporary Chocolatey files.' }
}
'@
    $helper = $preamble.Replace('__ROOT__', $root) + "`n" + $Command + "`n" + $cleanup
    $encoded = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($helper))
    $engine = Join-Path -Path ([Environment]::GetFolderPath('System')) -ChildPath 'WindowsPowerShell\v1.0\powershell.exe'
    $options = @{
        FilePath = $engine
        WorkingDirectory = [IO.Path]::GetDirectoryName($engine)
        ArgumentList = @('-NoLogo', '-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-EncodedCommand', $encoded)
        WindowStyle = 'Hidden'
        Wait = $true
        PassThru = $true
        ErrorAction = 'Stop'
    }
    if (-not (Test-DependencyAdministrator)) {
        $options.Verb = 'RunAs'
    }
    Write-UiLine -Text $Status -Colour Cyan
    $statusText = 'Waiting for Chocolatey; administrator approval may be required'
    Write-Progress -Id 3 -Activity 'Updating dependencies' -Status $statusText -PercentComplete -1
    try {
        try {
            $process = Start-Process @options
        } catch {
            throw 'Could not start the dependency updater. Administrator approval may have been cancelled. Use -SkipDependencyUpdate to use existing tools.'
        }
        try {
            return $process.ExitCode
        } finally {
            $process.Dispose()
        }
    } finally {
        Write-Progress -Id 3 -Activity 'Updating dependencies' -Completed
    }
}


function Invoke-DependencyUpgrade {
    <#
    .SYNOPSIS
        Apply a scoped plan to the machine Chocolatey installation.
    #>
    [CmdletBinding()]
    [OutputType([int])]
    param (
        # The full path to Chocolatey.
        [string]$Executable,

        # The planned versions and repairs.
        [object[]]$Packages
    )

    $root = Get-MachineChocolateyRoot -RequireRegistration
    if (-not $root -or
        $Executable -notin @((Join-Path -Path $root -ChildPath 'bin\choco.exe'), (Join-Path -Path $root -ChildPath 'choco.exe'))) {
        throw 'Automatic upgrades require the machine Chocolatey installation. Use -SkipDependencyUpdate with separately installed tools.'
    }
    $item = Get-Item -LiteralPath $Executable
    while ($item) {
        if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) {
            throw 'Automatic upgrades cannot use a redirected Chocolatey installation.'
        }
        $item = if ($item -is [IO.FileInfo]) {
            $item.Directory
        } else {
            $item.Parent
        }
    }
    $command = Get-DependencyUpgradeCommand -Executable $Executable -Packages $Packages
    $packagesText = ($Packages | ForEach-Object { $_.Id + ' ' + $_.Version }) -join ', '
    Invoke-DependencyMaintenance -Command $command -Status "Updating dependencies: $packagesText"
}


function Install-DownloaderChocolatey {
    <#
    .SYNOPSIS
        Install Chocolatey from its official installer.
    #>
    [CmdletBinding()]
    [OutputType([int])]
    param ()

    $command = @'
$ErrorActionPreference = 'Stop'
try {
    $path = $env:ChocolateyInstall
    while ($path) {
        $item = Get-Item -LiteralPath $path -ErrorAction SilentlyContinue
        if ($item -and ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            throw 'Chocolatey cannot be installed into a redirected directory.'
        }
        $path = Split-Path -Parent $path
    }
    $env:chocolateyDownloadUrl = $null
    $env:chocolateyVersion = $null
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    $request = @{
        Uri = 'https://community.chocolatey.org/install.ps1'
        UseBasicParsing = $true
        MaximumRedirection = 0
        TimeoutSec = 60
    }
    $installer = Invoke-WebRequest @request
    & ([scriptblock]::Create($installer.Content))
    exit 0
} catch { [Console]::Error.WriteLine($_.Exception.Message); exit 1 }
'@
    Invoke-DependencyMaintenance -Command $command -Status 'Downloading and installing Chocolatey from its official source...'
}


function Assert-ManagedToolDirectory {
    <#
    .SYNOPSIS
        Check that all required Chocolatey tools are present.
    #>
    [CmdletBinding()]
    param (
        # The Chocolatey executable directory.
        [string]$Directory
    )

    foreach ($name in @('yt-dlp.exe', 'ffmpeg.exe', 'ffprobe.exe', 'deno.exe')) {
        if (-not (Get-ManagedToolPath -Directory $Directory -Name $name)) {
            throw "Dependency '$name' is missing from its Chocolatey installation. Repair the package or use -SkipDependencyUpdate with existing tools."
        }
    }
}


function Update-DownloaderDependency {
    <#
    .SYNOPSIS
        Check and apply required downloader dependency changes.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([pscustomobject])]
    param ()

    $choco = Get-ChocolateyExecutable
    $changed = $false
    if (-not $choco) {
        try {
            $answer = Read-Host -Prompt 'Chocolatey is missing. Download and install it from community.chocolatey.org? [y/N]'
        } catch {
            throw 'Chocolatey is missing and this session cannot prompt. Use -SkipDependencyUpdate with existing tools.'
        }
        if ($answer -notmatch '^\s*(y|yes)\s*$') {
            Write-UiLine -Text 'Using existing tools on PATH for this run.' -Colour Yellow
            return [pscustomobject]@{ Directory = $null; Changed = $false }
        }
        if (-not $PSCmdlet.ShouldProcess('Chocolatey', 'Download and install')) {
            return [pscustomobject]@{ Directory = $null; Changed = $false }
        }
        $code = Install-DownloaderChocolatey
        if ($code -in @(1641, 3010)) {
            throw 'Chocolatey setup requires a Windows restart. Restart before downloading.'
        }
        if ($null -eq $code -or $code -ne 0) {
            throw "Chocolatey installation failed (exit code '$code'). See https://chocolatey.org/install."
        }
        $choco = Get-ChocolateyExecutable
        if (-not $choco) {
            throw 'Chocolatey installation finished but choco.exe could not be found.'
        }
        $changed = $true
    }
    Write-UiLine -Text 'Checking Chocolatey, yt-dlp, FFmpeg/ffprobe and Deno...' -Colour Cyan
    $plan = Get-DependencyUpgradePlan -Executable $choco
    if ($plan.Pending.Count) {
        $packageNames = $plan.Pending.Id -join ', '
        if (-not $PSCmdlet.ShouldProcess($packageNames, 'Apply dependency updates')) {
            return [pscustomobject]@{ Directory = $null; Changed = $false }
        }
        $code = Invoke-DependencyUpgrade -Executable $choco -Packages $plan.Pending
        if ($code -in @(1641, 3010, 350, 1604)) {
            throw "Dependency maintenance requires a Windows restart (Chocolatey exit code $code). Restart before downloading."
        }
        if ($null -eq $code -or $code -notin @(0, 2)) {
            throw "Dependency update failed (Chocolatey exit code '$code'). Check Chocolatey's local log, or use -SkipDependencyUpdate."
        }
        $installed = Get-ChocolateyInventory -Executable $choco
        foreach ($package in $plan.Pending) {
            $actual = if ($installed.ContainsKey($package.Id)) {
                ConvertTo-DependencyVersion -Value $installed[$package.Id]
            } else {
                $null
            }
            if ($null -eq $actual -or $actual -lt (ConvertTo-DependencyVersion -Value $package.Version)) {
                throw "The $($package.Id) update could not be verified. Check Chocolatey's local log."
            }
        }
        $changed = $true
    }
    Assert-ManagedToolDirectory -Directory $plan.Directory
    Write-UiLine -Text 'Dependency check completed.' -Colour Green
    [pscustomobject]@{ Directory = $plan.Directory; Changed = $changed }
}


function Restart-Downloader {
    <#
    .SYNOPSIS
        Run a fresh PowerShell process with the current downloader arguments.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param (
        # The absolute path to the downloader script.
        [string]$ScriptPath,

        # The original bound script parameters.
        [hashtable]$Parameters,

        # The verified directory containing the managed tools.
        [string]$ToolDirectory
    )

    if (-not $PSCmdlet.ShouldProcess($ScriptPath, 'Restart the downloader')) {
        return
    }
    $state = @{ ScriptPath = $ScriptPath; Parameters = $Parameters; ToolDirectory = $ToolDirectory }
    $stateXml = [System.Management.Automation.PSSerializer]::Serialize($state, 5)
    $command = @'
$ErrorActionPreference = 'Stop'
try {
    $state = [System.Management.Automation.PSSerializer]::Deserialize([IO.File]::ReadAllText('__STATE_PATH__'))
    $ytwsbResumeToolDirectory = $state.ToolDirectory
    $parameters = $state.Parameters
    $global:LASTEXITCODE = 0
    & $state.ScriptPath @parameters
    exit $LASTEXITCODE
} catch { [Console]::Error.WriteLine($_.Exception.Message); exit 1 }
'@
    $engine = if ($PSVersionTable.PSEdition -eq 'Core') {
        'pwsh.exe'
    } else {
        'powershell.exe'
    }
    $statePath = Join-Path -Path ([IO.Path]::GetTempPath()) -ChildPath ('ytwsb-restart-' + [Guid]::NewGuid().ToString('N') + '.clixml')
    Write-UiLine -Text 'Dependencies updated. Restarting YTWSB...' -Colour Green
    $stream = [IO.File]::Open($statePath, [IO.FileMode]::CreateNew)
    try {
        try {
            $bytes = [Text.Encoding]::UTF8.GetBytes($stateXml)
            $stream.Write($bytes, 0, $bytes.Length)
        } finally {
            $stream.Dispose()
        }
        # Run the original script under the inherited policy. Only its arguments go in the temporary file.
        $resume = $command.Replace('__STATE_PATH__', $statePath.Replace("'", "''"))
        $PSNativeCommandUseErrorActionPreference = $false
        & (Join-Path -Path $PSHOME -ChildPath $engine) -NoLogo -NoProfile -OutputFormat Text -Command $resume
    } finally {
        [IO.File]::Delete($statePath)
    }
}
function ConvertTo-ProgressNumber {
    <#
    .SYNOPSIS
        Read a locale-independent number from tool output.
    #>
    [CmdletBinding()]
    [OutputType([double])]
    param (
        # The numeric field from the progress record.
        [string]$Value
    )

    $number = 0.0
    if ([double]::TryParse($Value, [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$number) -and
        -not [double]::IsNaN($number) -and -not [double]::IsInfinity($number)) {
        return $number
    }
}


function Format-ProgressSize {
    <#
    .SYNOPSIS
        Format a transfer size or byte rate in binary units.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param (
        # The non-negative byte count.
        [double]$Bytes
    )

    $value = $Bytes
    foreach ($unit in 'B', 'KiB', 'MiB', 'GiB', 'TiB') {
        if ($value -lt 1024 -or $unit -eq 'TiB') {
            return '{0:0.#} {1}' -f $value, $unit
        }
        $value /= 1024
    }
}


function Format-ProgressTime {
    <#
    .SYNOPSIS
        Format elapsed or remaining time, including durations longer than a day.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param (
        # The non-negative duration in seconds.
        [double]$Seconds
    )

    # Use total hours so a long estimate does not wrap after 24 hours.
    $time = [TimeSpan]::FromSeconds([Math]::Min($Seconds, [TimeSpan]::MaxValue.TotalSeconds - 1))
    '{0:00}:{1:00}:{2:00}' -f [Math]::Floor($time.TotalHours), $time.Minutes, $time.Seconds
}


function Get-ProgressPlaylistLabel {
    <#
    .SYNOPSIS
        Describe an item's playlist position when the downloader reports it.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param (
        # The current playlist index.
        [string]$Index,

        # The playlist size if known.
        [string]$Count,

        # The URL or identifier of the playlist emitting this event.
        [string]$Key,

        # The channel queues counted before downloading.
        [hashtable]$State
    )

    $position = 0L
    $total = 0L
    if ([long]::TryParse($Index, [ref]$position) -and $position -gt 0) {
        $hasTotal = [long]::TryParse($Count, [ref]$total)
        $section = $null
        if ($Key -and $State -and $State.ChannelSections -and
            $State.ChannelSections.TryGetValue($Key, [ref]$section) -and $section.Channel.Valid -and
            $null -ne $section.Offset -and $position -le $section.Count -and
            (-not $hasTotal -or $section.Count -eq $total)) {
            $position += $section.Offset
            $total = $section.Channel.Total
            $hasTotal = $true
        }
        if ($hasTotal -and $total -ge $position) {
            return ' | Video {0} of {1} | {2} left after this' -f $position, $total, ($total - $position)
        }
        return ' | Video {0} | total unavailable' -f $position
    }
    ''
}


function Write-CollectionTotal {
    <#
    .SYNOPSIS
        Announce the number of videos in a playlist or channel once.
    #>
    [CmdletBinding()]
    param (
        # The state used to track which collections have been announced.
        [hashtable]$State,

        # The collection's URL or identifier.
        [string]$Key,

        # The display name of the collection.
        [string]$Title,

        # The number of videos, or an empty value if unavailable.
        [string]$Count,

        # The kind of collection being processed.
        [string]$Kind = 'Playlist'
    )

    if (-not $Key -or -not $State.AnnouncedCollections.Add($Key)) {
        return
    }
    $name = ($Title -replace '[\x00-\x1f\x7f-\x9f]', ' ').Trim()
    $caption = if ($name) { "$Kind $name" } else { $Kind }
    $total = 0L
    if ([long]::TryParse($Count, [ref]$total) -and $total -ge 0) {
        $units = if ($total -eq 1) { 'video' } else { 'videos' }
        Write-UiLine -Text "$caption | $total $units" -Colour Cyan
    } else {
        Write-UiLine -Text "$caption | video count unavailable" -Colour Cyan
    }
}


function Add-ChannelQueue {
    <#
    .SYNOPSIS
        Count the videos across the playlists returned for a whole channel.
    #>
    [CmdletBinding()]
    param (
        # The state that stores each section's position in the channel.
        [hashtable]$State,

        # Flat playlist metadata from yt-dlp.
        [pscustomobject]$Inventory
    )

    if ($Inventory._type -notin @('playlist', 'multi_video') -or
        $null -eq $Inventory.entries -or -not $Inventory.webpage_url) {
        return
    }
    $tabs = @($Inventory.entries | Where-Object { $_._type -in @('playlist', 'multi_video') })
    if ($tabs.Count -and $tabs.Count -ne $Inventory.entries.Count) {
        return
    }
    $sections = if ($tabs.Count) { $tabs } else { @($Inventory) }
    $total = 0L
    $queue = [Collections.Generic.Dictionary[string, object]]::new([StringComparer]::Ordinal)
    foreach ($section in $sections) {
        $key = $section.webpage_url
        if (-not $key -or $null -eq $section.entries -or $queue.ContainsKey($key) -or
            ($section.entries | Where-Object { $_._type -in @('playlist', 'multi_video') } | Select-Object -First 1)) {
            return
        }
        $count = $section.entries.Count
        $queue.Add($key, @{ Offset = $null; Count = $count })
        $total += $count
    }
    $channel = @{ Total = $total; NextOffset = 0L; Valid = $true }
    foreach ($key in $queue.Keys) {
        $section = $queue[$key]
        $section.Channel = $channel
        # An overlapping queue may be a second alias. Native events cannot identify the parent request.
        $existing = $null
        if ($State.ChannelSections.TryGetValue($key, [ref]$existing)) {
            $existing.Channel.Valid = $false
            $channel.Valid = $false
        }
        $State.ChannelSections[$key] = $section
    }
    Write-CollectionTotal -State $State -Key ($Inventory.webpage_url + '|channel') -Title $Inventory.title -Count $total -Kind Channel
}


function Read-CollectionProgress {
    <#
    .SYNOPSIS
        Announce a playlist total and detect changes to a tab's queue.
    #>
    [CmdletBinding()]
    param (
        # The current download and collection state.
        [hashtable]$State,

        # The position, total and JSON metadata emitted by yt-dlp.
        [string]$Record,

        # Process the end-of-playlist event, including an empty or archived playlist.
        [switch]$Finished
    )

    $fields = $Record.Split([char[]]'|', 3)
    if ($fields.Count -ne 3) {
        return
    }
    try {
        $item = ConvertFrom-Json -InputObject $fields[2] -ErrorAction Stop
    } catch {
        Write-Debug -Message 'yt-dlp returned an unreadable collection record.'
        return
    }
    if ($Finished) {
        if ($fields[0] -in @('playlist', 'multi_video')) {
            return
        }
        $count = 0L
        if ([long]::TryParse($fields[1], [ref]$count) -and $count -ge 0) {
            $State.CollectionItems += $count
        }
        $key = if ($item.webpage_url) { $item.webpage_url } else { $item.id }
        $title = $item.title
    } else {
        $key = if ($item.playlist_webpage_url) { $item.playlist_webpage_url } else { $item.playlist_id }
        $title = $item.playlist_title
        # Stderr can deliver a conversion event after stdout has already started the next video.
        if ($State.Phase) {
            Write-DownloaderProgress -State $State -Id 2 -Activity 'Processing media' -Completed
            $State.Phase = $null
        }
        $State.CurrentItem = '{0}|{1}' -f $fields[0], $(if ($key) { $key } else { 'NA' })
        if ($State.ProgressLog) {
            $State.ProgressLog.Clear()
        }
    }
    if (-not $key) {
        return
    }
    $section = $null
    if ($State.ChannelSections.TryGetValue($key, [ref]$section) -and $section.Channel.Valid) {
        $total = 0L
        if (-not $Finished -and [long]::TryParse($fields[1], [ref]$total) -and $section.Count -ne $total) {
            $section.Channel.Valid = $false
        } else {
            # The real run can visit tabs in a different order. The end marker covers fully skipped tabs.
            if ($null -eq $section.Offset) {
                $section.Offset = $section.Channel.NextOffset
                $section.Channel.NextOffset += $section.Count
            }
            return
        }
    }
    Write-CollectionTotal -State $State -Key $key -Title $title -Count $fields[1]
}


function Write-DownloaderProgress {
    <#
    .SYNOPSIS
        Update a terminal progress bar or emit an occasional plain status line.
    #>
    # The console owns this output so callers can capture returned data separately.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '')]
    [CmdletBinding()]
    param (
        # The current terminal mode and plain progress records.
        [hashtable]$State,

        # The progress record for the transfer or conversion.
        [int]$Id,

        # The phase and playlist position to display.
        [string]$Activity,

        # Measured transfer or conversion details.
        [string]$Status,

        # Use -1 when the total is unknown.
        [int]$Percent = -1,

        # Clear the terminal progress record.
        [switch]$Completed
    )

    if ($ProgressPreference -in @('SilentlyContinue', 'Ignore')) {
        return
    }
    if ($State.NativeProgress -ne $false) {
        if ($Completed) {
            Write-Progress -Id $Id -Activity $Activity -Completed
        } else {
            Write-Progress -Id $Id -Activity $Activity -Status $Status -PercentComplete $Percent
        }
        return
    }
    if ($Completed) {
        return
    }

    # Redirected output is a plain log. Limit progress messages to one per
    # item or encoding phase, plus an update every 30 seconds on longer jobs.
    $now = [Diagnostics.Stopwatch]::GetTimestamp() / [Diagnostics.Stopwatch]::Frequency
    $entry = $State.ProgressLog[$Id]
    if ($null -eq $entry -or $entry.Activity -ne $Activity -or $now - $entry.Time -ge 30) {
        Write-Host -Object ('{0} | {1}' -f $Activity, $Status)
        $State.ProgressLog[$Id] = @{ Activity = $Activity; Time = $now }
    }
}


function Write-DownloadToolLine {
    <#
    .SYNOPSIS
        Render a line of yt-dlp output or update the progress bars.
    #>
    # The console owns this output so callers can capture returned data separately.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '')]
    [CmdletBinding()]
    param (
        # The line supplied by yt-dlp.
        [string]$Line,

        # The current post-processing state.
        [hashtable]$State
    )

    if ($Line.StartsWith('YTWSB_ITEM|')) {
        $State.Started++
        Read-CollectionProgress -State $State -Record $Line.Substring(11)
        return
    }
    if ($Line.StartsWith('YTWSB_END|')) {
        Read-CollectionProgress -State $State -Record $Line.Substring(10) -Finished
        return
    }
    if ($Line.StartsWith('YTWSB_DL|')) {
        $parts = $Line.Split([char[]]'|', 10)
        if ($parts.Count -lt 8) {
            return
        }
        if ($parts[1] -eq 'finished') {
            Write-DownloaderProgress -State $State -Id 1 -Activity 'Downloading' -Completed
            return
        }
        $downloaded = ConvertTo-ProgressNumber -Value $parts[2]
        $total = ConvertTo-ProgressNumber -Value $parts[3]
        $estimated = $false
        if ($total -le 0 -and $parts.Count -ge 9) {
            $total = ConvertTo-ProgressNumber -Value $parts[8]
            $estimated = $total -gt 0
        }
        $speed = ConvertTo-ProgressNumber -Value $parts[4]
        $eta = ConvertTo-ProgressNumber -Value $parts[5]
        $percent = -1
        $status = 'Waiting for download data'
        if ($null -ne $downloaded -and $downloaded -ge 0) {
            $transferred = Format-ProgressSize -Bytes $downloaded
            $status = '{0} transferred' -f $transferred
            if ($total -gt 0) {
                $percent = [int][Math]::Min(99, [Math]::Floor(100 * ($downloaded / $total)))
                $totalSize = Format-ProgressSize -Bytes $total
                if ($estimated) {
                    $totalSize = '~' + $totalSize
                }
                $status = '{0} / {1} ({2}%)' -f $transferred, $totalSize, $percent
            }
        }
        if ($speed -gt 0) {
            $status += ' | {0}/s' -f (Format-ProgressSize -Bytes $speed)
        }
        if ($null -ne $eta -and $eta -ge 0) {
            $status += ' | ETA {0}' -f (Format-ProgressTime -Seconds $eta)
        }
        $key = if ($parts.Count -ge 10) { $parts[9] }
        $label = Get-ProgressPlaylistLabel -Index $parts[6] -Count $parts[7] -Key $key -State $State
        $activity = 'Downloading' + $label
        Write-DownloaderProgress -State $State -Id 1 -Activity $activity -Status $status -Percent $percent
        return
    }
    if ($Line.StartsWith('YTWSB_PP|')) {
        $parts = $Line.Split([char[]]'|', 7)
        if ($parts.Count -lt 4) {
            return
        }
        $key = if ($parts.Count -ge 7) { $parts[6] }
        if ($key -and $State.CurrentItem -and $State.CurrentItem -cne ('{0}|{1}' -f $parts[4], $key)) {
            return
        }
        if ($parts[2] -eq 'started') {
            $State.Phase = $parts[1]
            $State.Duration = ConvertTo-ProgressNumber -Value $parts[3]
            $State.PlaylistLabel = if ($parts.Count -ge 6) {
                Get-ProgressPlaylistLabel -Index $parts[4] -Count $parts[5] -Key $key -State $State
            }
            $State.Timer = [Diagnostics.Stopwatch]::StartNew()
            $State.FileStamp = if ([IO.File]::Exists($State.ProgressFile)) {
                [IO.File]::GetLastWriteTimeUtc($State.ProgressFile).Ticks
            } else {
                0
            }
            $State.HasProgress = $false
            Write-ConversionProgress -State $State
        } elseif ($parts[2] -eq 'finished' -and $State.Phase -eq $parts[1]) {
            Write-DownloaderProgress -State $State -Id 2 -Activity 'Processing media' -Completed
            $State.Phase = $null
        }
        return
    }
    if ($Line) {
        Write-Host -Object $Line
    }
}


function Write-ConversionProgress {
    <#
    .SYNOPSIS
        Update the display using FFmpeg progress for the current item.
    #>
    [CmdletBinding()]
    param (
        # The active conversion state and progress file.
        [hashtable]$State
    )

    if (-not $State.Phase) {
        return
    }
    $encoding = $State.Phase -in @('ExtractAudio', 'VideoConvertor')
    if (-not $encoding -and $State.NativeProgress -eq $false) {
        # yt-dlp already writes concise log messages for ordinary post-processing.
        return
    }
    $activity = switch ($State.Phase) {
        'ExtractAudio' {
            'Preparing {0} audio' -f $Mode
        }
        'VideoConvertor' {
            'Encoding video ({0})' -f $VideoProfile
        }
        'Merger' { 'Merging audio and video' }
        'VideoRemuxer' { 'Changing video container' }
        'ModifyChapters' { 'Applying chapter cuts' }
        'SponsorBlock' { 'Checking SponsorBlock' }
        'Metadata' { 'Writing metadata' }
        'EmbedThumbnail' { 'Embedding thumbnail' }
        'EmbedSubtitle' { 'Embedding subtitles' }
        'MoveFiles' { 'Finalising files' }
        default { 'Processing media' }
    }
    $activity += $State.PlaylistLabel
    $percent = -1
    $status = 'Elapsed {0}' -f (Format-ProgressTime -Seconds $State.Timer.Elapsed.TotalSeconds)
    if ($encoding -and [IO.File]::Exists($State.ProgressFile)) {
        try {
            $stamp = [IO.File]::GetLastWriteTimeUtc($State.ProgressFile).Ticks
            if ($State.HasProgress -or $stamp -ne $State.FileStamp) {
                $stream = [IO.File]::Open($State.ProgressFile, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::ReadWrite)
                try {
                    if ($stream.Length -gt 8192) {
                        $null = $stream.Seek(-8192, [IO.SeekOrigin]::End)
                    }
                    $reader = New-Object IO.StreamReader($stream)
                    try {
                        $content = $reader.ReadToEnd()
                    } finally {
                        $reader.Dispose()
                    }
                } finally {
                    $stream.Dispose()
                }
                $times = [regex]::Matches($content, '(?m)^out_time_(?:us|ms)=(-?\d+)\r?$')
                if ($times.Count -and $State.Duration -gt 0) {
                    $outTime = ConvertTo-ProgressNumber -Value $times[$times.Count - 1].Groups[1].Value
                    $processed = [Math]::Max(0, $outTime / 1000000)
                    $percent = [int][Math]::Min(99, [Math]::Floor(100 * ($processed / $State.Duration)))
                    $status = '{0}% | {1}' -f $percent, $status
                    $State.HasProgress = $true
                    $speeds = [regex]::Matches($content, '(?m)^speed=\s*([\d.]+)x\s*$')
                    if ($speeds.Count) {
                        $speed = ConvertTo-ProgressNumber -Value $speeds[$speeds.Count - 1].Groups[1].Value
                        if ($speed -gt 0) {
                            $remainingSeconds = [Math]::Max(0, ($State.Duration - $processed) / $speed)
                            $status += ' | ETA {0}' -f (Format-ProgressTime -Seconds $remainingSeconds)
                        }
                    }
                }
            }
        } catch [IO.IOException] {
            # FFmpeg may reopen the progress file between playlist items.
            $errorRecord = $_
            Write-Debug -Message "Skipping a transient FFmpeg progress read. $($errorRecord.Exception.Message)"
        }
    }
    Write-DownloaderProgress -State $State -Id 2 -Activity $activity -Status $status -Percent $percent
}


function ConvertTo-NativeArgument {
    <#
    .SYNOPSIS
        Quote one argument for Windows PowerShell native interoperation.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param (
        # The argument to pass to a child process.
        [AllowEmptyString()][string]$Value
    )

    # Windows PowerShell lacks ProcessStartInfo.ArgumentList. Quote for the Windows argv parser.
    if ($Value -ne '' -and $Value -notmatch '[\s"]') {
        return $Value
    }
    $escaped = [regex]::Replace($Value, '(\\*)"', '$1$1\"')
    $escaped = [regex]::Replace($escaped, '(\\+)$', '$1$1')
    '"' + $escaped + '"'
}


function Get-ProgressArgument {
    <#
    .SYNOPSIS
        Add download and post-processing progress to the yt-dlp arguments.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param (
        # The base yt-dlp arguments.
        [string[]]$Arguments,

        # The path where FFmpeg writes progress.
        [string]$ProgressFile
    )

    $playlistFields = '%(info.playlist_autonumber,info.playlist_index)s|%(info.n_entries,info.playlist_count)s'
    $playlistKey = '%(info.playlist_webpage_url,info.playlist_id)s'
    $downloadTemplate = 'download:YTWSB_DL|%(progress.status)s|%(progress.downloaded_bytes)s|' +
    '%(progress.total_bytes)s|%(progress.speed)s|%(progress.eta)s|' +
    "$playlistFields|%(progress.total_bytes_estimate)s|$playlistKey"
    $postprocessTemplate = 'postprocess:YTWSB_PP|%(progress.postprocessor)s|%(progress.status)s|' +
    "%(info.duration)s|$playlistFields|$playlistKey"
    $itemTemplate = 'video:YTWSB_ITEM|%(playlist_autonumber,playlist_index)s|%(n_entries,playlist_count)s|' +
    '%(.{playlist_webpage_url,playlist_id,playlist_title})j'
    $endTemplate = 'playlist:YTWSB_END|%(entries.0._type)s|%(playlist_count)s|%(.{webpage_url,id,title})j'
    $outputOption = if ($VerbosePreference -eq 'Continue') { '--no-quiet' } else { '--quiet' }
    # The final playlist event is a post-download stage, so --print does not imply simulation.
    $result = @(
        '--print', $itemTemplate, '--print', $endTemplate, $outputOption,
        '--newline', '--progress', '--progress-delta', '0.25', '--encoding', 'utf-8',
        '--progress-template', $downloadTemplate,
        '--progress-template', $postprocessTemplate
    )
    $progressOptions = ' -progress "{0}" -stats_period 0.5' -f $ProgressFile.Replace('\', '/')
    $inputArguments = @($Arguments)
    $hasVideoOptions = $false
    for ($index = 0; $index -lt $inputArguments.Count - 1; $index++) {
        if ($inputArguments[$index] -eq '--') {
            break
        }
        if ($inputArguments[$index] -eq '--postprocessor-args' -and
            $inputArguments[$index + 1].StartsWith('VideoConvertor+ffmpeg_o:')) {
            $inputArguments[$index + 1] += $progressOptions
            $hasVideoOptions = $true
        }
    }
    $result += @('--postprocessor-args', ('ExtractAudio+ffmpeg_o:' + $progressOptions.TrimStart()))
    if (-not $hasVideoOptions) {
        $result += @('--postprocessor-args', ('VideoConvertor+ffmpeg_o:' + $progressOptions.TrimStart()))
    }
    $result + $inputArguments
}


function Invoke-DownloaderProcess {
    <#
    .SYNOPSIS
        Run yt-dlp while reading progress, diagnostics and the stop shortcut.
    #>
    [CmdletBinding()]
    [OutputType([int])]
    param (
        # The full path to yt-dlp.
        [string]$Executable,

        # The complete arguments for this invocation.
        [string[]]$Arguments,

        # The progress state, including whether the console can read keys.
        [hashtable]$State,

        # Read the flat channel metadata instead of download progress.
        [switch]$ReadInventory
    )

    $process = New-Object Diagnostics.Process
    $started = $false
    try {
        $info = New-Object Diagnostics.ProcessStartInfo
        $info.FileName = $Executable
        $info.UseShellExecute = $false
        $info.CreateNoWindow = $true
        $info.RedirectStandardOutput = $true
        $info.RedirectStandardError = $true
        $info.StandardOutputEncoding = [Text.UTF8Encoding]::new($false)
        $info.StandardErrorEncoding = [Text.UTF8Encoding]::new($false)
        if ($info.PSObject.Properties['ArgumentList']) {
            foreach ($argument in $Arguments) {
                $info.ArgumentList.Add($argument)
            }
        } else {
            $info.Arguments = ($Arguments | ForEach-Object { ConvertTo-NativeArgument -Value $_ }) -join ' '
        }
        $process.StartInfo = $info
        $started = $process.Start()
        $outputTask = $process.StandardOutput.ReadLineAsync()
        $errorTask = $process.StandardError.ReadLineAsync()
        $timer = [Diagnostics.Stopwatch]::StartNew()
        # FFmpeg writes encoding progress every half second.
        $pollInterval = 500
        $lastPoll = -$pollInterval
        $exitedAt = $null
        while ($outputTask -or $errorTask -or -not $process.HasExited) {
            if ($State.ConfirmStop -and [Console]::KeyAvailable) {
                $key = [Console]::ReadKey($true)
                if ($key.KeyChar -eq [char]3 -or
                    ($key.Key -eq 'C' -and ($key.Modifiers -band [ConsoleModifiers]::Control))) {
                    Write-DownloaderProgress -State $State -Id 1 -Activity 'Downloading' -Completed
                    Write-DownloaderProgress -State $State -Id 2 -Activity 'Processing media' -Completed
                    Write-UiLine -Text 'Stop YTWSB? Press Y to stop or N to continue.' -Colour Yellow
                    do {
                        $answer = [Console]::ReadKey($true).Key
                    } until ($answer -in @('Y', 'N', 'Enter'))
                    if ($answer -eq 'Y') {
                        return 130
                    }
                    Write-UiLine -Text 'Continuing.' -Colour Cyan
                }
            }
            while ($outputTask -and $outputTask.IsCompleted) {
                $line = $outputTask.GetAwaiter().GetResult()
                if ($null -eq $line) {
                    $outputTask = $null
                } else {
                    if ($ReadInventory) {
                        if ($line.StartsWith('{')) {
                            try {
                                $State.Inventory = ConvertFrom-Json -InputObject $line -ErrorAction Stop
                            } catch {
                                Write-Debug -Message 'yt-dlp returned unreadable channel metadata.'
                            }
                        }
                    } elseif ($line.StartsWith('YTWSB_SAVED|')) {
                        try {
                            $record = ConvertFrom-Json -InputObject $line.Substring(12) -ErrorAction Stop
                            Save-DownloadFile -Record $record -State $State
                        } catch {
                            $State.Rejected++
                            Write-Warning -Message "Could not finish this download. $($_.Exception.Message)"
                        }
                    } else {
                        Write-DownloadToolLine -Line $line -State $State
                    }
                    $outputTask = $process.StandardOutput.ReadLineAsync()
                }
            }
            while ($errorTask -and $errorTask.IsCompleted) {
                $line = $errorTask.GetAwaiter().GetResult()
                if ($null -eq $line) {
                    $errorTask = $null
                } else {
                    if ($ReadInventory) {
                        Write-Verbose -Message $line
                    } else {
                        Write-DownloadToolLine -Line $line -State $State
                    }
                    $errorTask = $process.StandardError.ReadLineAsync()
                }
            }
            if (-not $ReadInventory -and $timer.ElapsedMilliseconds - $lastPoll -ge $pollInterval) {
                Write-ConversionProgress -State $State
                $lastPoll = $timer.ElapsedMilliseconds
            }
            if ($process.HasExited) {
                # A detached wrapper child may keep a pipe open after the downloader exits.
                if ($null -eq $exitedAt) {
                    $exitedAt = $timer.ElapsedMilliseconds
                } elseif ($timer.ElapsedMilliseconds - $exitedAt -ge 2000) {
                    Write-Verbose -Message 'yt-dlp exited with a pipe still open.'
                    break
                }
            }
            if ($outputTask -or $errorTask -or -not $process.HasExited) {
                Start-Sleep -Milliseconds 75
            }
        }
        $process.WaitForExit()
        return $process.ExitCode
    } finally {
        try {
            if ($started -and -not $process.HasExited) {
                # Stop only the process started by this invocation and its FFmpeg children.
                if ($process.PSObject.Methods['Kill'].OverloadDefinitions -match 'bool') {
                    $process.Kill($true)
                } else {
                    $stopInfo = New-Object Diagnostics.ProcessStartInfo
                    $stopInfo.FileName = Join-Path -Path ([Environment]::GetFolderPath('System')) -ChildPath 'taskkill.exe'
                    $stopInfo.Arguments = '/PID {0} /T /F' -f $process.Id
                    $stopInfo.UseShellExecute = $false
                    $stopInfo.CreateNoWindow = $true
                    $stopper = [Diagnostics.Process]::Start($stopInfo)
                    try {
                        $stopper.WaitForExit()
                    } finally {
                        $stopper.Dispose()
                    }
                }
                $process.WaitForExit()
            }
        } finally {
            $process.Dispose()
        }
    }
}


function Write-DownloadLog {
    <#
    .SYNOPSIS
        Record only application-defined events and counts, without host or command details.
    #>
    [CmdletBinding()]
    param (
        [string]$Message
    )

    if ($summaryLog) {
        $line = '{0:u}  {1}' -f [datetime]::UtcNow, $Message
        try {
            [IO.File]::AppendAllText($summaryLog, $line + [Environment]::NewLine, [Text.UTF8Encoding]::new($false))
        } catch {
            Write-Warning -Message 'Could not write the session log. Check the log folder and permissions.'
        }
    }
}


function Assert-DownloadTextPath {
    <#
    .SYNOPSIS
        Keep logs and download archives separate from inputs and media.
    #>
    [CmdletBinding()]
    param (
        [Parameter(Mandatory)]
        [string]$Path,
        [string[]]$Reserved
    )

    if ($Path -in $Reserved -or [IO.Directory]::Exists($Path) -or
        $Path -match '\.(mp[34]|m4[av]|mkv|webm|ogg|opus|aac|flac|wav|mov|avi|exe|ps1|cmd|bat|dll|jpg|jpeg|png|webp|avif|srt|vtt|info\.json)[. ]*$') {
        throw "Choose a separate text file for each archive and log. Cannot use '$Path'."
    }
    if ([IO.File]::Exists($Path)) {
        if ([IO.File]::GetAttributes($Path) -band [IO.FileAttributes]::ReparsePoint) {
            throw "Choose a regular text file instead of a link for '$Path'."
        }
        $stream = [IO.File]::OpenRead($Path)
        try {
            $buffer = [byte[]]::new(4096)
            $count = $stream.Read($buffer, 0, $buffer.Length)
            $decoder = [Text.UTF8Encoding]::new($false, $true).GetDecoder()
            $null = $decoder.GetCharCount($buffer, 0, $count, $stream.Position -eq $stream.Length)
            if ([Array]::IndexOf($buffer, [byte]0, 0, $count) -ge 0) {
                throw "Expected a UTF-8 text file for '$Path'."
            }
        } catch [Text.DecoderFallbackException] {
            throw "Expected a UTF-8 text file for '$Path'."
        } finally {
            $stream.Dispose()
        }
    }
}


function Assert-DownloadFile {
    <#
    .SYNOPSIS
        Verify streams and output format before publishing or recording a download.
    #>
    [CmdletBinding()]
    param (
        [string]$Path
    )

    $fields = 'stream=codec_type,codec_name,width,height,nb_read_packets:stream_disposition=attached_pic:format=format_name'
    try {
        $data = & $ffprobe -v error -count_packets -show_entries $fields -of json $Path 2>&1
    } catch {
        # Windows PowerShell can throw on the first line of native stderr.
        throw "FFprobe could not read the downloaded file. $($_.Exception.Message)"
    }
    if ($LASTEXITCODE -ne 0 -or ($data | Where-Object { $_ -is [Management.Automation.ErrorRecord] })) {
        throw 'FFprobe could not read the downloaded file.'
    }
    $info = ConvertFrom-Json -InputObject ($data -join [Environment]::NewLine) -ErrorAction Stop
    $video = @($info.streams | Where-Object { $_.codec_type -eq 'video' -and -not $_.disposition.attached_pic })
    $audio = @($info.streams | Where-Object { $_.codec_type -eq 'audio' -and $_.codec_name })
    $extension = [IO.Path]::GetExtension($Path)
    if ($Mode -ne 'VideoOnly' -and (-not $audio.Count -or [long]$audio[0].nb_read_packets -lt 1)) {
        throw 'The file has no readable audio track.'
    }
    if ($Mode -in @('MP3', 'Opus', 'BestAudio')) {
        $container = $info.format.format_name -split ','
        if ($video.Count -or ($Mode -eq 'MP3' -and 'mp3' -notin $container) -or
            ($Mode -eq 'Opus' -and 'ogg' -notin $container) -or ($Mode -ne 'BestAudio' -and
                ($audio[0].codec_name -ne $Mode -or $extension -ne ".$Mode"))) {
            throw 'The file does not match the requested audio format.'
        }
        return
    }
    $container = if ($VideoFormat -eq 'MP4') { 'mp4' } else { 'matroska' }
    if ($extension -ne ".$VideoFormat" -or $container -notin ($info.format.format_name -split ',') -or
        -not $video.Count -or -not $video[0].codec_name -or [long]$video[0].nb_read_packets -lt 1 -or
        $video[0].width -lt 1 -or $video[0].height -lt 1 -or
        ($Mode -eq 'VideoOnly' -and $audio.Count) -or
        ($VideoProfile -eq 'HEVC' -and $video[0].codec_name -ne 'hevc') -or
        ($VideoProfile -eq 'VP9AAC' -and $video[0].codec_name -ne 'vp9') -or
        ($VideoProfile -ne 'Best' -and $Mode -ne 'VideoOnly' -and $audio[0].codec_name -ne 'aac')) {
        throw 'The file does not match the requested video and audio settings.'
    }
}


function Export-OpusCover {
    <#
    .SYNOPSIS
        Keep Opus artwork in a Vorbis comment when remuxing with FFmpeg.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param (
        [string]$Path,
        [string]$TemporaryPath
    )

    $json = & $ffprobe -v error -select_streams v:0 -show_entries stream=codec_name,width,height -of json $Path
    if ($LASTEXITCODE -ne 0) {
        throw 'Cannot inspect the Opus cover.'
    }
    $picture = (ConvertFrom-Json -InputObject ($json -join [Environment]::NewLine)).streams | Select-Object -First 1
    if (-not $picture) {
        return
    }
    $mime = switch ($picture.codec_name) {
        'mjpeg' { 'image/jpeg' }
        'png' { 'image/png' }
        'webp' { 'image/webp' }
        default { throw 'Unsupported embedded Opus cover format.' }
    }
    $image = "$TemporaryPath.image"
    $null = Invoke-CheckedTool -Executable $ffmpeg -Arguments @(
        '-nostdin', '-n', '-v', 'error', '-i', $Path, '-map', '0:v:0', '-frames:v', '1', '-c:v', 'copy', '-f', 'image2pipe', $image
    )
    $data = [IO.File]::ReadAllBytes($image)
    $block = [IO.MemoryStream]::new()
    try {
        # FLAC picture fields use network byte order. Type 3 is the front cover.
        $fields = @(3, $mime.Length, 0, $picture.width, $picture.height, 24, 0, $data.Length)
        for ($i = 0; $i -lt $fields.Count; $i++) {
            $bytes = [BitConverter]::GetBytes([Net.IPAddress]::HostToNetworkOrder([int]$fields[$i]))
            $block.Write($bytes, 0, $bytes.Length)
            if ($i -eq 1) {
                $block.Write([Text.Encoding]::ASCII.GetBytes($mime), 0, $mime.Length)
            }
        }
        $block.Write($data, 0, $data.Length)
        $encoded = [Convert]::ToBase64String($block.ToArray()).Replace('=', '\=')
    } finally {
        $block.Dispose()
    }
    $tags = "$TemporaryPath.ffmeta"
    [IO.File]::WriteAllLines($tags, [string[]]@(';FFMETADATA1', "METADATA_BLOCK_PICTURE=$encoded"), [Text.UTF8Encoding]::new($false))
    return $tags
}


function Repair-SponsorBlockTiming {
    <#
    .SYNOPSIS
        Correct timestamp overlaps and a fractional tail on edited, staged media.
    #>
    [CmdletBinding()]
    param (
        [string]$Path,
        [psobject]$Record
    )

    $cuts = @($Record.sponsorblock_chapters | Where-Object { $_.type -eq 'skip' })
    if (-not $cuts.Count) {
        return
    }
    $original = ConvertTo-ProgressNumber -Value $Record.ytwsb_duration
    $target = [double]$Record.duration
    # yt-dlp normalises segments at the end to YouTube's whole-second
    # duration. Only a cut reaching that edge permits trimming a residual tail.
    $atEnd = $original -gt 0 -and $target -gt 0 -and $target -lt $original -and
        ($cuts | Where-Object { [Math]::Abs([double]$_.end_time - $original) -lt 0.001 })
    $opus = [IO.Path]::GetExtension($Path) -eq '.opus'
    $recut = $opus -and $Mode -eq 'BestAudio'
    $trim = $false
    if ($atEnd) {
        $seconds = & $ffprobe -v error -show_entries format=duration -of default=nw=1:nk=1 $Path
        $length = ConvertTo-ProgressNumber -Value $seconds
        if ($LASTEXITCODE -ne 0 -or $length -le 0) {
            throw 'Cannot verify the SponsorBlock end time.'
        }
        $trim = $recut -or $length -gt ($target + 0.04)
    }
    $result = $Path
    if ($trim -or $recut) {
        $culture = [Globalization.CultureInfo]::InvariantCulture
        $fixed = [IO.Path]::Combine([IO.Path]::GetDirectoryName($Path), ([Guid]::NewGuid().ToString('N') + [IO.Path]::GetExtension($Path)))
        $options = @('-nostdin', '-y', '-v', 'error')
        if ($recut) {
            # The best format varies by upload. Recut from the staged source
            # when it is Opus so overlapping Ogg timestamps cannot lose audio.
            $originalPath = [IO.Path]::ChangeExtension($Path, 'uncut.opus')
            if (-not [IO.File]::Exists($originalPath) -or
                ([IO.File]::GetAttributes($originalPath) -band [IO.FileAttributes]::ReparsePoint)) {
                throw 'Missing original for Opus cuts.'
            }
            $ranges = foreach ($cut in $cuts) {
                $start = ConvertTo-ProgressNumber -Value $cut.start_time
                $end = ConvertTo-ProgressNumber -Value $cut.end_time
                if ($null -eq $start -or $start -lt 0 -or $end -le $start) {
                    throw 'Invalid SponsorBlock interval.'
                }
                'between(t\,{0}\,{1})' -f $start.ToString('F6', $culture), $end.ToString('F6', $culture)
            }
            $filter = "aselect=not($($ranges -join '+')),asetpts=N/SR/TB"
            $options += @('-i', $originalPath, '-i', $Path)
            $sourceIndex = 1
        } else {
            $options += @('-i', $Path)
            $sourceIndex = 0
        }
        $cover = if ($opus -and $Thumbnails) {
            Export-OpusCover -Path $Path -TemporaryPath $fixed
        }
        if ($cover) {
            $options += @('-f', 'ffmetadata', '-i', $cover)
        }
        if ($opus) {
            $options += @('-map', '0:a:0', '-map_metadata:s:a:0', "$sourceIndex`:s:a:0", '-map_chapters', "$sourceIndex")
            if ($cover) {
                $options += @('-map_metadata:s:a:0', "$($sourceIndex + 1):g")
            }
        } else {
            $options += @('-map', '0')
        }
        if ($recut) {
            $options += @('-c:a', 'libopus', '-b:a', '160k', '-af', $filter)
        } else {
            $options += @('-c', 'copy')
        }
        $advance = if ($recut) { 0.0 } else { 0.02 }
        for ($attempt = 0; $attempt -lt 2; $attempt++) {
            $outputOptions = @()
            if ($trim) {
                $outputOptions += @('-t', ([Math]::Max(0.001, $target - $advance)).ToString('0.######', $culture))
            }
            $null = Invoke-CheckedTool -Executable $ffmpeg -Arguments ($options + $outputOptions + $fixed)
            if ($trim) {
                $seconds = & $ffprobe -v error -show_entries format=duration -of default=nw=1:nk=1 $fixed
                $length = ConvertTo-ProgressNumber -Value $seconds
                if ($LASTEXITCODE -ne 0 -or $length -le 0) {
                    throw 'Cannot verify the edited media duration.'
                }
                $drift = $length - $target
                # Low frame rates and reordered video can move the last packet.
                if ($attempt -eq 0 -and -not $opus -and $drift -gt 0.1) {
                    $advance = [Math]::Min(0.1, $drift)
                    continue
                }
                if ([Math]::Abs($drift) -gt 0.1) {
                    throw 'The edited media did not finish at the requested SponsorBlock boundary.'
                }
            }
            break
        }
        if ($cover) {
            $art = & $ffprobe -v error -select_streams v:0 -show_entries stream=codec_name -of csv=p=0 $fixed
            if ($LASTEXITCODE -ne 0 -or -not $art) {
                throw 'The edited Opus file lost its cover.'
            }
        }
        $result = $fixed
    }
    if ($opus) {
        # Windows PowerShell presents native stderr as error records.
        $ErrorActionPreference = 'Continue'
        $PSNativeCommandUseErrorActionPreference = $false
        $check = @('-nostdin', '-v', 'error', '-copyts', '-i', $result, '-map', '0:a:0', '-c', 'copy', '-f', 'null', '-')
        $problems = & $ffmpeg @check 2>&1
        if ($LASTEXITCODE -ne 0 -or $problems) {
            throw 'The edited Opus timestamps are invalid.'
        }
    }
    if ($result -ne $Path) {
        # Both files belong to this item's validated disposable staging folder.
        [IO.File]::Delete($Path)
        [IO.File]::Move($result, $Path)
    }
}


function Save-DownloadFile {
    <#
    .SYNOPSIS
        Publish a verified item and its sidecars without changing existing files.
    #>
    [CmdletBinding()]
    param (
        [psobject]$Record,
        [hashtable]$State
    )

    if ([string]::IsNullOrWhiteSpace($Record.id) -or $Record.id -match '[\r\n]' -or
        [string]::IsNullOrWhiteSpace($Record.extractor_key) -or $Record.extractor_key -match '\s') {
        throw 'Missing or invalid download identity.'
    }
    # A failed preprocessing request still produces an after_move event in yt-dlp.
    # A successful request with no matching segments has an empty chapters array.
    if ($State.RequireSponsorBlock -and $Record.extractor_key -eq 'Youtube' -and
        $null -eq $Record.sponsorblock_chapters) {
        throw 'SponsorBlock could not be verified. Retry this item later.'
    }
    $file = [IO.FileInfo]::new($Record.filepath)
    $prefix = $State.Stage + [IO.Path]::DirectorySeparatorChar
    if (-not $file.Exists -or -not $file.FullName.StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase) -or
        ($file.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
        throw 'The reported file is missing or outside the temporary download folder.'
    }
    $parts = $file.DirectoryName.Substring($prefix.Length).Split([IO.Path]::DirectorySeparatorChar)
    if ($parts.Count -lt 3 -or $parts[0] -notmatch '^\d+$') {
        throw 'Unexpected download folder structure.'
    }
    $source = $State.Stage
    $destination = $OutputPath
    for ($index = 0; $index -lt $parts.Count; $index++) {
        $source = [IO.Path]::Combine($source, $parts[$index])
        if ([IO.File]::GetAttributes($source) -band [IO.FileAttributes]::ReparsePoint) {
            throw 'Refusing a redirected staging directory.'
        }
        if ($index -gt 0) {
            $destination = [IO.Path]::Combine($destination, $parts[$index])
            if ([IO.Directory]::Exists($destination) -and
                ([IO.File]::GetAttributes($destination) -band [IO.FileAttributes]::ReparsePoint)) {
                throw 'A download subfolder redirects to another location.'
            }
        }
    }
    if ($State.RemoveSponsorBlock) {
        Repair-SponsorBlockTiming -Path $file.FullName -Record $Record
    }
    Assert-DownloadFile -Path $file.FullName
    $null = [IO.Directory]::CreateDirectory($destination)
    $stem = [IO.Path]::GetFileNameWithoutExtension($file.Name)
    $files = @($file) + @($file.Directory.GetFiles() | Where-Object {
            $_.Name -ne $file.Name -and $_.Name.StartsWith("$stem.", [StringComparison]::OrdinalIgnoreCase) -and
            $_.Name -match '\.(?:info\.json|srt|vtt|ass|ttml|srv[123]|json3|jpg|jpeg|png|webp|avif)$' -and
            -not ($_.Attributes -band [IO.FileAttributes]::ReparsePoint)
        })
    $variant = if ($Mode -eq 'VideoOnly') { "$stem [silent]" } else { $stem }
    $number = 1
    do {
        $name = if ($number -eq 1) { $variant } else { "$variant ($number)" }
        $targets = @($files | ForEach-Object { [IO.Path]::Combine($destination, $name + $_.Name.Substring($stem.Length)) })
        $number++
    } while ($targets | Where-Object { [IO.File]::Exists($_) -or [IO.Directory]::Exists($_) })
    # Publish sidecars first so a failed move cannot leave an unrecorded media file.
    for ($index = $files.Count - 1; $index -ge 0; $index--) {
        [IO.File]::Move($files[$index].FullName, $targets[$index])
    }
    $State.Saved++
    if ($State.ArchiveStream) {
        $archiveId = $Record.extractor_key.ToLowerInvariant() + ' ' + $Record.id
        $line = $State.ArchiveSeparator + $archiveId + [Environment]::NewLine
        try {
            $bytes = [Text.Encoding]::UTF8.GetBytes($line)
            $State.ArchiveStream.Write($bytes, 0, $bytes.Length)
            $State.ArchiveStream.Flush($true)
            $State.ArchiveSeparator = ''
        } catch {
            $State.ArchiveErrors++
            $State.ArchiveSeparator = [Environment]::NewLine
            Write-Warning -Message "File saved, but the archive could not be updated for '$archiveId'. Check the archive before retrying. $($_.Exception.Message)"
        }
    }
}


function Invoke-DownloadTool {
    <#
    .SYNOPSIS
        Run yt-dlp and handle its output, progress and exit status.
    #>
    [CmdletBinding()]
    [OutputType([int])]
    param (
        # The full path to yt-dlp.
        [string]$Executable,

        # The yt-dlp argument list.
        [string[]]$Arguments,

        # Whole channels whose video totals need to include all tabs.
        [string[]]$ChannelUrls
    )

    # Preserve script-based tool wrappers; executable downloads use asynchronous output for live conversion progress.
    if ([IO.Path]::GetExtension($Executable) -ne '.exe') {
        return Invoke-CheckedTool -Executable $Executable -Arguments $Arguments
    }
    $windowWidth = 0
    if (-not $env:NO_COLOR -and $env:TERM -ne 'dumb' -and -not [Console]::IsOutputRedirected) {
        try {
            $windowWidth = $Host.UI.RawUI.WindowSize.Width
        } catch {
            Write-Debug -Message 'Terminal progress is unavailable. Using plain progress messages.'
        }
    }
    $nativeProgress = $windowWidth -gt 0
    $tempDirectory = Join-Path -Path ([IO.Path]::GetTempPath()) -ChildPath ('ytwsb-progress-' + [Guid]::NewGuid().ToString('N'))
    $null = [IO.Directory]::CreateDirectory($tempDirectory)
    $progressFile = Join-Path -Path $tempDirectory -ChildPath 'ffmpeg.progress'
    $archiveCopy = [IO.Path]::Combine($tempDirectory, 'archive.txt')
    $state = @{
        ProgressFile = $progressFile
        Stage = $null
        RemoveSponsorBlock = '--sponsorblock-remove' -in $Arguments
        RequireSponsorBlock = '--sponsorblock-remove' -in $Arguments -or '--sponsorblock-mark' -in $Arguments
        Started = 0
        CollectionItems = 0L
        Saved = 0
        Rejected = 0
        ArchiveSeparator = ''
        ArchiveStream = $null
        ArchiveErrors = 0
        Phase = $null
        PlaylistLabel = ''
        CurrentItem = ''
        HasProgress = $false
        NativeProgress = $nativeProgress
        ProgressLog = @{}
        ChannelSections = [Collections.Generic.Dictionary[string, object]]::new([StringComparer]::Ordinal)
        AnnouncedCollections = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
        Inventory = $null
        ConfirmStop = $false
    }
    $previousStyle = $null
    $previousView = $null
    $previousColours = $null
    $previousControlMode = $null
    try {
        if ($Host.Name -eq 'ConsoleHost' -and -not [Console]::IsInputRedirected) {
            try {
                $previousControlMode = [Console]::TreatControlCAsInput
                [Console]::TreatControlCAsInput = $true
                $state.ConfirmStop = $true
            } catch [IO.IOException], [InvalidOperationException] {
                Write-Debug -Message 'This console does not support a stop confirmation.'
            }
        }
        if ($nativeProgress -and $ProgressPreference -notin @('SilentlyContinue', 'Ignore')) {
            if ($PSVersionTable.PSVersion -ge [version]'7.2') {
                $previousStyle = $PSStyle.Progress.Style
                $PSStyle.Progress.Style = $PSStyle.Foreground.Cyan
                if ($windowWidth -lt 120) {
                    # The single-line view truncates transfer details in narrow terminals.
                    $previousView = $PSStyle.Progress.View
                    $PSStyle.Progress.View = 'Classic'
                }
            }
            if ($Host.Name -eq 'ConsoleHost') {
                $previousColours = @($Host.PrivateData.ProgressForegroundColor, $Host.PrivateData.ProgressBackgroundColor)
                $Host.PrivateData.ProgressForegroundColor = [ConsoleColor]::Cyan
                $Host.PrivateData.ProgressBackgroundColor = [ConsoleColor]::Black
            }
        }
        if ($ChannelUrls.Count) {
            Write-UiLine -Text 'Counting channel videos...' -Colour Cyan
        }
        foreach ($url in $ChannelUrls) {
            $state.Inventory = $null
            $inspect = @('--ignore-config', '--quiet', '--simulate', '--flat-playlist', '--no-lazy-playlist', '--no-exec',
                '--no-download-archive', '--no-match-filters', '--no-break-match-filters', '--no-batch-file',
                '--no-progress', '--dump-single-json', '--encoding', 'utf-8', '--', $url)
            $code = Invoke-DownloaderProcess -Executable $Executable -Arguments $inspect -State $state -ReadInventory
            if ($code -eq 130) {
                $global:LASTEXITCODE = $code
                return $code
            }
            if ($code -eq 0 -and $state.Inventory) {
                Add-ChannelQueue -State $state -Inventory $state.Inventory
            }
        }
        $state.Inventory = $null
        $nativeArguments = @(Get-ProgressArgument -Arguments $Arguments -ProgressFile $progressFile)
        $pathsIndex = [Array]::IndexOf($nativeArguments, '--paths')
        $templateIndex = [Array]::IndexOf($nativeArguments, '--output')
        if ($pathsIndex -ge 0 -and $templateIndex -ge 0) {
            if (-not [IO.Directory]::Exists($OutputPath)) {
                throw 'The download folder is unavailable. Reconnect the drive or choose a new folder.'
            }
            $stageName = '.ytwsb-' + [Guid]::NewGuid().ToString('N')
            $stagePath = [IO.Path]::Combine($OutputPath, $stageName)
            if ([IO.Directory]::Exists($stagePath)) {
                throw 'The temporary download folder already exists.'
            }
            $state.Stage = [IO.Directory]::CreateDirectory($stagePath).FullName
            $nativeArguments[$pathsIndex + 1] = ConvertTo-YtDlpPath -Path $state.Stage
            $nativeArguments[$templateIndex + 1] = '%(autonumber)05d/' + $nativeArguments[$templateIndex + 1]
            $archiveIndex = [Array]::IndexOf($nativeArguments, '--download-archive')
            if ($archiveIndex -ge 0) {
                # yt-dlp may record an ID even when post-processing fails. Give it a disposable copy.
                # Reserve write access before publishing anything, and keep the copy off shared drives.
                $stream = [IO.File]::Open($DownloadArchive, 'OpenOrCreate', 'ReadWrite', 'Read')
                $state.ArchiveStream = $stream
                $copy = [IO.File]::Open($archiveCopy, 'CreateNew', 'Write', 'None')
                try {
                    # yt-dlp treats the UTF-8 BOM as part of the first archive ID.
                    # Omit it only in the temporary copy read by the downloader.
                    if ($stream.Length -lt 3 -or $stream.ReadByte() -ne 0xEF -or
                        $stream.ReadByte() -ne 0xBB -or $stream.ReadByte() -ne 0xBF) {
                        $stream.Position = 0
                    }
                    $stream.CopyTo($copy)
                } finally {
                    $copy.Dispose()
                }
                if ($stream.Length -gt 0) {
                    $stream.Position = $stream.Length - 1
                    if ($stream.ReadByte() -ne 10) {
                        $state.ArchiveSeparator = [Environment]::NewLine
                    }
                }
                $nativeArguments[$archiveIndex + 1] = ConvertTo-YtDlpPath -Path $archiveCopy
            }
            $saved = 'after_move:YTWSB_SAVED|%(.{id,filepath,extractor_key,sponsorblock_chapters,ytwsb_duration,duration})j'
            $nativeArguments = @('--print', $saved) + $nativeArguments
        }
        $exitCode = Invoke-DownloaderProcess -Executable $Executable -Arguments $nativeArguments -State $state
        $expected = if ($DownloadType -eq 'Single') { $downloadUrls.Count } else { $state.CollectionItems }
        $attempted = $state.Started
        if ($DownloadType -eq 'Single' -and -not $DownloadArchive -and $exitCode -eq 0) {
            # A successful process alone is insufficient evidence of a saved single video.
            $attempted = [Math]::Max([int]$attempted, [int]$expected)
        }
        $unfinished = [Math]::Max(0, [int]($attempted - $state.Saved - $state.Rejected))
        if ($exitCode -eq 0 -and ($state.Rejected -or $unfinished -or $state.ArchiveErrors)) {
            $exitCode = 1
        }
        $global:LASTEXITCODE = $exitCode
        $result = "Saved $($state.Saved)"
        if ($state.ArchiveErrors) {
            $result += ", archive errors $($state.ArchiveErrors)"
        }
        if ($state.Rejected) {
            $result += ", rejected $($state.Rejected)"
        }
        if ($unfinished) {
            $result += ", unfinished $unfinished"
        }
        if ($exitCode -eq 0 -and $expected -gt $state.Started) {
            $result += ", skipped $($expected - $state.Started)"
        }
        Write-DownloadLog -Message "$result, exit code $exitCode"
        if ($exitCode -ne 0) {
            Write-UiLine -Text $result -Colour Yellow
        } elseif ($state.Saved -gt 0) {
            Write-UiLine -Text "$result. Download folder  $OutputPath" -Colour Green
        } else {
            $reason = if ($expected -gt 0) { "Skipped $expected." } else { 'Check for archived or unavailable items.' }
            Write-UiLine -Text "No new files saved. $reason" -Colour Yellow
        }
        if ($exitCode -notin @(0, 130)) {
            throw "Download or verification failed (exit code '$exitCode'). Check the output above."
        }
        return $exitCode
    } finally {
        try {
            if ($state.ConfirmStop) {
                [Console]::TreatControlCAsInput = $previousControlMode
            }
            if ($ProgressPreference -ne 'Stop') {
                Write-DownloaderProgress -State $state -Id 1 -Activity 'Downloading' -Completed
                Write-DownloaderProgress -State $state -Id 2 -Activity 'Processing media' -Completed
            }
        } finally {
            try {
                if ($null -ne $previousStyle) {
                    $PSStyle.Progress.Style = $previousStyle
                }
                if ($null -ne $previousView) {
                    $PSStyle.Progress.View = $previousView
                }
                if ($previousColours) {
                    $Host.PrivateData.ProgressForegroundColor = $previousColours[0]
                    $Host.PrivateData.ProgressBackgroundColor = $previousColours[1]
                }
            } finally {
                try {
                    if ($state.ArchiveStream) {
                        $state.ArchiveStream.Dispose()
                    }
                } catch [IO.IOException] {
                    Write-Warning -Message "Could not close the download archive. $($_.Exception.Message)"
                }
                try {
                    if ($state.Stage) {
                        $stage = [IO.DirectoryInfo]::new($state.Stage)
                        $root = [IO.DirectoryInfo]::new($OutputPath).FullName.TrimEnd('\')
                        if ($stage.Exists -and $stage.Parent.FullName.TrimEnd('\') -eq $root -and
                            $stage.Name -ceq $stageName -and $stage.Name -cmatch '^\.ytwsb-[0-9a-f]{32}$' -and
                            -not ($stage.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
                            $stage.Delete($true)
                        }
                    }
                } catch [IO.IOException], [UnauthorizedAccessException] {
                    Write-Warning -Message "Could not remove the staging folder. $($_.Exception.Message)"
                }
                try {
                    [IO.File]::Delete($archiveCopy)
                    [IO.File]::Delete($progressFile)
                    [IO.Directory]::Delete($tempDirectory, $false)
                } catch [IO.IOException], [UnauthorizedAccessException] {
                    Write-Warning -Message "Could not remove temporary download data. $($_.Exception.Message)"
                }
            }
        }
    }
}


function Get-DownloadUrl {
    <#
    .SYNOPSIS
        Resolve inputs from the command line and a batch file, keeping their first-seen order.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param (
        # Explicitly supplied URLs, handles or IDs.
        [string[]]$Values,

        # The separately supplied YouTube playlist URL or ID.
        [string]$Playlist,

        # The resolved path to the optional input file.
        [string]$File,

        # The requested download scope.
        [string]$Type = 'Auto'
    )

    $seen = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    @(
        foreach ($value in $Values) {
            if (-not [string]::IsNullOrWhiteSpace($value)) {
                Resolve-DownloadUrl -Value $value -Type $Type
            }
        }
        if ($Playlist) {
            Resolve-DownloadUrl -Value $Playlist -Type Playlist -YouTubePlaylist
        }
        if ($File) {
            $path = $File
            if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
                throw "URL file not found: $path"
            }
            # Decode before emitting entries so an ANSI fallback never repeats part of a batch.
            try {
                $lines = [IO.File]::ReadAllLines($path, [Text.UTF8Encoding]::new($false, $true))
            } catch [Text.DecoderFallbackException] {
                $lines = [IO.File]::ReadAllLines($path, [Text.Encoding]::GetEncoding(0))
            }
            $lineNumber = 0
            foreach ($line in $lines) {
                $lineNumber++
                $entry = $line.Trim()
                if (-not $entry -or $entry.StartsWith('#')) {
                    continue
                }
                try {
                    $links = [regex]::Matches($entry, '(?i)https?://[^\s"<>]+')
                    if ($links.Count) {
                        foreach ($link in $links) {
                            $url = $link.Value
                            if ($link.Index -gt 0) {
                                # Remove prose delimiters around a link whilst preserving parentheses inside it.
                                switch ($entry[$link.Index - 1]) {
                                    '(' { $url = $url -replace '\)[.,;:!?]*$', '' }
                                    '[' { $url = $url -replace '\][.,;:!?]*$', '' }
                                }
                            }
                            try {
                                Resolve-DownloadUrl -Value $url -Type $Type
                            } catch {
                                # Prose can put punctuation after a link. Keep any URL that already validated.
                                $trimmed = $url.TrimEnd([char[]]'.,;:!?')
                                if ($trimmed -ceq $url) {
                                    throw
                                }
                                Resolve-DownloadUrl -Value $trimmed -Type $Type
                            }
                        }
                    } else {
                        Resolve-DownloadUrl -Value $entry -Type $Type
                    }
                } catch {
                    throw "Invalid input on line $lineNumber of '$path'. $($_.Exception.Message)"
                }
            }
        }
    ) | Where-Object { $seen.Add($_) }
}


function ConvertTo-YtDlpPath {
    <#
    .SYNOPSIS
        Preserve a resolved Windows path passed to a yt-dlp option that expands variables.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param (
        # The literal filesystem path.
        [string]$Path
    )

    # Python expands % and $ on Windows except inside single-quoted portions of the path.
    [regex]::Replace($Path, "'[^']*(?:'|$)|[%$]", {
            param ($match)
            if ($match.Value -in @('%', '$')) {
                return $match.Value + $match.Value
            }
            $match.Value
        })
}


function Get-DownloadArgument {
    <#
    .SYNOPSIS
        Build yt-dlp arguments for the selected media and download scope.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param (
        # The validated download URLs.
        [string[]]$Urls,

        # The UTF-8 file containing the validated URLs when a batch is too long for native arguments.
        [string]$BatchFile,

        # The full path to FFmpeg.
        [string]$FFmpegPath,

        # The yt-dlp JavaScript runtime name and path.
        [string]$Runtime
    )

    $playlistOption = if ($DownloadType -eq 'Single') {
        '--no-playlist'
    } else {
        '--yes-playlist'
    }
    $arguments = @('--ignore-config', '--no-simulate', '--abort-on-unavailable-fragments', '--no-overwrites',
        $playlistOption, '--windows-filenames', '--ffmpeg-location', (ConvertTo-YtDlpPath -Path $FFmpegPath),
        '--js-runtimes', $Runtime)
    if ($DownloadType -ne 'Single') {
        # In Auto, allow direct video requests while filtering individual playlist entries.
        $complete = 'live_status !=? is_live & live_status !=? is_upcoming & live_status !=? post_live'
        $arguments += @('--match-filters', $complete)
        if ($DownloadType -eq 'Auto') {
            $arguments += @('--match-filters', '!playlist_id')
        }
    }
    if ($Mode -in @('MP3', 'Opus', 'BestAudio')) {
        $format = 'bestaudio/best'
        $codec = 'best'
        $quality = '0'
        if ($Mode -eq 'MP3') {
            $codec = 'mp3'
        } elseif ($Mode -eq 'Opus') {
            $codec = 'opus'
            $quality = '160K'
            $format = 'bestaudio[acodec=opus]/bestaudio/best'
        }
        $arguments += @('--extract-audio', '--audio-format', $codec, '--audio-quality', $quality)
    } else {
        # Rank resolution before container across MP4 and WebM, including unrestricted Best.
        $sort = if ($Resolution -and $Resolution -ne 'Best') { "res:$Resolution" } else { 'res' }
        $arguments += @('--format-sort-force', '--format-sort', "$sort,ext:mp4:m4a")
        $video = if ($Mode -eq 'VideoOnly') { 'bestvideo' } else { 'bestvideo*' }
        $audio = 'bestaudio'
        $combined = 'best'
        $container = $VideoFormat.ToLowerInvariant()
        if ($VideoProfile -ne 'Best') {
            # Keep sources and merged intermediates outside MKV so VideoConvertor always encodes.
            $video += "[ext~='^(mp4|webm)$']"
            $audio += "[ext~='^(m4a|webm)$']"
            $combined += "[ext~='^(mp4|webm)$']"
            $container = 'mp4'
        }
        $format = $video
        if ($Mode -ne 'VideoOnly') {
            $format = "$video+$audio/$combined"
            $arguments += @('--merge-output-format', $container)
        }
        if ($VideoProfile -eq 'Best') {
            $arguments += @('--remux-video', $container)
        } else {
            $encoder = 'VideoConvertor+ffmpeg_o:-c:v libx265 -preset medium -crf 22'
            if ($VideoProfile -eq 'VP9AAC') {
                $encoder = 'VideoConvertor+ffmpeg_o:-c:v libvpx-vp9 -crf 18 -b:v 0 -c:a aac'
                if ($Resolution -eq 'Best') {
                    $format = "bestvideo[vcodec^=vp9][ext=webm]+$audio/$format"
                }
            } elseif ($Mode -eq 'VideoOnly') {
                $encoder += ' -an'
            } else {
                $encoder += ' -c:a aac -b:a 192k'
            }
            $arguments += @('--recode-video', 'mkv', '--postprocessor-args', $encoder)
        }
    }
    if ($SponsorBlock -eq 'none') {
        if ($MarkSponsorBlock) {
            $arguments += @('--sponsorblock-mark', 'default')
        } else {
            $arguments += '--no-sponsorblock'
        }
    } else {
        $categories = if ($SponsorBlock -eq 'some') {
            $SponsorBlockCategories -join ','
        } else {
            $SponsorBlock
        }
        $arguments += @('--parse-metadata', 'after_filter:%(duration)s:%(ytwsb_duration)s')
        $arguments += @('--sponsorblock-remove', $categories)
        if ($Mode -eq 'BestAudio') {
            # Keep only in per-item staging, in case the selected format needs recutting.
            $arguments += '--keep-video'
        }
        if ($Mode -eq 'Opus') {
            # Drop seek preroll before rebuilding one continuous Opus timeline.
            # ModifyChapters runs this only when it actually cuts the file.
            $arguments += @('--postprocessor-args', 'ModifyChapters+ffmpeg_i:-segment_time_metadata 1')
            $filter = 'aselect=concatdec_select,asetpts=N/SR/TB'
            $arguments += @('--postprocessor-args', "ModifyChapters+ffmpeg_o:-c:a libopus -b:a 160k -af $filter")
        }
        if ($MarkSponsorBlock) {
            $arguments += @('--sponsorblock-mark', $categories)
        }
    }
    if ($Metadata) {
        $arguments += '--embed-metadata'
    }
    if ($Subtitles) {
        $arguments += @('--write-subs', '--write-auto-subs', '--convert-subs', 'srt')
        if ($Mode -in @('Video', 'Both', 'VideoOnly')) {
            $arguments += '--embed-subs'
        }
    }
    if ($Thumbnails) {
        $arguments += @('--write-thumbnail', '--embed-thumbnail')
    }
    if ($WriteInfoJson) {
        $arguments += '--write-info-json'
    }
    if ($DownloadArchive) {
        $arguments += @('--download-archive', (ConvertTo-YtDlpPath -Path $DownloadArchive))
    }
    $mediaFolder = if ($Mode -in @('MP3', 'Opus', 'BestAudio')) {
        'YT AUDIO'
    } else {
        'YT VIDEO'
    }
    # Group by uploader. Channel-level metadata is a fallback for full channel downloads.
    $channelFolder = if ($DownloadType -eq 'Channel') {
        '%(playlist_channel,playlist_uploader,channel,uploader|Unknown channel)s ' +
        '[%(playlist_uploader_id,uploader_id,playlist_channel_id,channel_id|Unknown handle)s]'
    } else {
        '%(channel,uploader|Unknown channel)s [%(uploader_id,channel_id|Unknown handle)s]'
    }
    $template = $channelFolder + '/' + $mediaFolder + '/'
    $playlistFolderMode = $PlaylistFolders
    if ($automaticPlaylistFolders -and ($DownloadType -eq 'Playlist' -or $PlaylistId)) {
        $playlistFolderMode = 'Title'
    }
    if ($DownloadType -ne 'Channel') {
        if ($playlistFolderMode -eq 'Title') {
            $template += '%(playlist_title,playlist_id|Single videos).80s/'
        }
        if ($playlistFolderMode -eq 'Id') {
            $template += '%(playlist_id|Single videos)s/'
        }
    }
    $template += '%(title)s [%(id)s].%(ext)s'
    $arguments += @('--format', $format)
    $arguments += @('--paths', (ConvertTo-YtDlpPath -Path $OutputPath), '--output', $template)
    if ($BatchFile) {
        $arguments += @('--batch-file', (ConvertTo-YtDlpPath -Path $BatchFile))
    } else {
        $arguments += '--'
        $arguments += $Urls
    }
    $arguments
}

$interactive = -not ($PSBoundParameters.ContainsKey('Url') -or
    $PSBoundParameters.ContainsKey('UrlFile') -or $PSBoundParameters.ContainsKey('PlaylistId'))
$hasOutputOverride = -not [string]::IsNullOrWhiteSpace($OutputPath)
$resumeDirectory = Get-Variable -Name ytwsbResumeToolDirectory -ValueOnly -ErrorAction Ignore
# Resolve caller-relative paths before restarting in a session without the caller's PowerShell drives.
foreach ($parameterName in 'UrlFile', 'OutputPath', 'DownloadArchive', 'LogPath') {
    $path = $restartParameters[$parameterName]
    if (-not [string]::IsNullOrWhiteSpace($path)) {
        $path = Resolve-UserPath -Path $path -Literal:([bool]$resumeDirectory)
        $restartParameters[$parameterName] = $path
        Set-Variable -Name $parameterName -Value $path
    }
}
$chooseDownloadType = -not $PSBoundParameters.ContainsKey('DownloadType')
$automaticPlaylistFolders = -not $PSBoundParameters.ContainsKey('PlaylistFolders')
$chooseMode = -not $PSBoundParameters.ContainsKey('Mode')
$chooseVideoOutput = -not $PSBoundParameters.ContainsKey('VideoFormat') -and -not $PSBoundParameters.ContainsKey('VideoProfile')
$chooseResolution = -not $PSBoundParameters.ContainsKey('Resolution')
$chooseSponsorBlock = -not $PSBoundParameters.ContainsKey('SponsorBlock') -and
-not $PSBoundParameters.ContainsKey('SponsorBlockCategories')
if ($VideoProfile -in @('HEVC', 'VP9AAC') -and -not $PSBoundParameters.ContainsKey('VideoFormat')) {
    $VideoFormat = 'MKV'
}
if ($PSBoundParameters.ContainsKey('SponsorBlockCategories') -and -not $PSBoundParameters.ContainsKey('SponsorBlock')) {
    $SponsorBlock = 'some'
}
$SponsorBlock = $SponsorBlock.ToLowerInvariant()
$SponsorBlockCategories = @($SponsorBlockCategories | ForEach-Object { $_.ToLowerInvariant() } | Select-Object -Unique)
if ($PlaylistId -and $DownloadType -in @('Single', 'Channel')) {
    throw "PlaylistId cannot be combined with DownloadType $DownloadType."
}
if (-not $interactive) {
    $downloadUrls = @(Get-DownloadUrl -Values $Url -Playlist $PlaylistId -File $UrlFile -Type $DownloadType)
    if (-not $downloadUrls.Count) {
        throw 'No download URLs, IDs or handles were supplied.'
    }
}
Assert-DownloadSelection -AllowCategoryPrompt:$interactive
$settingsFile = $null
$savedFolder = $null
$localData = $env:LOCALAPPDATA
if (-not $localData) {
    $localData = [Environment]::GetFolderPath('LocalApplicationData')
}
if ($localData) {
    $settingsFile = [IO.Path]::Combine($localData, 'YTWSB', 'download-folder.txt')
}
if (-not $hasOutputOverride) {
    if ($settingsFile) {
        try {
            $savedFolder = Get-SavedDownloadFolder -SettingsFile $settingsFile
        } catch {
            if (-not $interactive) {
                throw "Cannot read the saved download location. Supply -OutputPath or choose a folder interactively. $($_.Exception.Message)"
            }
            Write-Warning -Message 'The saved download location could not be read. Choose a folder again.'
        }
        if (-not $interactive -and $savedFolder -and -not (Test-DownloadFolderAvailable -Folder $savedFolder)) {
            throw "The saved download location '$savedFolder' is unavailable. Reconnect the drive or supply -OutputPath."
        }
    }
}
if (-not $resumeDirectory -and $Host.Name -eq 'ConsoleHost' -and -not [Console]::IsInputRedirected) {
    Write-UiLine -Text 'During downloads, press Ctrl+C and choose Y to stop or N to continue.' -Colour Cyan
}
if ($resumeDirectory) {
    Assert-ManagedToolDirectory -Directory $resumeDirectory
    $managedToolDirectory = $resumeDirectory
} elseif (-not $SkipDependencyUpdate) {
    $maintenance = Update-DownloaderDependency
    if ($maintenance.Changed) {
        Restart-Downloader -ScriptPath $PSCommandPath -Parameters $restartParameters -ToolDirectory $maintenance.Directory
        exit $LASTEXITCODE
    }
    $managedToolDirectory = $maintenance.Directory
}
if ($interactive) {
    Show-DownloaderBanner
}

$summaryLog = $null
try {
    $firstRun = $true
    do {
        if ($interactive) {
            $setupOptions = @{
                ChooseFolder = $firstRun -and -not $hasOutputOverride
                SavedFolder = $savedFolder
                ChooseType = $chooseDownloadType
                ChooseMode = $chooseMode
                ChooseVideoOutput = $chooseVideoOutput
                ChooseResolution = $chooseResolution
                ChooseSponsorBlock = $chooseSponsorBlock
            }
            $setup = Read-DownloadSetup @setupOptions
            if ($null -eq $setup) {
                break
            }
            $DownloadType = $setup.Type
            $downloadUrls = @($setup.Urls)
            $Mode = $setup.Mode
            $VideoFormat = $setup.Format
            $VideoProfile = $setup.Profile
            $Resolution = $setup.Resolution
            $SponsorBlock = $setup.Policy
            $SponsorBlockCategories = @($setup.Categories)
            Assert-DownloadSelection
        }
        if ($firstRun) {
            if (-not $hasOutputOverride) {
                $OutputPath = if ($interactive) {
                    $setup.Folder
                } elseif ($savedFolder) {
                    $savedFolder
                } else {
                    Get-DefaultDownloadPath
                }
            }
            $newParent = if ($interactive -and -not $hasOutputOverride) { $setup.NewParent }
            $reuseLibrary = -not $hasOutputOverride -and -not $newParent -and ($interactive -or $savedFolder)
            if ($reuseLibrary -and -not (Test-DownloadFolderAvailable -Folder $OutputPath)) {
                throw 'The saved library is unavailable. Reconnect it or choose a new folder.'
            }
            $reserved = @($PSCommandPath, [IO.Path]::ChangeExtension($PSCommandPath, '.cmd'), $settingsFile, $UrlFile, $OutputPath)
            if ($DownloadArchive) {
                Assert-DownloadTextPath -Path $DownloadArchive -Reserved $reserved
            }
            if ($Log -or $LogPath) {
                if (-not $LogPath) {
                    if (-not $localData) {
                        throw 'Local application data is unavailable. Supply -LogPath to choose a log file.'
                    }
                    $logFile = 'download-{0}.log' -f (Get-Date -Format 'yyyyMMdd-HHmmss-fff')
                    $LogPath = [IO.Path]::Combine($localData, 'YTWSB', 'logs', $logFile)
                }
                Assert-DownloadTextPath -Path $LogPath -Reserved ($reserved + $DownloadArchive)
                $null = [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($LogPath))
                $summaryLog = $LogPath
                Write-DownloadLog -Message 'Session started'
            }
            # Discover the refreshed tools after startup maintenance; only package changes run elevated.
            $ytDlp = Get-ToolPath -Name 'yt-dlp.exe'
            $ffmpeg = Get-ToolPath -Name 'ffmpeg.exe'
            $ffprobe = Get-ToolPath -Name 'ffprobe.exe'
            # yt-dlp derives ffprobe's location from --ffmpeg-location.
            if ((Split-Path -Parent -Path $ffmpeg) -ne (Split-Path -Parent -Path $ffprobe)) {
                throw 'FFmpeg and ffprobe must be available from the same directory on PATH.'
            }
            $runtime = $null
            $runtimeCandidates = @(
                @('deno.exe', 'deno'),
                @('node.exe', 'node'),
                @('qjs.exe', 'quickjs'),
                @('bun.exe', 'bun')
            )
            foreach ($candidate in $runtimeCandidates) {
                $runtimePath = Get-ToolPath -Name $candidate[0] -Optional
                if ($runtimePath) {
                    $runtime = '{0}:{1}' -f $candidate[1], $runtimePath
                    break
                }
            }
            if (-not $runtime) {
                throw 'YouTube support requires a supported JavaScript runtime on PATH: Deno (recommended), Node.js, QuickJS or Bun.'
            }
            if ($newParent -and -not [IO.Directory]::Exists($newParent)) {
                throw 'The selected folder is no longer available. Reconnect it or choose a new folder.'
            }
            if (-not $reuseLibrary) {
                try {
                    $null = [IO.Directory]::CreateDirectory($OutputPath)
                } catch {
                    throw "Cannot create the download folder '$OutputPath'. Choose another location or supply -OutputPath. $($_.Exception.Message)"
                }
            } elseif (-not (Test-DownloadFolderAvailable -Folder $OutputPath)) {
                throw 'The saved library is unavailable. Reconnect it or choose a new folder.'
            }
            if ($interactive -and -not $hasOutputOverride -and $OutputPath -cne $savedFolder) {
                try {
                    if (-not $settingsFile) {
                        throw 'The local application data folder is unavailable.'
                    }
                    Save-DownloadFolder -SettingsFile $settingsFile -Folder $OutputPath
                } catch {
                    Write-Warning -Message "Using '$OutputPath' for this run. The location could not be saved. $($_.Exception.Message)"
                }
            }
            if ($DownloadArchive) {
                $null = [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($DownloadArchive))
            }
            $firstRun = $false
        }
        $batchFile = $null
        try {
            # Leave room for paths and options even when yt-dlp is launched through a Windows command wrapper.
            if (($downloadUrls -join ' ').Length -gt 6000) {
                $batchFile = [IO.Path]::GetTempFileName()
                [IO.File]::WriteAllLines($batchFile, [string[]]$downloadUrls, [Text.UTF8Encoding]::new($false))
            }
            $options = @{
                Urls = $downloadUrls
                BatchFile = $batchFile
                FFmpegPath = $ffmpeg
                Runtime = $runtime
            }
            $arguments = @(Get-DownloadArgument @options)
            $channelUrls = if ($DownloadType -eq 'Channel') {
                $downloadUrls
            } elseif ($DownloadType -eq 'Auto') {
                $roots = @($downloadUrls | Where-Object {
                    $_ -match '^https?://(?:[^/?#]+\.)?youtube\.com/(?:@[^/?#]+|(?:channel|c|user)/[^/?#]+)/?(?:[?#].*)?$'
                })
                # A mixed batch may also contain a tab of a queued channel. Use native counts for those batches.
                if ($roots.Count -eq $downloadUrls.Count) {
                    $roots
                }
            }
            $downloadExitCode = Invoke-DownloadTool -Executable $ytDlp -Arguments $arguments -ChannelUrls $channelUrls
        } finally {
            if ($batchFile) {
                try {
                    [IO.File]::Delete($batchFile)
                } catch [IO.IOException], [UnauthorizedAccessException] {
                    Write-Warning -Message "Could not remove temporary URL file '$batchFile'. $($_.Exception.Message)"
                }
            }
        }
        if ($downloadExitCode -eq 130) {
            Write-UiLine -Text 'YTWSB stopped.' -Colour Yellow
            exit 130
        }
        if (-not $interactive) {
            break
        }
        if ((Read-UiInput -Prompt 'Start another download? (Y/N)') -notin @('y', 'yes')) {
            break
        }
    } while ($true)
} catch {
    Write-DownloadLog -Message 'Session failed'
    throw
}

