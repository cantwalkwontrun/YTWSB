# YTWSB security

## Report a vulnerability

[Report a vulnerability privately](https://github.com/cantwalkwontrun/YTWSB/security/advisories/new) if you find a security issue. Include the release tag, Windows and PowerShell versions, steps to reproduce the problem and the impact.

Use a public example video where possible. Remove account details, personal paths, private or unlisted links and any credentials from examples and screenshots. Keep sensitive details out of public issues.

## Verify a download

Download the Windows ZIP and `SHA256SUMS` from the [same release](https://github.com/cantwalkwontrun/YTWSB/releases). In PowerShell, open the download folder and run the following commands for v1.1.0. For another release, change the version in the filename.

```powershell
Get-FileHash -Algorithm SHA256 -LiteralPath .\YTWSB-v1.1.0-Windows.zip | Format-List Hash
Get-Content -LiteralPath .\SHA256SUMS
```

Check that all 64 characters match, ignoring letter case. If they differ, discard the ZIP. With GitHub CLI you can also verify the file against GitHub's signed release record.

```powershell
gh release verify-asset v1.1.0 .\YTWSB-v1.1.0-Windows.zip --repo cantwalkwontrun/YTWSB
```

Extract both scripts together in a folder you control. Review them before running. GitHub's verification covers the release archive. Windows may still ask about the unsigned scripts.

## Run safely

Run YTWSB as a regular user. Check any administrator prompt before approving dependency changes. If you use `-SkipDependencyUpdate`, keep the tools on your PATH up to date and check where they come from.

Keep downloads, URL lists, archives and logs outside the source checkout. Review verbose console output before sharing it.
