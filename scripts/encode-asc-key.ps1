# Encodes an App Store Connect API key (.p8) as single-line base64 for use as
# the ASC_KEY_P8_B64 GitHub Actions secret.
#
#   ./scripts/encode-asc-key.ps1 -Path "$HOME\Downloads\AuthKey_ABC123.p8"
#   ./scripts/encode-asc-key.ps1 -Path .\AuthKey.p8 | Set-Clipboard
param(
    [Parameter(Mandatory = $true)]
    [string]$Path
)

$resolved = Resolve-Path -LiteralPath $Path -ErrorAction Stop
if (-not (Test-Path -LiteralPath $resolved -PathType Leaf)) {
    throw "Not a file: $resolved"
}

# -NoNewline keeps the exact PEM bytes; the workflow decodes with base64 --decode.
[Convert]::ToBase64String([IO.File]::ReadAllBytes($resolved))
