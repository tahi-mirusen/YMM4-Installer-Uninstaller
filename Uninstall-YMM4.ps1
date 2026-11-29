<#
.SYNOPSIS
  画面で版を選んでYMM4をアンインストールします。

.EXAMPLE
  .\Uninstall-YMM4.ps1

.EXAMPLE
  .\Uninstall-YMM4.ps1 -Edition Normal

.EXAMPLE
  .\Uninstall-YMM4.ps1 -Edition Lite

.EXAMPLE
  .\Uninstall-YMM4.ps1 -Edition Normal -InstallDir 'D:\Apps\YMM4'
#>
param(
  [ValidateSet('Normal', 'Lite')]
  [string]$Edition,

  [string]$InstallDir
)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName Microsoft.VisualBasic

$title = 'YMM4 アンインストール'
$exeName = 'YukkuriMovieMaker.exe'

function Select-YmmEdition {
  $form = New-Object System.Windows.Forms.Form
  try {
    $form.Text = 'アンインストールする版を選択'
    $form.ClientSize = [System.Drawing.Size]::new(370, 105)
    $form.StartPosition = 'CenterScreen'
    $form.FormBorderStyle = 'FixedDialog'
    $form.MaximizeBox = $false
    $form.MinimizeBox = $false

    $label = New-Object System.Windows.Forms.Label
    $label.Text = 'アンインストールするYMM4を選んでください。'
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

    $form.CancelButton = $form.Controls[2 + 1]
    $form.ActiveControl = $form.CancelButton

    switch ($form.ShowDialog()) {
      'Yes' { 'Normal' }
      'No' { 'Lite' }
    }
  } finally {
    $form.Dispose()
  }
}

try {
  if (-not $Edition) {
    $Edition = Select-YmmEdition
    if (-not $Edition) { return }
  }

  $editionName = if ($Edition -eq 'Lite') { 'Lite版' } else { '通常版' }
  $defaultDir = if ($Edition -eq 'Lite') { 'Programs\YMM4-Lite' } else { 'Programs\YMM4' }

  if (-not $InstallDir) {
    $InstallDir = Join-Path $env:LOCALAPPDATA $defaultDir
    $defaultRecord = Join-Path $InstallDir '.ymm4-install.json'
    $defaultExe = Join-Path $InstallDir $exeName

    if (-not (Test-Path -LiteralPath $defaultRecord -PathType Leaf) -and
        -not (Test-Path -LiteralPath $defaultExe -PathType Leaf)) {
      $picker = New-Object System.Windows.Forms.FolderBrowserDialog
      try {
        $picker.Description = "$editionName の $exeName が入っている専用フォルダーを選んでください。"
        $picker.ShowNewFolderButton = $false
        if (Test-Path -LiteralPath $InstallDir -PathType Container) {
          $picker.SelectedPath = $InstallDir
        }
        if ($picker.ShowDialog() -ne 'OK') { return }
        $InstallDir = $picker.SelectedPath
      } finally {
        $picker.Dispose()
      }
    }
  }

  $folder = Get-Item -LiteralPath $InstallDir -Force
  if ($folder -isnot [System.IO.DirectoryInfo] -or -not $folder.Parent) {
    throw 'ドライブのルートではなく、YMM4専用フォルダーを選んでください。'
  }

  for ($dir = $folder; $null -ne $dir; $dir = $dir.Parent) {
    if ($dir.Attributes -band [System.IO.FileAttributes]::ReparsePoint) {
      throw 'リンクを経由するフォルダーは対象にできません。'
    }
  }

  $destination = $folder.FullName.TrimEnd('\')
  $recordPath = Join-Path $destination '.ymm4-install.json'
  $record = $null
  $note = ''

  if (Test-Path -LiteralPath $recordPath -PathType Leaf) {
    $record = ConvertFrom-Json -InputObject (Get-Content -LiteralPath $recordPath -Raw)
    if ($record.Edition -ne $Edition -or $record.InstallDir -ne $destination) {
      throw 'インストール記録と選んだ版、またはフォルダーが一致しません。'
    }
  } else {
    if (-not (Test-Path -LiteralPath (Join-Path $destination $exeName) -PathType Leaf)) {
      throw "$exeName が見つかりません。実行ファイルが直接入っているフォルダーを選んでください。"
    }
    $note = "インストール記録がないため、通常版かLite版かは自動判定できません。`nYMM4専用のフォルダーか確認してください。`n`n"
  }

  if (Get-Process -Name 'YukkuriMovieMaker' -ErrorAction SilentlyContinue) {
    throw 'YMM4を終了してから、もう一度実行してください。'
  }

  $message = "選択した版: $editionName`n対象フォルダー:`n$destination`n`n"
  $message += $note
  $message += "フォルダー全体をごみ箱へ移します。中のプロジェクト、素材、設定も一緒に移動します。`n必要なファイルを退避してから［はい］を押してください。"

  $answer = [System.Windows.Forms.MessageBox]::Show(
    $message, $title, 'YesNo', 'Warning', 'Button2'
  )
  if ($answer -ne 'Yes') { return }

  [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteDirectory(
    $destination, 'AllDialogs', 'SendToRecycleBin', 'ThrowException'
  )
  if (Test-Path -LiteralPath $destination) {
    throw 'フォルダーの移動を完了できませんでした。'
  }

  $completion = 'YMM4のフォルダーを移動しました。'
  if ($record -and $record.ShortcutPath -and $record.ShortcutTag) {
    try {
      $desktop = [Environment]::GetFolderPath('DesktopDirectory')
      $shortcutName = if ($Edition -eq 'Lite') { 'YMM4 Lite.lnk' } else { 'YMM4.lnk' }
      if ($desktop) {
        $shortcutPath = Join-Path $desktop $shortcutName
        if ($shortcutPath -eq $record.ShortcutPath -and
            (Test-Path -LiteralPath $shortcutPath -PathType Leaf)) {
          $shell = New-Object -ComObject WScript.Shell
          $shortcut = $shell.CreateShortcut($shortcutPath)
          if ($shortcut.TargetPath -eq $record.ExePath -and
              $shortcut.Description -ceq $record.ShortcutTag) {
            Remove-Item -LiteralPath $shortcutPath
            $completion += "`nデスクトップのショートカットも削除しました。"
          }
        }
      }
    } catch {
      $completion += "`nショートカットは削除できませんでした。"
    }
  } elseif (-not $record) {
    $completion += "`n不要なデスクトップのショートカットは手動で削除してください。"
  }

  [void][System.Windows.Forms.MessageBox]::Show($completion, $title)
} catch {
  if ($_.Exception.GetBaseException() -is [System.OperationCanceledException]) {
    return
  }
  [void][System.Windows.Forms.MessageBox]::Show(
    $_.Exception.GetBaseException().Message, $title, 'OK', 'Warning'
  )
}