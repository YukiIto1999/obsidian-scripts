#Requires -Version 7
# 値の規則は bool、int、number、version、または | で区切った選択肢。配列には要素の規則を一つ置く。
function Get-PortableFiles([string]$Notes) {
  $core = @{}
  foreach ($key in @(
    'file-explorer','global-search','switcher','graph','backlink','canvas','outgoing-link','tag-pane',
    'footnotes','properties','page-preview','daily-notes','templates','note-composer','command-palette',
    'slash-command','editor-status','bookmarks','markdown-importer','zk-prefixer','random-note','outline',
    'word-count','slides','audio-recorder','workspaces','file-recovery','publish','sync','webviewer','bases'
  )) { $core[$key] = 'bool' }
  $types = @{}
  foreach ($key in @(
    'tags','aliases','cssclasses','type','title','source','source_title','saved','created','published','status',
    'description','category','author','publisher','genre','kind','parents','phrase','image','price','project',
    'started','finished','released','book-authors','book-title','book-reading-status','book-finished-on',
    'book-wanted','book-ndc','book-ndc-section','book-ndc-subsection'
  )) { $types[$key] = 'tags|aliases|text|multitext|date|datetime|number|checkbox' }

  $files = [ordered]@{}
  foreach ($line in Get-Content -LiteralPath "$PSScriptRoot/../sync/notes.prf") {
    if ($line -notmatch '^mountpoint\s*=\s*([\p{L}\p{Nd}_-]+)\s*$') { continue }
    $name = $Matches[1]
    if ($Notes -and -not (Test-Path -LiteralPath "$Notes/$name" -PathType Container)) { throw "Vault がありません: $Notes/$name" }
    $files["$name/app.json"] = @{
      attachmentFolderPath = '添付'; newFileLocation = 'folder|current|root'; newFileFolderPath = '受信箱|分野|保存|収集'
      alwaysUpdateLinks = 'bool'; trashOption = 'local|system|none'; promptDelete = 'bool'
    }
    $files["$name/appearance.json"] = @{ showRibbon = 'bool' }
    $files["$name/core-plugins.json"] = $core
    $files["$name/types.json"] = @{ types = $types }
    if ($name -ne '書庫') {
      $files["$name/templates.json"] = @{ folder = 'テンプレート'; dateFormat = 'YYYY-MM-DD'; timeFormat = 'HH:mm' }
    }
    $id = switch ($name) { '書庫' { 'book-props' } '学習' { 'true-recall' } }
    $files["$name/community-plugins.json"] = @($id)
    if (-not $id) { continue }
    $dir = "$name/plugins/$id"
    if ($id -eq 'book-props') {
      $files["$dir/manifest.json"] = @{
        id = $id; name = 'Book Props'; version = 'version'; minAppVersion = 'version'; isDesktopOnly = 'bool'
        author = 'YukiIto1999'; authorUrl = 'https://github.com/YukiIto1999'
        description = '蔵書を一冊一ノートとして管理し、版ごとの所持と購入希望を記録します。連携するブラウザ拡張で、書店の商品ページでも確かめられます。'
      }
      $files["$dir/portable.json"] = @{ folder = '本' }
    } else {
      $files["$dir/manifest.json"] = @{
        id = $id; name = 'True Recall'; version = 'version'; minAppVersion = 'version'; isDesktopOnly = 'bool'
        author = 'Lucas Piera'; authorUrl = 'https://www.truerecall.app/'; fundingUrl = 'https://github.com/sponsors/pieralukasz'
        description = 'Review flashcards with FSRS spaced repetition. Supports Anki import/export, projects, and detailed statistics.'
      }
      $files["$dir/portable.json"] = @{
        enableDeviceSync = 'bool'; syncMode = 'shared-vault'; providerType = 'openrouter'; generationLanguage = 'auto'
        fsrsRequestRetention = 'number'; fsrsMaximumInterval = 'int'; newCardsPerDay = 'int'; reviewsPerDay = 'int'
        learningSteps = @('int'); relearningSteps = @('int')
        rMode = @{ enabled = 'bool'; defaultSessionSize = 'int'; comfortMix = 'number'; ceilingOffset = 'number'; urgentBelow = 'number' }
        reviewMode = 'fullscreen'; reviewContentWidth = 'default'; showNextReviewTime = 'bool'; autoAdvance = 'bool'
        showReviewHeader = 'bool'; showReviewHeaderStats = 'bool'; continuousCustomReviews = 'bool'
        ignoreDailyLimitsForNoteStudy = 'bool'; projectStudyTreeOrder = 'bool'; showDashboardHeader = 'bool'
        showEditorUserNote = 'bool'; hideTabBar = 'bool'; removeFlashcardContentAfterCollect = 'bool'
        reviewKeybindings = @{ revealAndGood = ' '; again = '1'; hard = '2'; easy = '4' }
        newCardOrder = 'random'; reviewOrder = 'due-date'; newReviewMix = 'mix-with-reviews'; dayStartHour = 'int'
        autoBackupOnLoad = 'bool'; maxBackups = 'int'; periodicBackupEnabled = 'bool'; backupIntervalMinutes = 'int'
        activityTriggeredBackup = 'bool'; reviewsBeforeBackup = 'int'
        retentionPolicy = @{ hourlyBackupsToKeep = 'int'; dailyBackupsToKeep = 'int'; weeklyBackupsToKeep = 'int' }
        copilotAutoContext = 'bool'; loadBalanceEnabled = 'bool'; loadBalanceTargetMode = 'auto'; loadBalanceTarget = 'int'
        loadBalanceMaxDeviation = 'int'; loadBalanceMaxShiftDays = 'int'; loadBalanceBulkDays = 'int'; easyDaysMultiplier = 'number'
        siblingMinInterval = 'int'; siblingDisperseEnabled = 'bool'; showLinkStatusIndicators = 'bool'; showDonutsInPanel = 'bool'
        showDonutsInReview = 'bool'; showStatusBarWidget = 'bool'; defaultTypeInMode = 'off'; cardReviewShowSourceNote = 'bool'
        noteReviewShowFrontmatter = 'bool'; assistantWebSearch = 'bool'; assistantMaxIterations = 'int'; assistantMaxSources = 'int'
        generateWithoutChat = 'bool'
        markdownFlashcards = @{ enabled = 'bool'; tag = 'flashcards'; basicSeparator = '??'; reversedSeparator = '???'; storeScheduling = 'bool' }
      }
    }
  }
  if (-not $files.Count) { throw 'notes.prf に mountpoint がありません。' }
  return $files
}

function Select-PortableValue($Node, $Rule, [bool]$Strict) {
  if ($Rule -is [hashtable]) {
    $result = [ordered]@{}
    $keys = [object[]]$Rule.Keys
    foreach ($item in $Node.EnumerateObject()) {
      if ([array]::IndexOf($keys, $item.Name) -lt 0) {
        if ($Strict) { throw '未登録の設定です。' }
        continue
      }
      $result.Add($item.Name, (Select-PortableValue $item.Value $Rule[$item.Name] $Strict))
    }
    return $result
  }
  if ($Rule -is [array]) {
    $items = @(foreach ($child in $Node.EnumerateArray()) {
      Select-PortableValue $child $Rule[0] $Strict
    })
    return ,$items
  }
  switch ($Rule) {
    'bool' { return $Node.GetBoolean() }
    'int' { return $Node.GetInt32() }
    'number' {
      $value = $Node.GetDouble()
      if ([double]::IsFinite($value)) { return $value }
    }
    'version' {
      $value = $Node.GetString()
      if ($value -cmatch '\A[0-9]{1,5}\.[0-9]{1,5}\.[0-9]{1,5}\z') { return $value }
    }
    default {
      $value = $Node.GetString()
      if ($Rule -and $Rule.Split('|').Contains($value)) { return $value }
    }
  }
  throw '許可していない値です。'
}

function Read-PortableJson([string]$Path, $Rule, [switch]$Capture) {
  $text = Get-Content -LiteralPath $Path -Raw
  # 解析例外には設定の本文が含まれ得るので、ファイル名だけで知らせる。
  $doc = $null
  try {
    $doc = [System.Text.Json.JsonDocument]::Parse($text)
    $value = Select-PortableValue $doc.RootElement $Rule (-not $Capture)
    if ($Path -like '*/manifest.json' -and (-not $value.id -or -not $value.version)) { throw '版がありません。' }
    return ,$value
  } catch { throw "JSON の形式か公開する設定の範囲を確認してください: $Path" }
  finally { if ($doc) { $doc.Dispose() } }
}
