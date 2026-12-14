# Installs the latest standalone treesitter-lsp release without a compiler.
param([string]$Prefix = "$env:LOCALAPPDATA\treesitter-lsp")
$ErrorActionPreference = "Stop"
$repository = if ($env:TREESITTER_LSP_REPOSITORY) { $env:TREESITTER_LSP_REPOSITORY } else { "https://github.com/asekii-org/treesitter" }
$arch = if ($env:PROCESSOR_ARCHITECTURE -eq "ARM64") { "arm64" } else { "x64" }
$target = "win32-$arch"
$archive = "treesitter-lsp-latest-$target.zip"
$base = "$repository/releases/latest/download"
$temporary = Join-Path ([IO.Path]::GetTempPath()) ("treesitter-lsp-" + [Guid]::NewGuid())
New-Item -ItemType Directory -Path $temporary | Out-Null
try {
  Write-Host "Downloading treesitter-lsp for $target..."
  Invoke-WebRequest "$base/$archive" -OutFile "$temporary/$archive"
  $expected = (Invoke-WebRequest "$base/$archive.sha256").Content.Trim().Split(" ")[0].ToLowerInvariant()
  if ($expected -notmatch "^[0-9a-f]{64}$") { throw "Invalid release checksum" }
  $actual = (Get-FileHash "$temporary/$archive" -Algorithm SHA256).Hash.ToLowerInvariant()
  if ($actual -ne $expected) { throw "Server checksum mismatch" }
  New-Item -ItemType Directory -Force -Path $Prefix | Out-Null
  Expand-Archive "$temporary/$archive" -DestinationPath $Prefix -Force
  Write-Host "Installed $Prefix\bin\treesitter-lsp.exe"
  Write-Host "Install grammars with: treesitter-lsp grammar install c cpp python"
} finally {
  Remove-Item -Recurse -Force $temporary -ErrorAction SilentlyContinue
}
