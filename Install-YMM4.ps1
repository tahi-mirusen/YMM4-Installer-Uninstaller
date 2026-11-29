param(
  [ValidateSet('Normal', 'Lite')]
  [string]$Edition,

  [string]$InstallDir
)

$ErrorActionPreference = 'Stop'

function Select-YmmEdition {
  $form = New-Object System.Windows.Forms.Form
  try {
    $form.Text = 'インストールする版を選択'
    $form.ClientSize = [System.Drawing.Size]::new(370, 105)
    $form.StartPosition = 'CenterScreen'
    $form.FormBorderStyle = 'FixedDialog'
    $form.MaximizeBox = $false
    $form.MinimizeBox = $false

    $label = New-Object System.Windows.Forms.Label
    $label.Text = 'インストールするYMM4を選んでください。'
    $label.AutoSize = $true
    $label.Location = [System.Drawing.Point]::new(12, 16)
    $form.Controls.Add($label)

    $labels = @('1. 通常版', '2. Lite版', '0. キャンセル')
    $results = @('Yes', 'No', 'Cancel')

    for ($i = 0; $i -lt $labels.Count; $i++) {
      $button = New-Object System.Windows.Forms.Button
      $button.Text = $labels[$i]
      $button.DialogResult = $results[$i]
      $button.SetBounds((12 + 116 * $i), 50, 110, 36)
      $form.Controls.Add($button)
    }

    $form.CancelButton = $button
    $form.ActiveControl = $button

    switch ($form.ShowDialog()) {
      'Yes' { 'Normal' }
      'No' { 'Lite' }
    }
  } finally {
    $form.Dispose()
  }
}

if (-not $Edition) {
  Add-Type -AssemblyName System.Windows.Forms
  $Edition = Select-YmmEdition
  if (-not $Edition) { return }
}

if ($Edition -eq 'Lite') {
  $zipUrl = 'https://files.manjubox.net/YukkuriMovieMaker_v4_Lite.zip'
  $defaultDir = 'Programs\YMM4-Lite'
  $editionName = 'Lite版'
  $shortcutName = 'YMM4 Lite.lnk'
} else {
  $zipUrl = 'https://files.manjubox.net/YukkuriMovieMaker_v4.zip'
  $defaultDir = 'Programs\YMM4'
  $editionName = '通常版'
  $shortcutName = 'YMM4.lnk'
}

if (-not $InstallDir) {
  $InstallDir = Join-Path $env:LOCALAPPDATA $defaultDir
}

$destination = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath(
  $InstallDir
)
if (Test-Path -LiteralPath $destination) {
  throw "インストール先はすでに存在します。上書きは行いません: $destination"
}

$destination = $destination.TrimEnd('\')
$parent = [System.IO.Directory]::GetParent($destination).FullName
[void][System.IO.Directory]::CreateDirectory($parent)
$staging = Join-Path $parent ('.ymm4-' + [guid]::NewGuid().ToString('N'))
$zipPath = Join-Path ([System.IO.Path]::GetTempPath()) (
  'ymm4-' + [guid]::NewGuid().ToString('N') + '.zip'
)

try {
  Write-Host "YMM4のZIPをダウンロードしています（$editionName）..."
  $curl = Get-Command curl.exe -CommandType Application -ErrorAction SilentlyContinue

  if ($curl) {
    & $curl.Source --fail --location --progress-bar --output $zipPath -- $zipUrl
    if ($LASTEXITCODE -ne 0) {
      throw "ダウンロードに失敗しました（curl終了コード: $LASTEXITCODE）。"
    }
  } else {
    Invoke-WebRequest -Uri $zipUrl -OutFile $zipPath -UseBasicParsing
  }

  Write-Host 'ダウンロードが完了しました。ZIPを展開中です...'
  Expand-Archive -LiteralPath $zipPath -DestinationPath $staging

  $executables = @(Get-ChildItem -LiteralPath $staging -Recurse -File `
    -Filter 'YukkuriMovieMaker.exe')

  if ($executables.Count -ne 1) {
    throw 'ZIP内のYukkuriMovieMaker.exeを1つに特定できません。配布元のZIPを確認してください。'
  }

  $relativeExe = $executables[0].FullName.Substring($staging.Length + 1)
  $exePath = Join-Path $destination $relativeExe
  $desktop = [Environment]::GetFolderPath('DesktopDirectory')
  $shortcutPath = $null

  if ($desktop) {
    $shortcutPath = Join-Path $desktop $shortcutName
  }

  $shortcutTag = 'YMM4 setup: ' + [guid]::NewGuid().ToString('N')
  $record = [ordered]@{
    Edition = $Edition
    InstallDir = $destination
    ExePath = $exePath
    ShortcutPath = $shortcutPath
    ShortcutTag = $shortcutTag
  }
  $recordJson = ConvertTo-Json -InputObject $record
  Set-Content -LiteralPath (Join-Path $staging '.ymm4-install.json') `
    -Value $recordJson -Encoding UTF8

  [System.IO.Directory]::Move($staging, $destination)

  if (-not $shortcutPath) {
    Write-Warning 'デスクトップの場所を取得できなかったため、ショートカットは作成していません。'
  } elseif (Test-Path -LiteralPath $shortcutPath) {
    Write-Warning "同名のショートカットがあるため、上書きしませんでした: $shortcutPath"
  } else {
    try {
      $shell = New-Object -ComObject WScript.Shell
      $shortcut = $shell.CreateShortcut($shortcutPath)
      $shortcut.TargetPath = $exePath
      $shortcut.WorkingDirectory = [System.IO.Path]::GetDirectoryName($exePath)
      $shortcut.Description = $shortcutTag
      $shortcut.Save()
      Write-Host "ショートカットを作成しました: $shortcutPath"
    } catch {
      Write-Warning "ショートカットを作成できませんでした: $($_.Exception.Message)"
    }
  }

  Write-Host "セットアップが完了しました: $destination"
  Write-Host "起動ファイル: $exePath"
} finally {
  if (Test-Path -LiteralPath $zipPath) {
    Remove-Item -LiteralPath $zipPath -Force
  }
  if (Test-Path -LiteralPath $staging) {
    Remove-Item -LiteralPath $staging -Recurse -Force
  }
}
