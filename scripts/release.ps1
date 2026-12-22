<#
.SYNOPSIS
  Auto-bumps Ting!'s pubspec.yaml version from Conventional Commits, creates an
  annotated git tag (vX.Y.Z), and pushes main + tag to trigger Codemagic Android
  and iOS GitHub Release builds (no GitHub Actions required).

.EXAMPLE
  .\scripts\release.ps1
  .\scripts\release.ps1 -DryRun
  .\scripts\release.ps1 -Bump minor
#>
[CmdletBinding()]
param(
  [ValidateSet('auto', 'patch', 'minor', 'major')]
  [string]$Bump = 'auto',
  [switch]$DryRun,
  [switch]$NoPush,
  [switch]$AllowBranch
)

$ErrorActionPreference = 'Stop'

$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
Push-Location $repoRoot

try {
  $branch = (git rev-parse --abbrev-ref HEAD).Trim()
  if ($LASTEXITCODE -ne 0) {
    throw 'Failed to determine current git branch.'
  }
  if (-not $AllowBranch -and $branch -ne 'main') {
    throw "Expected branch 'main', currently on '$branch'. Switch to main or pass -AllowBranch."
  }

  git diff --quiet
  $hasUnstaged = ($LASTEXITCODE -ne 0)
  git diff --cached --quiet
  $hasStaged = ($LASTEXITCODE -ne 0)
  if ($hasUnstaged -or $hasStaged) {
    throw 'Working tree has uncommitted tracked changes. Commit or stash them before releasing.'
  }

  $outFile = [System.IO.Path]::GetTempFileName()
  try {
    $pyArgs = @('.github/scripts/bump_version.py', '--bump', $Bump, '--github-output', $outFile)
    if ($DryRun) {
      $pyArgs += '--dry-run'
    }

    & python @pyArgs
    if ($LASTEXITCODE -ne 0) {
      throw 'Version bump failed.'
    }

    $outputs = @{}
    foreach ($line in (Get-Content -Path $outFile -Encoding UTF8)) {
      $idx = $line.IndexOf('=')
      if ($idx -gt 0) {
        $k = $line.Substring(0, $idx).Trim()
        $v = $line.Substring($idx + 1).Trim()
        $outputs[$k] = $v
      }
    }
  } finally {
    Remove-Item -Path $outFile -ErrorAction SilentlyContinue
  }

  $newVersion = $outputs['new_version']
  $newBuild = $outputs['new_build']
  $newTag = $outputs['new_tag']

  if (-not $newVersion -or -not $newBuild -or -not $newTag) {
    throw 'Version bumper did not emit expected outputs.'
  }

  if ($DryRun) {
    Write-Host ''
    Write-Host "Dry run complete. Next release would be $newTag ($newVersion+$newBuild)." -ForegroundColor Cyan
    return
  }

  git add pubspec.yaml
  if ($LASTEXITCODE -ne 0) { throw 'git add pubspec.yaml failed.' }

  git commit -m "chore(app): bump version to v${newVersion}+${newBuild}"
  if ($LASTEXITCODE -ne 0) { throw 'git commit failed.' }

  git tag -a $newTag -m "Ting! $newTag"
  if ($LASTEXITCODE -ne 0) { throw "git tag $newTag failed." }

  if ($NoPush) {
    Write-Host ''
    Write-Host "Created local commit and tag $newTag (-NoPush specified)." -ForegroundColor Yellow
    return
  }

  git push origin "HEAD:$branch"
  if ($LASTEXITCODE -ne 0) { throw "git push origin HEAD:$branch failed." }

  git push origin $newTag
  if ($LASTEXITCODE -ne 0) { throw "git push origin $newTag failed." }

  Write-Host ''
  Write-Host "Released $newTag ($newVersion+$newBuild)!" -ForegroundColor Green
  Write-Host "  Codemagic will automatically build & publish both Android APKs and iOS SideStore IPA."
  Write-Host "  GitHub Releases: https://github.com/FathanARY/TingApp/releases/tag/$newTag"
} finally {
  Pop-Location
}
