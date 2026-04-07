param(
  [string]$DicomsRoot = "./dicoms",
  [string]$OutputRoot = "./nii",
  [string]$Dcm2niixPath = "./dicoms/dcm2niix.exe",
  [switch]$SkipConversion
)

$ErrorActionPreference = "Stop"

function Sanitize-Name([string]$Name) {
  if ([string]::IsNullOrWhiteSpace($Name)) { return "unknown" }
  $sanitized = $Name -replace '[^A-Za-z0-9._-]+', '-'
  $sanitized = $sanitized.Trim('-')
  if ([string]::IsNullOrWhiteSpace($sanitized)) { return "unknown" }
  return $sanitized
}

function Get-SequenceFolderName([string]$JsonPath, [string]$FallbackBaseName) {
  $nameCandidate = $null
  $seriesNumber = $null

  if (Test-Path -LiteralPath $JsonPath) {
    try {
      $meta = Get-Content -Raw -LiteralPath $JsonPath | ConvertFrom-Json
      if ($meta.SeriesDescription) {
        $nameCandidate = [string]$meta.SeriesDescription
      } elseif ($meta.ProtocolName) {
        $nameCandidate = [string]$meta.ProtocolName
      } elseif ($meta.SequenceName) {
        $nameCandidate = [string]$meta.SequenceName
      }

      if ($meta.SeriesNumber) {
        $seriesNumber = [string]$meta.SeriesNumber
      }
    } catch {
      $nameCandidate = $null
    }
  }

  if ([string]::IsNullOrWhiteSpace($nameCandidate)) {
    $nameCandidate = $FallbackBaseName
  }

  $seq = Sanitize-Name $nameCandidate
  if (-not [string]::IsNullOrWhiteSpace($seriesNumber)) {
    $seq = "${seq}_s$(Sanitize-Name $seriesNumber)"
  }

  return $seq
}

function Get-RelativeWebPath([string]$BasePath, [string]$TargetPath) {
  $baseFull = [System.IO.Path]::GetFullPath($BasePath)
  $targetFull = [System.IO.Path]::GetFullPath($TargetPath)

  if (-not $baseFull.EndsWith([System.IO.Path]::DirectorySeparatorChar)) {
    $baseFull = $baseFull + [System.IO.Path]::DirectorySeparatorChar
  }

  $baseUri = New-Object System.Uri($baseFull)
  $targetUri = New-Object System.Uri($targetFull)
  $relative = $baseUri.MakeRelativeUri($targetUri).ToString()
  return [System.Uri]::UnescapeDataString($relative).Replace('\', '/')
}

function Build-NiiIndex([string]$NiiRoot, [string]$RepoRoot) {
  $index = @{
    generatedAt = [DateTime]::UtcNow.ToString("o")
    exams = @()
  }

  $examDirs = Get-ChildItem -LiteralPath $NiiRoot -Directory | Sort-Object Name

  foreach ($exam in $examDirs) {
    $sequenceEntries = @()
    $sequenceDirs = Get-ChildItem -LiteralPath $exam.FullName -Directory | Sort-Object Name

    foreach ($sequence in $sequenceDirs) {
      $niftiFile = Get-ChildItem -LiteralPath $sequence.FullName -File |
        Where-Object { $_.Name -match '\.nii(\.gz)?$' } |
        Sort-Object Name |
        Select-Object -First 1

      if (-not $niftiFile) { continue }

      $jsonFile = Get-ChildItem -LiteralPath $sequence.FullName -Filter *.json -File |
        Sort-Object Name |
        Select-Object -First 1

      $sidecar = @{}
      if ($jsonFile) {
        try {
          $sidecar = Get-Content -Raw -LiteralPath $jsonFile.FullName | ConvertFrom-Json
        } catch {
          $sidecar = @{
            _parseError = "Failed to parse sidecar JSON"
            _path = $jsonFile.Name
          }
        }
      }

      $niftiRelative = Get-RelativeWebPath -BasePath $RepoRoot -TargetPath $niftiFile.FullName
      $sidecarRelative = $null
      if ($jsonFile) {
        $sidecarRelative = Get-RelativeWebPath -BasePath $RepoRoot -TargetPath $jsonFile.FullName
      }

      $sequenceEntries += @{
        id = $sequence.Name
        label = $sequence.Name
        niftiPath = "./$niftiRelative"
        sidecarPath = if ($sidecarRelative) { "./$sidecarRelative" } else { $null }
        sidecar = $sidecar
      }
    }

    if ($sequenceEntries.Count -gt 0) {
      $index.exams += @{
        id = $exam.Name
        label = $exam.Name
        sequences = $sequenceEntries
      }
    }
  }

  $indexPath = Join-Path $NiiRoot "index.json"
  $index | ConvertTo-Json -Depth 100 | Set-Content -LiteralPath $indexPath -Encoding UTF8
  Write-Host "Wrote index: $indexPath"
}

$repoRoot = (Resolve-Path ".").Path
$dicomsPath = (Resolve-Path $DicomsRoot).Path
$dcm2niixExe = (Resolve-Path $Dcm2niixPath).Path
$outputPath = Join-Path $repoRoot $OutputRoot
$tmpPath = Join-Path $repoRoot ".nii_tmp"

if (-not (Test-Path -LiteralPath $dcm2niixExe)) {
  throw "dcm2niix executable not found: $dcm2niixExe"
}

New-Item -ItemType Directory -Force -Path $outputPath | Out-Null
New-Item -ItemType Directory -Force -Path $tmpPath | Out-Null

if (-not $SkipConversion) {
  $examDirs = Get-ChildItem -LiteralPath $dicomsPath -Directory | Sort-Object Name

  foreach ($examDir in $examDirs) {
    $examName = Sanitize-Name $examDir.Name
    $examDicomPath = Join-Path $examDir.FullName "DICOM"

    if (-not (Test-Path -LiteralPath $examDicomPath)) {
      Write-Host "Skipping '$($examDir.Name)' (no DICOM subfolder)."
      continue
    }

    Write-Host "Converting exam: $($examDir.Name)"

    $examTmpOut = Join-Path $tmpPath $examName
    if (Test-Path -LiteralPath $examTmpOut) {
      Remove-Item -LiteralPath $examTmpOut -Recurse -Force
    }
    New-Item -ItemType Directory -Force -Path $examTmpOut | Out-Null

    & $dcm2niixExe -b y -ba y -z i -w 1 -f "%p_s%s" -o "$examTmpOut" "$examDicomPath"

    if ($LASTEXITCODE -ne 0) {
      throw "dcm2niix failed for exam: $($examDir.Name)"
    }

    $examOutDir = Join-Path $outputPath $examName
    New-Item -ItemType Directory -Force -Path $examOutDir | Out-Null

    $niftiFiles = Get-ChildItem -LiteralPath $examTmpOut -File |
      Where-Object { $_.Name -match '\.nii(\.gz)?$' }

    foreach ($niftiFile in $niftiFiles) {
      $baseName = $niftiFile.BaseName
      if ($baseName.EndsWith('.nii', [System.StringComparison]::OrdinalIgnoreCase)) {
        $baseName = [System.IO.Path]::GetFileNameWithoutExtension($baseName)
      }

      $jsonPath = Join-Path $examTmpOut ($baseName + ".json")
      $sequenceFolderName = Get-SequenceFolderName -JsonPath $jsonPath -FallbackBaseName $baseName
      $sequenceDir = Join-Path $examOutDir $sequenceFolderName
      New-Item -ItemType Directory -Force -Path $sequenceDir | Out-Null

      $destNifti = Join-Path $sequenceDir "image$($niftiFile.Extension)"
      if ($niftiFile.Name.EndsWith('.nii.gz', [System.StringComparison]::OrdinalIgnoreCase)) {
        $destNifti = Join-Path $sequenceDir "image.nii.gz"
      }

      Copy-Item -LiteralPath $niftiFile.FullName -Destination $destNifti -Force

      if (Test-Path -LiteralPath $jsonPath) {
        Copy-Item -LiteralPath $jsonPath -Destination (Join-Path $sequenceDir "sidecar.json") -Force
      }
    }

    Write-Host "Finished exam: $($examDir.Name)"
  }
}

Build-NiiIndex -NiiRoot $outputPath -RepoRoot $repoRoot

Write-Host "All done. NIfTI output root: $outputPath"
