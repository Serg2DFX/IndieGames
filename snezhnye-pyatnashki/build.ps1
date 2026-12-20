<#
.SYNOPSIS
  Сборка игры «Снежные пятнашки» в самодостаточные артефакты.

.DESCRIPTION
  На входе — исходный game.html (вся игра в одном файле).
  На выходе — папка .build с главными артефактами:

    game.html      самодостаточная HTML-страница: двойной клик / itch.io / GitHub Pages.
    game.div.html  самодостаточный <div> для встройки в чужую страницу: стили и скрипты
                   уже внутри блока, селекторы приписаны к корню блока, id заменены на
                   классы, document/window подменены песочницей, клавиатура работает
                   только когда блок в фокусе, заголовок вкладки хоста не трогается.
    game.card.html карточка-встройка в <body>: слева описание, справа миниатюра.
                   Только разметка и стили: ни скрипта, ни лишней загрузки. Миниатюра
                   и кнопки ведут на -GameUrl, вторая кнопка — на -GithubUrl.
                   Картинка — assets/preview.png, текст — -CardLang ru|en.

  Дополнительно (отключаются ключами):
    index.html                 копия game.html — так требует itch.io
    game.div.example.html      наглядная страница-пример: блок вклеен в обычную вёрстку,
                               дважды, чтобы проверить независимость экземпляров
    build-info.txt             состав сборки, размеры, хэши

  Сборка также инлайнит локальные ресурсы (css/js/картинки), если они появятся в исходнике,
  и проверяет результат: самодостаточность, область видимости CSS, синтаксис JS.

.PARAMETER Source
  Исходный файл. По умолчанию game.html рядом со скриптом.

.PARAMETER OutDir
  Куда класть результат. По умолчанию .build рядом со скриптом.

.PARAMETER RootClass
  CSS-класс корня встраиваемого блока (он же префикс для бывших id).
  По умолчанию snezhnye-pyatnashki.

.PARAMETER Preview
  Картинка миниатюры для карточки. По умолчанию assets/preview.png рядом с исходником.

.PARAMETER GameUrl
  Ссылка «подробнее» в карточке. По умолчанию https://2dfx.ru/snezhki

.PARAMETER GithubUrl
  Ссылка на исходники в карточке. По умолчанию https://github.com/Serg2DFX/IndieGames

.PARAMETER CardLang
  Язык текста карточки: ru (по умолчанию) или en.

.PARAMETER NoCard
  Не собирать карточку game.card.html.

.PARAMETER NoExample
  Не собирать страницу-пример встройки.

.PARAMETER NoIndex
  Не duplicать game.html в index.html.

.PARAMETER SkipChecks
  Не запускать финальные проверки (быстрая «черновая» сборка).

.PARAMETER Open
  После сборки открыть самодостаточную страницу в браузере по умолчанию.

.EXAMPLE
  .\build.ps1

.EXAMPLE
  .\build.ps1 -OutDir .\dist -Open -Verbose

.NOTES
  Запуск:  .\build.ps1   либо   .\build.cmd   (он снимает блокировку скриптов
  только для своего процесса: powershell -ExecutionPolicy Bypass -File build.ps1).
  Файл намеренно сохранён в UTF-8 с BOM: Windows PowerShell 5.1 без BOM читает
  его как ANSI и спотыкается о кириллицу в комментариях и сообщениях.
  Папку .build в git класть не нужно: там только производные файлы.

.LINK
  https://github.com/Serg2DFX/snezhnye-pyatnashki
#>
#Requires -Version 5.1
[CmdletBinding()]
param(
    [string] $Source,
    [string] $OutDir,
    [string] $RootClass = 'snezhnye-pyatnashki',
    [string] $Preview,
    [string] $GameUrl = 'https://2dfx.ru/snezhki',
    [string] $GithubUrl = 'https://github.com/Serg2DFX/IndieGames',
    [ValidateSet('ru', 'en')] [string] $CardLang = 'ru',
    [switch] $NoExample,
    [switch] $NoCard,
    [switch] $NoIndex,
    [switch] $SkipChecks,
    [switch] $Open
)

$ErrorActionPreference = 'Stop'

# ============================================================================
#  Настройки
# ============================================================================

$script:Warnings = New-Object System.Collections.Generic.List[string]
$script:Failed   = $false
$script:Fatal    = $null
$script:Inlined  = 0

# Классы, в которые сборка превращает id встраиваемого блока (id на чужой странице
# могут столкнуться с id хоста или второго экземпляра блока).
$IdPrefix = $RootClass + '__'
$ApiKey   = $RootClass + 'Block'

# Правки значений в CSS именно для встраиваемой версии: viewport-размеры блока
# должны считаться от контейнера, а не от окна браузера.
$EmbedValueFixes = @(
    @{ Find = 'min\(96vw,\s*880px\)'; Replace = 'min(100%, 880px)' }   # .frame / .kbd-hint / .note
)

# Свойства, которые выбрасываются из правил, ставших правилами корня блока.
$RootDropProps = @('min-height')   # body{min-height:100vh} в середине чужой страницы не нужен

$MimeTypes = @{
    '.png' = 'image/png';  '.jpg' = 'image/jpeg'; '.jpeg' = 'image/jpeg'
    '.gif' = 'image/gif';  '.webp' = 'image/webp'; '.avif' = 'image/avif'
    '.svg' = 'image/svg+xml'; '.ico' = 'image/x-icon'
    '.woff' = 'font/woff'; '.woff2' = 'font/woff2'; '.ttf' = 'font/ttf'; '.otf' = 'font/otf'
    '.mp3' = 'audio/mpeg'; '.ogg' = 'audio/ogg'; '.wav' = 'audio/wav'; '.json' = 'application/json'
}

# ============================================================================
#  Мелкие помощники
# ============================================================================

function Log-Step { param([string]$Text) Write-Host ''; Write-Host "==> $Text" -ForegroundColor Cyan }
function Log-Ok   { param([string]$Text) Write-Host "  ok   $Text" -ForegroundColor Green }
function Log-Warn { param([string]$Text) [void]$script:Warnings.Add($Text); Write-Host "  внимание: $Text" -ForegroundColor Yellow }
function Log-Die  { param([string]$Text) Write-Host ''; Write-Host "СБОРКА ПРОВАЛЕНА: $Text" -ForegroundColor Red; exit 1 }
function Log-Info { param([string]$Text) Write-Verbose $Text }

function Check-That {
    param([bool]$Condition, [string]$Text)
    if ($Condition) { Log-Ok $Text }
    else { $script:Failed = $true; Write-Host "  ПРОВАЛ: $Text" -ForegroundColor Red }
}

function Read-Text {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { Log-Die "нет входного файла: $Path" }
    return [System.IO.File]::ReadAllText($Path)
}

function Write-Text {
    param([string]$Path, [string]$Text)
    $dir = Split-Path -Parent $Path
    if ($dir -and -not (Test-Path -LiteralPath $dir)) { [void](New-Item -ItemType Directory -Path $dir -Force) }
    # UTF-8 без BOM и с LF — как в исходнике
    [System.IO.File]::WriteAllText($Path, $Text, (New-Object System.Text.UTF8Encoding($false)))
}

function To-Lf { param([string]$Text) return ($Text -replace "`r`n", "`n") }
function Size-Of { param([string]$Path) return (Get-Item -LiteralPath $Path).Length }
function Kb-Of { param([long]$Bytes) return ('{0:N1} КБ' -f ($Bytes / 1KB)) }

function Get-Mime {
    param([string]$Path)
    $ext = [System.IO.Path]::GetExtension($Path).ToLowerInvariant()
    if ($MimeTypes.ContainsKey($ext)) { return $MimeTypes[$ext] }
    return 'application/octet-stream'
}

function Test-RemoteUrl {
    param([string]$Url)
    return ($Url -match '^(?i)https?:') -or ($Url -match '^//') -or ($Url -match '^(?i)mailto:') -or ($Url -match '^(?i)tel:')
}

function Resolve-LocalPath {
    param([string]$BaseDir, [string]$Url)
    $clean = ($Url -split '[?#]')[0]
    $clean = $clean.Replace('/', '\')
    $full = [System.IO.Path]::GetFullPath((Join-Path $BaseDir $clean))
    return $full
}

# ============================================================================
#  Инлайн локальных ресурсов (чтобы «самодостаточный» значилось буквально)
# ============================================================================

function Resolve-LocalAssets {
    param([string]$Html, [string]$BaseDir)

    # --- <link rel="stylesheet" href="local.css"> -> <style> ---
    $Html = [regex]::Replace($Html, '(?is)<link\b[^>]*?/?>', {
            param($m)
            $tag = $m.Value
            $hrefM = [regex]::Match($tag, '(?i)\bhref\s*=\s*"([^"]*)"')
            if (-not $hrefM.Success) { return $tag }
            $relM = [regex]::Match($tag, '(?i)\brel\s*=\s*"([^"]*)"')
            $rel = ''
            if ($relM.Success) { $rel = $relM.Groups[1].Value.ToLowerInvariant() }
            if ($rel -notmatch 'stylesheet') { return $tag }
            $href = $hrefM.Groups[1].Value.Trim()
            if ($href -match '^(data:|#)') { return $tag }
            if (Test-RemoteUrl $href) { Log-Warn "внешняя таблица стилей так и осталась внешней: $href"; return $tag }
            $fs = Resolve-LocalPath $BaseDir $href
            if (-not (Test-Path -LiteralPath $fs)) { $script:Fatal = "не найден CSS из <link>: $href"; return $tag }
            $css = To-Lf (Read-Text $fs)
            $script:Inlined++
            Log-Info "инлайн CSS: $href"
            return '<style>' + "`n/* " + $href + " */`n" + $css + "`n</style>"
        })

    # --- <script src="local.js"></script> -> инлайн ---
    $Html = [regex]::Replace($Html, '(?is)<script\b([^>]*)>(.*?)</script>', {
            param($m)
            $attrs = $m.Groups[1].Value
            $srcM = [regex]::Match($attrs, '(?i)\bsrc\s*=\s*"([^"]*)"')
            if (-not $srcM.Success) { return $m.Value }
            $src = $srcM.Groups[1].Value.Trim()
            if ($src -match '^(data:|#)') { return $m.Value }
            if (Test-RemoteUrl $src) { Log-Warn "внешний скрипт так и остался внешним: $src"; return $m.Value }
            $fs = Resolve-LocalPath $BaseDir $src
            if (-not (Test-Path -LiteralPath $fs)) { $script:Fatal = "не найден файл скрипта: $src"; return $m.Value }
            $js = (To-Lf (Read-Text $fs)).Replace('</script', '<\/script')
            $script:Inlined++
            Log-Info "инлайн JS: $src"
            $keep = [regex]::Replace($attrs, '(?i)\s*\bsrc\s*=\s*"[^"]*"', '')
            return '<script' + $keep + '>' + "`n/* " + $src + " */`n" + $js + "`n</script>"
        })

    # --- url(картинка/шрифт) внутри <style> -> data: URI ---
    $Html = [regex]::Replace($Html, '(?is)<style\b[^>]*>(.*?)</style>', {
            param($m)
            $inner = [regex]::Replace($m.Groups[1].Value, '(?i)url\(\s*(["'']?)([^)"'']+)\1\s*\)', {
                    param($u)
                    $url = $u.Groups[2].Value.Trim()
                    if ($url -match '^(data:|#)') { return $u.Value }
                    if (Test-RemoteUrl $url) { Log-Warn "внешний ресурс в CSS: $url"; return $u.Value }
                    $fs = Resolve-LocalPath $BaseDir $url
                    if (-not (Test-Path -LiteralPath $fs)) { $script:Fatal = "не найден ресурс из CSS url(): $url"; return $u.Value }
                    $b64 = [System.Convert]::ToBase64String([System.IO.File]::ReadAllBytes($fs))
                    $script:Inlined++
                    Log-Info "инлайн ресурс: $url"
                    return 'url("data:' + (Get-Mime $fs) + ';base64,' + $b64 + '")'
                })
            return '<style>' + $inner + '</style>'
        })

    if ($script:Fatal) { Log-Die $script:Fatal }
    return $Html
}

function Get-ExternalRefs {
    param([string]$Html)
    $Html = Clear-HtmlProse -Html $Html
    $refs = @()
    foreach ($m in [regex]::Matches($Html, '(?is)<(script|link|img|image|source|iframe|audio|video|embed|use|input|track|object)\b[^>]*>')) {
        foreach ($a in [regex]::Matches($m.Value, '(?i)\b(src|href|srcset|poster|xlink:href|data-src)\s*=\s*"([^"]*)"')) {
            $url = $a.Groups[2].Value.Trim()
            if ($url -eq '' -or $url -match '^(data:|#|javascript:)') { continue }
            $refs += ($a.Groups[1].Value + '=' + $url)
        }
    }
    foreach ($m in [regex]::Matches($Html, '(?is)<style\b[^>]*>(.*?)</style>')) {
        foreach ($u in [regex]::Matches($m.Groups[1].Value, '(?i)url\(\s*(["'']?)([^)"'']+)\1\s*\)')) {
            $url = $u.Groups[2].Value.Trim()
            if ($url -eq '' -or $url -match '^(data:|#)') { continue }
            $refs += ('css url(' + $url + ')')
        }
    }
    return $refs
}

# Убирает из HTML то, что не является настоящей разметкой: комментарии и содержимое
# <script>/<style>. Нужно для проверок — иначе упоминания <body> или iframe в
# комментариях сборки считаются за реальные теги.
function Clear-HtmlProse {
    param([string]$Html)
    $text = [regex]::Replace($Html, '(?is)<!--.*?-->', '')
    $text = [regex]::Replace($text, '(?is)(<script\b[^>]*>).*?(</script>)', '$1$2')
    $text = [regex]::Replace($text, '(?is)(<style\b[^>]*>).*?(</style>)', '$1$2')
    return $text
}

# ============================================================================
#  Разбор документа
# ============================================================================

function Split-Document {
    param([string]$Html)

    $bodyM = [regex]::Match($Html, '(?is)<body\b([^>]*)>(.*?)</body>')
    if (-not $bodyM.Success) { Log-Die 'в исходнике нет блока <body>' }

    $styles = @()
    foreach ($m in [regex]::Matches($Html, '(?is)<style\b[^>]*>(.*?)</style>')) { $styles += $m.Groups[1].Value }

    $scripts = @()
    foreach ($m in [regex]::Matches($Html, '(?is)<script\b([^>]*)>(.*?)</script>')) {
        $attrs = $m.Groups[1].Value
        if ($attrs -match '(?i)\bsrc\s*=') { Log-Die "не удалось инлайнить <script src>: $attrs" }
        $typeM = [regex]::Match($attrs, '(?i)\btype\s*=\s*"([^"]*)"')
        if ($typeM.Success) {
            $t = $typeM.Groups[1].Value.ToLowerInvariant().Trim()
            if ($t -eq 'module') { Log-Die 'сборка не умеет переносить <script type="module"> в div' }
            if ($t -notmatch '(?i)^(text/javascript|application/javascript|application/ecmascript|text/ecmascript)$') {
                Log-Die "неизвестный type у скрипта: `"$t`""
            }
        }
        $scripts += $m.Groups[2].Value
    }
    if ($scripts.Count -eq 0) { Log-Die 'в исходнике нет ни одного инлайнового <script>' }

    $bodyAttrs = $bodyM.Groups[1].Value
    $clsM = [regex]::Match($bodyAttrs, '(?i)\bclass\s*=\s*"([^"]*)"')
    $bodyClass = ''
    if ($clsM.Success) { $bodyClass = $clsM.Groups[1].Value.Trim() }
    $other = ([regex]::Replace($bodyAttrs, '(?i)\s*(class|style)\s*=\s*"[^"]*"', '')).Trim()
    if ($other -ne '') { Log-Warn "атрибуты <body> перенесены не будут: $other" }

    return [pscustomobject]@{
        BodyInner = $bodyM.Groups[2].Value
        BodyClass = $bodyClass
        Styles    = $styles
        Scripts   = $scripts
        Charset   = ($Html -match '(?i)<meta[^>]+charset')
        Viewport  = ($Html -match '(?i)<meta[^>]+name\s*=\s*"viewport"')
        Title     = ([regex]::Match($Html, '(?is)<title[^>]*>(.*?)</title>')).Groups[1].Value
    }
}

# ============================================================================
#  CSS: парсер верхнего уровня и приведение селекторов к области видимости блока
# ============================================================================

function Get-CssNodes {
    param([string]$Text)
    $list = New-Object System.Collections.Generic.List[object]
    $i = 0; $n = $Text.Length; $start = 0
    while ($i -lt $n) {
        $c = $Text[$i]
        if ($c -eq '/' -and ($i + 1) -lt $n -and $Text[$i + 1] -eq '*') { $i += 2; continue }
        if ($c -eq '"' -or $c -eq "'") {
            $q = $c; $i++
            while ($i -lt $n) {
                if ($Text[$i] -eq '\') { $i += 2; continue }
                if ($Text[$i] -eq $q) { $i++; break }
                $i++
            }
            continue
        }
        if ($c -eq ';' -or $c -eq '{') {
            $prelude = $Text.Substring($start, $i - $start)
            if ($c -eq ';') {
                [void]$list.Add([pscustomobject]@{ Kind = 'statement'; Prelude = $prelude; Body = '' })
                $i++; $start = $i; continue
            }
            $i++; $bodyStart = $i; $depth = 1
            while ($i -lt $n) {
                $d = $Text[$i]
                if ($d -eq '/' -and ($i + 1) -lt $n -and $Text[$i + 1] -eq '*') {
                    $e = $Text.IndexOf('*/', $i + 2)
                    if ($e -lt 0) { $i = $n } else { $i = $e + 2 }
                    continue
                }
                if ($d -eq '"' -or $d -eq "'") {
                    $q = $d; $i++
                    while ($i -lt $n) {
                        if ($Text[$i] -eq '\') { $i += 2; continue }
                        if ($Text[$i] -eq $q) { $i++; break }
                        $i++
                    }
                    continue
                }
                if ($d -eq '{') { $depth++ }
                elseif ($d -eq '}') { $depth--; if ($depth -eq 0) { break } }
                $i++
            }
            $body = ''
            if ($i -gt $bodyStart) { $body = $Text.Substring($bodyStart, $i - $bodyStart) }
            if ($i -lt $n) { $i++ }
            $start = $i
            $kind = 'rule'
            # комментарий перед правилом не должен сбивать определение типа
            if (([regex]::Replace($prelude, '(?s)/\*.*?\*/', ' ')).TrimStart().StartsWith('@')) { $kind = 'at' }
            [void]$list.Add([pscustomobject]@{ Kind = $kind; Prelude = $prelude; Body = $body })
            continue
        }
        $i++
    }
    return $list
}

function Split-SelectorList {
    param([string]$Text)
    $parts = @()
    $buf = New-Object System.Text.StringBuilder
    $depth = 0
    for ($i = 0; $i -lt $Text.Length; $i++) {
        $c = $Text[$i]
        if ($c -eq '(' -or $c -eq '[') { $depth++ }
        elseif ($c -eq ')' -or $c -eq ']') { $depth-- }
        if ($c -eq ',' -and $depth -eq 0) { $parts += $buf.ToString(); [void]$buf.Clear(); continue }
        [void]$buf.Append($c)
    }
    if ($buf.Length -gt 0) { $parts += $buf.ToString() }
    return $parts
}

# Замена #id -> .класс по таблице id. Вручную, без MatchEvaluator: делегат
# не всегда видит переменные нужной области видимости.
function Convert-IdsInSelector {
    param([string]$Selector, [hashtable]$Map)
    $sb = New-Object System.Text.StringBuilder
    $last = 0
    foreach ($m in [regex]::Matches($Selector, '#([A-Za-z_][\w-]*)')) {
        [void]$sb.Append($Selector.Substring($last, $m.Index - $last))
        $id = $m.Groups[1].Value
        if ($Map.ContainsKey($id)) { [void]$sb.Append('.' + $IdPrefix + $id) }
        else { [void]$sb.Append($m.Value) }
        $last = $m.Index + $m.Length
    }
    [void]$sb.Append($Selector.Substring($last))
    return $sb.ToString()
}

# Один селектор -> список селекторов в области видимости блока
function Convert-CssSelector {
    param([string]$Selector, [string]$Root, [hashtable]$IdMap)

    $s = $Selector.Trim()
    if ($s -eq '') { return @() }

    # id -> класс (в разметке блока id заменены классами)
    $s = Convert-IdsInSelector -Selector $s -Map $IdMap

    # *  -> блок и всё внутри него
    if ($s -eq '*') { return @($Root, "$Root *") }

    # срезаем ведущие html / body / :root (в т.ч. цепочки вида "html body")
    $stripped = $false
    while ($true) {
        $m = [regex]::Match($s, '^\s*(?:html|body|:root)(?![\w-])\s*')
        if (-not $m.Success) { break }
        $s = $s.Substring($m.Index + $m.Length)
        $stripped = $true
    }
    $s = $s.Trim()
    if ($stripped -and $s -eq '') { return @($Root) }
    if ($stripped -and $s -eq '*') { return @("$Root *") }
    if ($s.StartsWith($Root)) { return @($s) }
    return @("$Root $s")
}

function Remove-CssDeclarations {
    param([string]$Body, [string[]]$Props)
    $saved = New-Object System.Collections.Generic.List[string]
    $marks = New-Object System.Collections.Generic.List[string]
    $text = ''
    $last = 0
    # комментарии прячем в заглушки: «;» внутри комментария не должна рвать объявление
    foreach ($m in [regex]::Matches($Body, '(?s)/\*.*?\*/')) {
        $text += $Body.Substring($last, $m.Index - $last)
        $mark = '@' + $saved.Count + '@'
        $text += $mark
        [void]$saved.Add($m.Value)
        [void]$marks.Add($mark)
        $last = $m.Index + $m.Length
    }
    $text += $Body.Substring($last)

    $keep = New-Object System.Collections.Generic.List[string]
    foreach ($decl in ($text -split ';')) {
        $t = $decl.Trim()
        if ($t -eq '') { continue }
        $drop = $false
        foreach ($p in $Props) {
            if ($t -match ('^' + [regex]::Escape($p) + '\s*:')) { $drop = $true; break }
        }
        if (-not $drop) { [void]$keep.Add($t.TrimEnd(';')) }
    }
    $out = ''
    foreach ($k in $keep) { $out += $k + ";`n" }
    for ($i = 0; $i -lt $saved.Count; $i++) { $out = $out.Replace($marks[$i], $saved[$i]) }
    return $out
}

function Convert-CssForEmbed {
    param(
        [string]$Css,
        [string]$Root,
        [hashtable]$IdMap,
        [int]$Indent = 0
    )
    $pad = ' ' * $Indent
    $sb = New-Object System.Text.StringBuilder

    foreach ($node in (Get-CssNodes $Css)) {

        if ($node.Kind -eq 'statement') {
            $pre = $node.Prelude.Trim()
            if ($pre -eq '') { continue }
            [void]$sb.AppendLine($pad + $pre + ';')
            continue
        }

        if ($node.Kind -eq 'at') {
            $pre = $node.Prelude.Trim()
            $atName = ([regex]::Replace($pre, '(?s)/\*.*?\*/', ' ')).Trim()
            $name = ([regex]::Match($atName, '^@([\w-]+)')).Groups[1].Value.ToLowerInvariant()
            if (@('media', 'supports', 'container', 'document', 'layer') -contains $name) {
                [void]$sb.AppendLine($pad + $pre + ' {')
                [void]$sb.Append((Convert-CssForEmbed -Css $node.Body -Root $Root -IdMap $IdMap -Indent ($Indent + 2)))
                [void]$sb.AppendLine($pad + '}')
                continue
            }
            if ($name -eq 'keyframes') {
                Log-Warn ('в блоке остаётся @keyframes ' + ($pre -replace '^@keyframes\s+', '') + ' — имя может столкнуться с анимацией хост-страницы')
            }
            if ($name -eq 'import') { Log-Warn '@import в CSS блока не работает после встройки — ресурсы нужно инлайнить' }
            [void]$sb.AppendLine($pad + $pre + ' {' + $node.Body + '}')
            continue
        }

        # обычное правило
        $comments = @([regex]::Matches($node.Prelude, '(?s)/\*.*?\*/') | ForEach-Object { $_.Value })
        $selectorText = [regex]::Replace($node.Prelude, '(?s)/\*.*?\*/', ' ')
        if ($selectorText.Trim() -eq '') { continue }

        $converted = New-Object System.Collections.Generic.List[string]
        $rootOnly = $true
        foreach ($sel in (Split-SelectorList $selectorText)) {
            foreach ($c in (Convert-CssSelector -Selector $sel -Root $Root -IdMap $IdMap)) {
                if (-not ($converted -contains $c)) { [void]$converted.Add($c) }
                if ($c -ne $Root -and $c -ne "$Root *") { $rootOnly = $false }
            }
        }
        if ($converted.Count -eq 0) { continue }

        $decls = $node.Body
        if ($rootOnly -and $RootDropProps.Count -gt 0) {
            $decls = Remove-CssDeclarations -Body $decls -Props $RootDropProps
        }

        foreach ($cm in $comments) { [void]$sb.AppendLine($pad + $cm) }
        [void]$sb.AppendLine($pad + ($converted -join ', ') + ' {')
        foreach ($line in (Format-CssDeclarations -Text $decls)) {
            [void]$sb.AppendLine($pad + '  ' + $line)
        }
        [void]$sb.AppendLine($pad + '}')
    }

    return $sb.ToString()
}

function Format-CssDeclarations {
    param([string]$Text)
    $lines = @()
    foreach ($l in ((To-Lf $Text) -split "`n")) {
        if ($l.Trim() -eq '') { continue }
        $lines += $l.Trim()
    }
    return $lines
}

function Test-CssScoped {
    param([string]$Css, [string[]]$Roots)
    $bad = @()
    foreach ($node in (Get-CssNodes $Css)) {
        if ($node.Kind -eq 'at') {
            $atName = ([regex]::Replace($node.Prelude, '(?s)/\*.*?\*/', ' ')).Trim()
            $name = ([regex]::Match($atName, '^@([\w-]+)')).Groups[1].Value.ToLowerInvariant()
            if (@('media', 'supports', 'container', 'document', 'layer') -contains $name) {
                $bad += (Test-CssScoped -Css $node.Body -Roots $Roots)
            }
            continue
        }
        if ($node.Kind -ne 'rule') { continue }
        $selectorText = [regex]::Replace($node.Prelude, '(?s)/\*.*?\*/', ' ')
        foreach ($sel in (Split-SelectorList $selectorText)) {
            $t = $sel.Trim()
            if ($t -eq '') { continue }
            $ok = $false
            foreach ($r in $Roots) { if ($t.StartsWith($r)) { $ok = $true; break } }
            if (-not $ok) { $bad += $t }
        }
    }
    return $bad
}

# ============================================================================
#  Разметка встраиваемого блока
# ============================================================================

function Get-EmbedFragment {
    param([string]$BodyInner, [hashtable]$IdMap)

    # скрипты вынимаем: их соберём в один изолированный <script>
    $frag = [regex]::Replace($BodyInner, '(?is)<script\b[^>]*>.*?</script>', '')

    $frag = [regex]::Replace($frag, '(?is)<([a-zA-Z][\w-]*)((?:[^>"'']|"[^"]*"|''[^'']*'')*)>', {
            param($m)
            $tag = $m.Groups[1].Value
            $attrs = $m.Groups[2].Value
            $idM = [regex]::Match($attrs, '(?i)\s+id\s*=\s*"([^"]*)"')
            if (-not $idM.Success) { return $m.Value }
            $id = $idM.Groups[1].Value.Trim()
            if (-not $id) { return $m.Value }
            $cls = $IdPrefix + $id
            $attrs2 = $attrs.Remove($idM.Index, $idM.Length)
            $clsM = [regex]::Match($attrs2, '(?i)\s+class\s*=\s*"([^"]*)"')
            if ($clsM.Success) {
                $merged = ($clsM.Groups[1].Value.Trim() + ' ' + $cls).Trim()
                $attrs2 = $attrs2.Remove($clsM.Index, $clsM.Length).Insert($clsM.Index, ' class="' + $merged + '"')
            }
            else {
                $attrs2 = $attrs2.TrimEnd() + ' class="' + $cls + '"'
            }
            return '<' + $tag + $attrs2 + '>'
        })

    return $frag.Trim()
}

function Register-FragmentIds {
    param([string]$BodyInner, [hashtable]$IdMap)
    foreach ($m in [regex]::Matches($BodyInner, '(?is)<[a-zA-Z][\w-]*[^>]*>')) {
        $idM = [regex]::Match($m.Value, '(?i)\sid\s*=\s*"([^"]+)"')
        if ($idM.Success) {
            $id = $idM.Groups[1].Value.Trim()
            if ($IdMap.ContainsKey($id)) { Log-Warn "в разметке повторяется id=`"$id`"" ; continue }
            $IdMap[$id] = '.' + $IdPrefix + $id
            # ссылки на id, которые сборка не умеет переписать
            foreach ($attr in @('for', 'aria-labelledby', 'aria-controls', 'aria-describedby')) {
                if ($m.Value -match ('(?i)\b' + $attr + '\s*=\s*"[^"]*\b' + [regex]::Escape($id) + '\b')) {
                    Log-Warn "атрибут $attr ссылается на id=`"$id`", который сборка заменяет классом — проверьте встраиваемый блок"
                }
            }
        }
    }
    if ([regex]::IsMatch($BodyInner, '(?i)href\s*=\s*"#')) {
        Log-Warn 'в разметке есть якорные ссылки href="#..." — после встройки id заменены, якорь не сработает'
    }
}

function Add-Indent2 {
    param([string]$Text)
    $out = @()
    foreach ($l in ((To-Lf $Text) -split "`n")) {
        if ($l.Trim() -eq '') { $out += '' } else { $out += ('  ' + $l) }
    }
    return ($out -join "`n")
}

# ============================================================================
#  JS: изолированная обёртка блока
# ============================================================================

$EmbedPrologue = @'
/* ==========================================================================
   СНЕЖНЫЕ ПЯТНАШКИ · встраиваемый блок  ·  сборка __BUILD__
   Самодостаточный <div>: стили приписаны к классу корня, id заменены
   классами, document/window подменены песочницей этого блока.
   Лицензия GNU AGPL v3, (c) 2026 Serg2DFX.
   ========================================================================== */
(function (spDoc, spWin) {
  var ROOT_CLASS = '__ROOT_CLASS__';
  var API_KEY = '__API_KEY__';
  var BUILD = '__BUILD__';
  var IDMAP = __IDMAP__;

  /* ---------- 1. ищем свой корневой <div> ---------- */
  var selfScript = spDoc.currentScript;
  if (!selfScript) {
    var allScripts = spDoc.getElementsByTagName('script');
    if (allScripts && allScripts.length) selfScript = allScripts[allScripts.length - 1];
  }
  var root = null, walk = selfScript;
  while (walk && walk.nodeType === 1) {
    if (walk.classList && walk.classList.contains(ROOT_CLASS)) { root = walk; break; }
    walk = walk.parentNode;
  }
  if (!root && selfScript && selfScript.closest) root = selfScript.closest('.' + ROOT_CLASS);
  if (!root) root = spDoc.querySelector('.' + ROOT_CLASS);
  if (!root || root.nodeType !== 1) return;
  if (root[API_KEY]) return;                       // этот блок уже запущен

  /* ---------- 2. клавиатура только когда блок в фокусе ---------- */
  function inBlock() {
    try {
      var a = spDoc.activeElement;
      if (!a || a.nodeType !== 1) return false;
      if (a === root) return true;
      if (root.contains) return root.contains(a);
      return !!(a.compareDocumentPosition(root) & 16);
    } catch (e) { return false; }
  }
  var running = true;
  var listeners = [];
  function on(target, type, fn, opts) {
    if (!target || !target.addEventListener || typeof fn !== 'function') return;
    try { target.addEventListener(type, fn, opts); listeners.push([target, type, fn, opts]); } catch (e) {}
  }
  function keyGated(fn) {
    return function (ev) { if (!running || !inBlock()) return; return fn(ev); };
  }

  /* ---------- 3. поиск элементов — только внутри блока ---------- */
  function remap(sel) {
    if (sel == null) return '';
    return String(sel).replace(/#([A-Za-z_][\w-]*)/g, function (m, id) {
      return Object.prototype.hasOwnProperty.call(IDMAP, id) ? IDMAP[id] : m;
    });
  }
  function one(sel, ctx) {
    var base = (ctx && ctx.querySelector) ? ctx : root;
    try { return base.querySelector(remap(sel)); } catch (e) { return null; }
  }
  function many(sel, ctx) {
    var base = (ctx && ctx.querySelectorAll) ? ctx : root;
    try { return base.querySelectorAll(remap(sel)); } catch (e) { return []; }
  }

  /* ---------- 4. песочницы document и window ---------- */
  var docApi = {
    createElement: function (tag) { return spDoc.createElement(tag); },
    createElementNS: function (ns, tag) { return spDoc.createElementNS(ns, tag); },
    createDocumentFragment: function () { return spDoc.createDocumentFragment(); },
    createTextNode: function (text) { return spDoc.createTextNode(text); },
    getElementById: function (id) { return one('#' + id); },
    querySelector: function (sel, ctx) { return one(sel, ctx); },
    querySelectorAll: function (sel, ctx) { return many(sel, ctx); },
    addEventListener: function (type, fn, opts) {
      on(spDoc, type, /^(key|input|change|select|wheel|touch)/.test(String(type)) ? keyGated(fn) : fn, opts);
    },
    removeEventListener: function () {},
    hasFocus: function () {
      try { return (spDoc.hasFocus ? spDoc.hasFocus() : true) && inBlock(); } catch (e) { return inBlock(); }
    },
    get activeElement() { return inBlock() ? spDoc.activeElement : null; },
    get body() { return root; },
    get head() { return spDoc.head; },
    get documentElement() { return spDoc.documentElement; },
    get title() { try { return spDoc.title; } catch (e) { return ''; } },
    set title(value) { /* заголовок вкладки чужой страницы не трогаем */ }
  };
  function rafWrap(cb) {
    if (!running || typeof cb !== 'function') return 0;
    return spWin.requestAnimationFrame(function (ts) { if (!running) return; return cb(ts); });
  }
  var winApi = {
    AudioContext: spWin.AudioContext,
    webkitAudioContext: spWin.webkitAudioContext,
    addEventListener: function (type, fn, opts) {
      if (type === 'keydown' || type === 'keypress') { on(spDoc, type, keyGated(fn), opts); return; }
      on(spWin, type, fn, opts);
    },
    removeEventListener: function (type, fn, opts) {
      try { spWin.removeEventListener(type, fn, opts); } catch (e) {}
      try { spDoc.removeEventListener(type, fn, opts); } catch (e2) {}
    },
    requestAnimationFrame: rafWrap,
    cancelAnimationFrame: function (id) { try { spWin.cancelAnimationFrame(id); } catch (e) {} }
  };
  function sandbox(api, real) {
    if (typeof Proxy !== 'function') return api;      // очень старые браузеры: только известное
    return new Proxy(api, {
      get: function (t, p) {
        if (p in t) return t[p];
        var v = real[p];
        if (typeof v === 'function') return v.bind(real);
        return v;
      },
      set: function (t, p, v) { t[p] = v; return true; }
    });
  }
  var document = sandbox(docApi, spDoc);
  var window = sandbox(winApi, spWin);
  winApi.document = document;
  var requestAnimationFrame = rafWrap;
  var cancelAnimationFrame = winApi.cancelAnimationFrame;

'@

$EmbedEpilogue = @'

  /* ---------- 5. мини-API встраиваемого блока ---------- */
  root[API_KEY] = {
    version: BUILD,
    element: root,
    destroy: function () {
      running = false;
      for (var i = 0; i < listeners.length; i++) {
        try { listeners[i][0].removeEventListener(listeners[i][1], listeners[i][2], listeners[i][3]); } catch (e) {}
      }
      listeners.length = 0;
      try { keys.l = 0; keys.r = 0; keys.u = 0; keys.d = 0; } catch (e2) {}
      try { if (AC && AC.close) AC.close(); } catch (e3) {}
      try { root.removeAttribute('data-sp-ready'); } catch (e4) {}
      try { delete root[API_KEY]; } catch (e5) { root[API_KEY] = null; }
    },
    restart: function () { try { resetGame(); } catch (e) {} },
    play: function () { try { action(); } catch (e) {} }
  };
  try { root.setAttribute('data-sp-ready', BUILD); } catch (e) {}
})(document, window);
'@

function New-EmbedScript {
    param([string[]]$Scripts, [string]$Root, [string]$BuildId, [hashtable]$IdMap)

    $mapItems = @()
    foreach ($k in ($IdMap.Keys | Sort-Object)) { $mapItems += ('    ' + (ConvertTo-JsonProp $k) + ': ' + (ConvertTo-JsonProp $IdMap[$k])) }
    $idMapJs = '{' + "`n" + ($mapItems -join ",`n") + "`n  }"

    $body = New-Object System.Text.StringBuilder
    $n = 0
    foreach ($s in $Scripts) {
        $n++
        [void]$body.AppendLine('')
        [void]$body.AppendLine("/* ---------- код игры: блок $n из исходника ---------- */")
        [void]$body.AppendLine((To-Lf $s).Trim())
    }

    $head = $EmbedPrologue.Replace('__ROOT_CLASS__', $Root).Replace('__API_KEY__', $ApiKey).Replace('__BUILD__', $BuildId).Replace('__IDMAP__', $idMapJs)
    return ($head + ($body.ToString().TrimEnd("`n")) + "`n`n" + $EmbedEpilogue.TrimStart("`n"))
}

function ConvertTo-JsonProp {
    param([string]$Value)
    $escaped = $Value.Replace('\', '\\').Replace('"', '\"')
    return ('"' + $escaped + '"')
}

# ============================================================================
#  Сборка
# ============================================================================

$ScriptDir = $PSScriptRoot
if (-not $ScriptDir) { $ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path }
if (-not $Source) { $Source = Join-Path $ScriptDir 'game.html' }
if (-not (Test-Path -LiteralPath $Source)) { Log-Die "нет исходника: `"$Source`"" }
$Source = (Resolve-Path -LiteralPath $Source).Path
$SourceDir = Split-Path -Parent $Source
if (-not $OutDir) { $OutDir = Join-Path $ScriptDir '.build' }
if (-not (Test-Path -LiteralPath $OutDir)) { [void](New-Item -ItemType Directory -Path $OutDir -Force) }
$OutDir = (Resolve-Path -LiteralPath $OutDir).Path

$srcRaw = To-Lf (Read-Text $Source)
$srcHash = (Get-FileHash -LiteralPath $Source -Algorithm SHA256).Hash
$BuildId = (Get-Date).ToUniversalTime().ToString('yyyy-MM-dd HH:mm') + ' UTC · ' + $srcHash.Substring(0, 8)

Write-Host ''
Write-Host 'Снежные пятнашки — сборка' -ForegroundColor White
Write-Host ("  исходник : {0}  ({1})" -f $Source, (Kb-Of (Size-Of $Source)))
Write-Host ("  результат: {0}" -f $OutDir)

Log-Step '1. Инлайн локальных ресурсов'
$html = Resolve-LocalAssets -Html $srcRaw -BaseDir $SourceDir
if ($script:Inlined -gt 0) { Write-Host "  встроено локальных файлов: $($script:Inlined)" } else { Write-Host '  внешних локальных файлов нет — исходник уже самодостаточен' }

Log-Step '2. Разбор исходника'
$doc = Split-Document $html
Write-Host ("  таблиц стилей: {0} · инлайновых скриптов: {1} · заголовок: {2}" -f $doc.Styles.Count, $doc.Scripts.Count, $doc.Title)

# ----------------------------------------------------------------------------
#  3. Самодостаточная страница
# ----------------------------------------------------------------------------
Log-Step '3. Самодостаточная страница game.html'

$stamp = "<!-- Собрано build.ps1 " + $BuildId + " из " + (Split-Path -Leaf $Source) + " -->"
$standalone = $html
$doMatch = [regex]::Match($standalone, '(?is)<!doctype[^>]*>')
if ($doMatch.Success) {
    $at = $doMatch.Index + $doMatch.Length
    $standalone = $standalone.Insert($at, "`n" + $stamp)
}
else {
    $standalone = '<!DOCTYPE html>' + "`n" + $stamp + "`n" + $standalone
    Log-Warn 'в исходнике нет <!DOCTYPE html> — добавлен сборкой'
}
$noscript = '<noscript><p style="color:#dfe9f8;margin:8px 0;font:14px/1.4 system-ui,sans-serif">Снежным пятнашкам нужен JavaScript: включите его, чтобы играть.</p></noscript>'
if ($standalone -notmatch '(?i)<noscript') {
    $standalone = $standalone.Replace('</body>', ($noscript + "`n") + '</body>')
}

$standalonePath = Join-Path $OutDir 'game.html'
Write-Text -Path $standalonePath -Text ($standalone -replace "`r`n", "`n")
Write-Host ("  готово: {0}  ({1})" -f (Split-Path -Leaf $standalonePath), (Kb-Of (Size-Of $standalonePath)))

if (-not $NoIndex) {
    $indexPath = Join-Path $OutDir 'index.html'
    Write-Text -Path $indexPath -Text $standalone
    Write-Host '  готово: index.html (копия — для itch.io / GitHub Pages)'
}

# ----------------------------------------------------------------------------
#  4. Самодостаточный div для встройки
# ----------------------------------------------------------------------------
Log-Step '4. Встраиваемый div'

$IdMap = @{}
Register-FragmentIds -BodyInner $doc.BodyInner -IdMap $IdMap
Write-Host ("  id, заменённые классами: {0}" -f (($IdMap.Keys | Sort-Object) -join ', '))

$cssSource = ($doc.Styles -join "`n")
$scopedCss = Convert-CssForEmbed -Css $cssSource -Root ('.' + $RootClass) -IdMap $IdMap
foreach ($fix in $EmbedValueFixes) {
    $scopedCss = [regex]::Replace($scopedCss, $fix.Find, $fix.Replace.Replace('$', '$$'))
}
$shellCss = @'
/* --- обвязка блока: добавлена сборкой --- */
/* Корень блока ведёт себя как чистая страница: наследуемые свойства, которые
   в standalone приходят от <body> по умолчанию, здесь закреплены явно —
   иначе хост-страница со своими font/line-height/text-align меняет вид игры. */
.__ROOT_CLASS__ {
  max-width: 100%;
  isolation: isolate;
  font-size: medium;
  font-style: normal;
  font-weight: normal;
  line-height: normal;
  letter-spacing: normal;
  word-spacing: normal;
  text-align: start;
  text-indent: 0;
  text-transform: none;
  white-space: normal;
}
/* Щит для элементов внутри блока: игра задаёт цвет и шрифт наследованием от
  корня, а рамку и фон рисует только там, где им положено быть. Селекторы самой
  игры (класс + тег) конкретнее этого правила и всегда перебивают его. */
.__ROOT_CLASS__ * {
  max-width: 100%;
  color: inherit;
  font-family: inherit;
  font-style: normal;
  border: 0;
  background: transparent;
}
'@
$shellCss = $shellCss.Replace('__ROOT_CLASS__', $RootClass)
$scopedCss = $scopedCss.TrimEnd("`n") + "`n" + $shellCss

$fragment = Get-EmbedFragment -BodyInner $doc.BodyInner -IdMap $IdMap
$embedJs = New-EmbedScript -Scripts $doc.Scripts -Root $RootClass -BuildId $BuildId -IdMap $IdMap

$banner = @'
<!-- ==========================================================================
     СНЕЖНЫЕ ПЯТНАШКИ · самодостаточный блок для встройки  ·  сборка __BUILD__
     Собран из __SOURCE__ build.ps1. Лицензия GNU AGPL v3, (c) 2026 Serg2DFX.

     КАК ВСТРОИТЬ
       1. Скопируйте ВЕСЬ блок <div class="__ROOT_CLASS__"> ... </div> внутрь
          <body> своей страницы. Стили и скрипты уже внутри — ничего дополнительно
          подключать не нужно (шрифты, картинки и звук в игре рисуются/синтезируются
          кодом, внешних файлов нет).
       2. Размер задаётся шириной контейнера: блок тянется до ширины родителя,
          максимум 880px.  <div style="max-width:520px"> ... блок ... </div>
       3. Блок можно вставить на страницу несколько раз — экземпляры независимы
          (рекорд, звук и язык при этом общие: они в localStorage).
       4. Клавиатура слушается только когда блок в фокусе — кликните по игре.
          Стрелки/Пробел не мешают прокручивать страницу хоста.
       5. Управление из кода страницы:
             var g = document.querySelector('.__ROOT_CLASS__')['__API_KEY__'];
             g.play(); g.restart(); g.destroy();
       6. Нужна полная изоляция (жёсткая CSP, песочница, чужой конструктор страниц) —
          встраивайте <iframe src="game.html"> вместо этого блока.
     ========================================================================== -->
'@
$banner = $banner.Replace('__BUILD__', $BuildId).Replace('__SOURCE__', (Split-Path -Leaf $Source)).Replace('__ROOT_CLASS__', $RootClass).Replace('__API_KEY__', $ApiKey)

$divBlock = $banner.TrimEnd("`n") + "`n" +
'<div class="' + $RootClass + '" data-sp="block">' + "`n" +
'  <style>' + "`n" + (Add-Indent2 $scopedCss) + "`n" + '  </style>' + "`n" +
(Add-Indent2 $fragment) + "`n" +
'  <noscript><p style="color:#dfe9f8;margin:8px 0;font:14px/1.4 system-ui,sans-serif">Снежным пятнашкам нужен JavaScript: включите его, чтобы играть.</p></noscript>' + "`n" +
'  <script>' + "`n" + $embedJs + "`n" + '  </script>' + "`n" +
'</div>' + "`n"

$divPath = Join-Path $OutDir 'game.div.html'
Write-Text -Path $divPath -Text $divBlock
Write-Host ("  готово: {0}  ({1})" -f (Split-Path -Leaf $divPath), (Kb-Of (Size-Of $divPath)))

# ----------------------------------------------------------------------------
#  5. Карточка-встройка: описание слева, миниатюра-ссылка справа
# ----------------------------------------------------------------------------
$cardPath = Join-Path $OutDir 'game.card.html'
if (-not $NoCard) {
    Log-Step '5. Карточка-встройка game.card.html'

    $CardCss = @'
/* ===== карточка «описание + миниатюра»: стили, добавленные сборкой ===== */
/* Щит: карточка не наследует шрифты, отступы и рамки чужой страницы и сама
   ничего ей не отдаёт — все селекторы начинаются с .sp-card. */
.sp-card {
  position: relative; display: block; box-sizing: border-box;
  max-width: 1000px; margin: 24px auto; padding: clamp(16px, 3.2vw, 30px);
  container-type: inline-size; container-name: spcard;
  border: 1px solid #24406b; border-radius: 20px; isolation: isolate;
  background: radial-gradient(700px 320px at 88% -30%, #1c3355, transparent 70%),
              linear-gradient(160deg, #16283f 0%, #0b1729 58%, #071021 100%);
  color: #dfe9f8; box-shadow: 0 22px 60px rgba(4,10,22,.30);
  font-family: system-ui, -apple-system, "Segoe UI", Roboto, Arial, sans-serif;
  font-size: 16px; line-height: 1.55; font-weight: 400; font-style: normal;
  text-align: left; text-indent: 0; text-transform: none;
  letter-spacing: normal; word-spacing: normal; white-space: normal;
}
.sp-card * { box-sizing: border-box; margin: 0; padding: 0; border: 0; background: transparent; color: inherit; font-family: inherit; font-style: normal; font-size: inherit; font-weight: inherit; text-align: inherit; text-transform: none; max-width: 100%; }
.sp-card b { font-weight: 700; }
.sp-card [hidden] { display: none !important; }
.sp-card__body { display: flex; flex-wrap: wrap; align-items: center; gap: clamp(16px, 3vw, 30px); }
.sp-card__text { flex: 1 1 360px; min-width: 250px; }
.sp-card__media { flex: 0 1 440px; min-width: 260px; }
.sp-card__title { margin-bottom: 6px; font-size: clamp(24px, 4.4vw, 34px); font-weight: 800; line-height: 1.12; letter-spacing: .01em; color: #dfe9f8; }
.sp-card__flake { color: #6fa5ff; }
.sp-card__sub { margin-bottom: 14px; font-size: clamp(14px, 2.4vw, 16.5px); color: #8fb0d8; }
.sp-card__lead { margin-bottom: 14px; font-size: 15px; color: #cfe0f5; }
.sp-card__lead b { color: #ffd23f; font-weight: 700; }
.sp-card__list { margin-bottom: 16px; display: grid; gap: 8px; list-style: none; }
.sp-card__list li { position: relative; padding-left: 22px; font-size: 14.5px; color: #c3d7f0; list-style: none; }
.sp-card__list li::before { content: "❄"; position: absolute; left: 0; top: 1px; font-size: 11px; color: #4f86d6; }
.sp-card__list b { color: #dfe9f8; font-weight: 600; }
.sp-card__keys { margin-bottom: 14px; font-size: 13px; color: #7d9cc4; }
.sp-card__keys b { padding: 1px 6px; border-radius: 6px; background: rgba(53,80,122,.38); color: #b9d2f2; font-family: ui-monospace, Consolas, "Courier New", monospace; font-size: 12.5px; font-weight: 600; }
.sp-card__tags { display: flex; flex-wrap: wrap; gap: 6px; margin-bottom: 18px; }
.sp-card__tags span { padding: 4px 10px; border: 1px solid #35507a; border-radius: 999px; background: rgba(22,40,63,.6); font-size: 12px; color: #9fc0e8; }
.sp-card__actions { display: flex; flex-wrap: wrap; align-items: center; gap: 14px; }
.sp-card__cta { cursor: pointer; padding: 13px 22px; border-radius: 12px; background: #e0562e; color: #fff; font-size: 15px; font-weight: 700; line-height: 1; text-decoration: none; box-shadow: 0 8px 22px rgba(224,86,46,.32); transition: transform .15s, background .15s; }
.sp-card__cta:hover { background: #f0663e; transform: translateY(-1px); }
.sp-card__cta:focus-visible { outline: 2px solid #ffd23f; outline-offset: 3px; }
.sp-card__link { font-size: 14px; color: #9fdcff; text-decoration: underline; text-underline-offset: 3px; }
.sp-card__link:hover { color: #cfeaff; }
.sp-card__thumb { position: relative; display: block; width: 100%; aspect-ratio: 16 / 9; overflow: hidden; cursor: pointer; border-radius: 14px; background: #0d1830; text-decoration: none; box-shadow: inset 0 0 0 1px #35507a, 0 12px 30px rgba(4,10,22,.45); transition: transform .18s, box-shadow .18s; }
.sp-card__thumb:hover { transform: translateY(-2px); box-shadow: inset 0 0 0 1px #4a6a94, 0 16px 36px rgba(4,10,22,.55); }
.sp-card__thumb:focus-visible { outline: 2px solid #ffd23f; outline-offset: 3px; }
.sp-card__img { display: block; width: 100%; height: 100%; object-fit: cover; image-rendering: pixelated; image-rendering: crisp-edges; }
.sp-card__noimg { display: grid; place-items: center; width: 100%; height: 100%; font-size: 64px; color: #35507a; }
.sp-card__veil { position: absolute; left: 0; right: 0; bottom: 0; height: 46%; background: linear-gradient(180deg, rgba(6,12,26,0), rgba(6,12,26,.72)); }
.sp-card__play { position: absolute; left: 50%; top: 50%; display: grid; place-items: center; width: 62px; height: 62px; margin: -31px 0 0 -31px; border-radius: 50%; background: rgba(224,86,46,.95); color: #fff; font-size: 22px; line-height: 1; padding-left: 4px; box-shadow: 0 0 0 6px rgba(224,86,46,.18), 0 10px 24px rgba(4,10,22,.5); transition: transform .18s; }
.sp-card__thumb:hover .sp-card__play { transform: scale(1.07); }
.sp-card__cap { position: absolute; left: 12px; bottom: 10px; padding: 4px 10px; border-radius: 8px; background: rgba(9,17,32,.72); font-size: 12px; color: #cfe0f5; }
.sp-card__gh { cursor: pointer; padding: 12px 18px; border-radius: 12px; background: rgba(53,80,122,.38); color: #cfe0f5; font-size: 14px; font-weight: 600; line-height: 1; text-decoration: none; transition: background .15s, transform .15s; }
.sp-card__gh:hover { background: rgba(53,80,122,.66); color: #fff; transform: translateY(-1px); }
.sp-card__gh:focus-visible { outline: 2px solid #ffd23f; outline-offset: 3px; }
.sp-card__src { margin-top: 14px; font-size: 12.5px; color: #7d9cc4; }
.sp-card__src a { color: #9fdcff; text-decoration: underline; text-underline-offset: 2px; }
/* колонки складываются по ширине контейнера, а не окна — карточка живёт в любой колонке */
@container spcard (max-width: 620px) {
  .sp-card__body { gap: 20px; }
  .sp-card__media { order: -1; flex-basis: 100%; }
  .sp-card__text { flex-basis: 100%; }
}
@media (max-width: 640px) { .sp-card__media { order: -1; flex-basis: 100%; } }
@media (prefers-reduced-motion: no-preference) { .sp-card__play { animation: sp-card-pulse 2.8s ease-in-out infinite; } }
@keyframes sp-card-pulse {
  0%, 100% { box-shadow: 0 0 0 6px rgba(224,86,46,.18), 0 10px 24px rgba(4,10,22,.5); }
  50% { box-shadow: 0 0 0 14px rgba(224,86,46,0), 0 10px 24px rgba(4,10,22,.5); }
}
'@

    $CardHtmlRu = @'
  <div class="sp-card__body">
    <div class="sp-card__text">
      <h2 class="sp-card__title">Снежные пятнашки <span class="sp-card__flake">❄</span></h2>
      <p class="sp-card__sub">Зимние пиксельные салки в духе старых приставок — в одном HTML-файле</p>
      <p class="sp-card__lead">Ты начинаешь водящим: догони одного из трёх ребят, и водить станет он. Продержись <b>5 минут</b> — победа. Потеряешь все три варежки — игра окончена.</p>
      <ul class="sp-card__list">
        <li><b>Салки и снежки.</b> Осалил +1, заморозил водящего снежком +1, боты осалили друг друга +1, попали в тебя −1</li>
        <li><b>Живой двор.</b> В сугробах вязнешь, на льду скользишь, ёлки и снеговики — укрытия и препятствия</li>
        <li><b>Боты с характером.</b> Убегают, объезжают препятствия, кидаются снежками и ускоряются с твоим счётом</li>
        <li><b>Всё нарисовано кодом.</b> Пиксель-арт 320×180, свой шрифт с кириллицей, звук синтезирует WebAudio — ни одного файла</li>
        <li><b>RU / EN, 0.5X / 1X / 2X.</b> На телефоне — экранный джойстик и кнопка броска ❄</li>
      </ul>
      <p class="sp-card__keys"><b>↑←↓→</b> или <b>WASD</b> — бег · <b>Пробел</b> — снежок · <b>Enter</b> — старт · <b>P</b> — пауза · <b>M</b> — звук · <b>R</b> — заново</p>
      <div class="sp-card__tags"><span>RU / EN</span><span>GNU AGPL v3</span></div>
      <div class="sp-card__actions">
        <a class="sp-card__cta" href="__GAMEURL__" target="_blank" rel="noopener">▶ Играть</a>
        <a class="sp-card__gh" href="__GITHUB__" target="_blank" rel="noopener">GitHub ↗</a>
      </div>
      <p class="sp-card__src">Игра и исходники: <a href="__GAMEURL__" target="_blank" rel="noopener">2dfx.ru/snezhki</a> · <a href="__GITHUB__" target="_blank" rel="noopener">github.com/Serg2DFX/IndieGames</a></p>
    </div>
    <div class="sp-card__media">
      <a class="sp-card__thumb" href="__GAMEURL__" target="_blank" rel="noopener" aria-label="Открыть игру «Снежные пятнашки» на 2dfx.ru">
__IMGHTML__
        <span class="sp-card__veil" aria-hidden="true"></span>
        <span class="sp-card__play" aria-hidden="true">▶</span>
        <span class="sp-card__cap">играть на 2dfx.ru ↗</span>
      </a>
    </div>
  </div>
'@

    $CardHtmlEn = @'
  <div class="sp-card__body">
    <div class="sp-card__text">
      <h2 class="sp-card__title">Snow Tag <span class="sp-card__flake">❄</span></h2>
      <p class="sp-card__sub">Winter pixel-art tag in the spirit of classic consoles — in one HTML file</p>
      <p class="sp-card__lead">You start as the chaser: catch one of three kids, and they take over. Survive <b>5 minutes</b> to win; lose all three mittens and it is game over.</p>
      <ul class="sp-card__list">
        <li><b>Tag and snowballs.</b> Tag +1, freeze the chaser +1, bots tag each other +1, getting hit −1</li>
        <li><b>Living yard.</b> Snowdrifts slow you down, ice makes you slide, trees and snowmen block the way</li>
        <li><b>Bots with character.</b> They flee, steer around obstacles, throw snowballs and speed up as your score grows</li>
        <li><b>All drawn by code.</b> 320×180 pixel art, custom Cyrillic font, WebAudio chiptune — not a single asset file</li>
        <li><b>RU / EN, 0.5X / 1X / 2X.</b> On phones: on-screen d-pad and a throw ❄ button</li>
      </ul>
      <p class="sp-card__keys"><b>↑←↓→</b> or <b>WASD</b> run · <b>Space</b> snowball · <b>Enter</b> start · <b>P</b> pause · <b>M</b> sound · <b>R</b> restart</p>
      <div class="sp-card__tags"><span>RU / EN</span><span>GNU AGPL v3</span></div>
      <div class="sp-card__actions">
        <a class="sp-card__cta" href="__GAMEURL__" target="_blank" rel="noopener">▶ Play</a>
        <a class="sp-card__gh" href="__GITHUB__" target="_blank" rel="noopener">GitHub ↗</a>
      </div>
      <p class="sp-card__src">Game and source code: <a href="__GAMEURL__" target="_blank" rel="noopener">2dfx.ru/snezhki</a> · <a href="__GITHUB__" target="_blank" rel="noopener">github.com/Serg2DFX/IndieGames</a></p>
    </div>
    <div class="sp-card__media">
      <a class="sp-card__thumb" href="__GAMEURL__" target="_blank" rel="noopener" aria-label="Play Snow Tag on 2dfx.ru">
__IMGHTML__
        <span class="sp-card__veil" aria-hidden="true"></span>
        <span class="sp-card__play" aria-hidden="true">▶</span>
        <span class="sp-card__cap">play on 2dfx.ru ↗</span>
      </a>
    </div>
  </div>
'@

    $CardAlt = if ($CardLang -eq 'en') { 'Snow Tag gameplay: a snowy yard with trees, snowmen, ice patches and four kids' } else { 'Кадр игры «Снежные пятнашки»: снежный двор с ёлками, снеговиками, льдом и четырьмя детьми' }

    # миниатюра: реальный кадр игры, зашитый в data: URI (иначе блок не самодостаточен)
    $previewPath = $Preview
    if (-not $previewPath) { $previewPath = Join-Path $SourceDir 'assets/preview.png' }
    $imgHtml = ''
    if (Test-Path -LiteralPath $previewPath) {
        $b64 = [System.Convert]::ToBase64String([System.IO.File]::ReadAllBytes($previewPath))
        $imgHtml = '        <img class="sp-card__img" src="data:image/png;base64,' + $b64 + '" width="320" height="180" alt="' + $CardAlt + '">'
        Write-Host ("  миниатюра: {0} ({1})" -f (Split-Path -Leaf $previewPath), (Kb-Of (Size-Of $previewPath)))
    }
    else {
        $imgHtml = '        <span class="sp-card__noimg" aria-hidden="true">❄</span>'
        Log-Warn "нет миниатюры «$previewPath» — в карточке будет заглушка вместо кадра игры"
    }

    $CardBanner = @'
<!-- ==========================================================================
     СНЕЖНЫЕ ПЯТНАШКИ · карточка-встройка (описание + миниатюра) · сборка __BUILD__
     Скопируйте ВЕСЬ блок <div class="sp-card"> ... </div> внутрь <body>.
     Внутри только разметка, свои стили и кадр миниатюры (data: URI) — ни одного
     скрипта, ни одной загрузки: карточка весит ~25 КБ и не трогает страницу.
     Миниатюра и обе кнопки ведут на __GAMEURL__, вторая кнопка и ссылка на
     исходники — на __GITHUB__.
     Заменить картинку: assets/preview.png (320x180) и пересобрать build.ps1.
     Текст карточки: -CardLang ru|en. Лицензия GNU AGPL v3, (c) 2026 Serg2DFX.
     ========================================================================== -->
'@
    $CardBanner = $CardBanner.Replace('__BUILD__', $BuildId).Replace('__GAMEURL__', $GameUrl).Replace('__GITHUB__', $GithubUrl)

    $cardHtmlTpl = if ($CardLang -eq 'en') { $CardHtmlEn } else { $CardHtmlRu }
    $cardHtml = $cardHtmlTpl.Replace('__IMGHTML__', $imgHtml).Replace('__GAMEURL__', $GameUrl).Replace('__GITHUB__', $GithubUrl)

    $cardBlock = $CardBanner.TrimEnd("`n") + "`n" +
        '<div class="sp-card" data-sp="card">' + "`n" +
        '  <style>' + "`n" + (Add-Indent2 $CardCss.TrimEnd("`n")) + "`n" + '  </style>' + "`n" +
        $cardHtml + "`n" +
        '</div>' + "`n"

    Write-Text -Path $cardPath -Text $cardBlock
    Write-Host ("  готово: {0}  ({1})" -f (Split-Path -Leaf $cardPath), (Kb-Of (Size-Of $cardPath)))
}

# ----------------------------------------------------------------------------
#  6. Страница-пример встройки
# ----------------------------------------------------------------------------
$examplePath = Join-Path $OutDir 'game.div.example.html'
if (-not $NoExample) {
    $snippet = Get-Content -LiteralPath $divPath -Raw -Encoding UTF8
    $snippet = To-Lf $snippet
    $snippet2 = $snippet.Replace('data-sp="block"', 'data-sp="block second"')
    $example = @'
<!DOCTYPE html>
<html lang="ru">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Пример: встройка игры «Снежные пятнашки» блоком &lt;div&gt;</title>
<style>
  /* Стили хост-страницы. Специально конфликтуют с классами игры (h1, .sub,
     .frame, .pad button, canvas), чтобы было видно: встраиваемый блок ничего
     из этого не трогает и сам не тронут. */
  body { margin: 0; padding: 24px 16px 64px; background: #f2f6fb; color: #1d2a3f;
         font: 16px/1.6 Georgia, "Times New Roman", serif; }
  main { max-width: 760px; margin: 0 auto; }
  h1 { color: #c0392b; font-size: 34px; margin: 0 0 6px; }
  h2 { color: #2c5aa0; font-size: 22px; margin: 34px 0 6px; }
  .sub { color: #c0392b; font-style: italic; }
  .frame { border: 3px dashed #c0392b; padding: 6px; }
  canvas { border: 4px solid #c0392b; }
  .note { color: #c0392b; font-weight: bold; }
  .pad button { background: #ffd; }
  .card { background: #fff; border: 1px solid #d6e2f0; border-radius: 10px; padding: 14px 16px; margin: 18px 0; }
  .two { display: grid; grid-template-columns: 1fr 1fr; gap: 18px; }
  code { background: #e8eef7; padding: 1px 5px; border-radius: 4px; font-family: Consolas, monospace; font-size: 14px; }
  button.ctl { font: 14px system-ui, sans-serif; padding: 6px 12px; margin-right: 8px; }
</style>
</head>
<body>
<main>
  <h1>Обычная страница сайта</h1>
  <p class="sub">Текст, заголовки и классы этой страницы живут своей жизнью — ниже вклеен самодостаточный блок игры.</p>

  <h2>1. Встройка «как есть»</h2>
  <p>Просто скопированный <code>game.div.html</code>: стили, разметка и скрипт внутри одного <code>&lt;div&gt;</code>.</p>
  <div class="card">
__SNIPPET__
  </div>

  <h2>2. Два экземпляра на одной странице</h2>
  <p>Тот же блок второй раз: независимые партии, общий рекорд в <code>localStorage</code>. Клавиатура действует
     на тот экземпляр, который в фокусе (кликните по нему).</p>
  <div class="two">
    <div class="card">
__SNIPPET2__
    </div>
    <div class="card">
__SNIPPET2__
    </div>
  </div>

  <h2>3. Управление из кода страницы</h2>
  <p>
    <button class="ctl" onclick="spApi().play()">Запустить первый</button>
    <button class="ctl" onclick="spApi().restart()">Заново</button>
    <button class="ctl" onclick="spApi().destroy()">Уничтожить первый</button>
  </p>
  <p id="log" class="sub">API блока: <code>play()</code>, <code>restart()</code>, <code>destroy()</code>, <code>version</code>.</p>
  <script>
    function spApi() {
      var el = document.querySelector('.__ROOTCLASS__');
      var api = el && el['__APIKEY__'];
      document.getElementById('log').textContent = api ? ('блок: ' + api.version) : 'блок не найден';
      return api || {};
    }
  </script>
</main>
</body>
</html>
'@
    $example = $example.Replace('__SNIPPET2__', $snippet2).Replace('__SNIPPET__', $snippet)
    $example = $example.Replace('__ROOTCLASS__', $RootClass).Replace('__APIKEY__', $ApiKey)
    Write-Text -Path $examplePath -Text $example
    Write-Host ("  готово: {0}  ({1})" -f (Split-Path -Leaf $examplePath), (Kb-Of (Size-Of $examplePath)))
}

# ----------------------------------------------------------------------------
#  6b. Страница-пример карточки (заведомо враждебные стили хоста)
# ----------------------------------------------------------------------------
$cardExamplePath = Join-Path $OutDir 'game.card.example.html'
if (-not $NoCard -and -not $NoExample -and (Test-Path -LiteralPath $cardPath)) {
    $cardSnippet = To-Lf (Read-Text $cardPath)
    $cardSnippet2 = $cardSnippet.Replace('data-sp="card"', 'data-sp="card narrow"')
    $cardExample = @'
<!DOCTYPE html>
<html lang="ru">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Пример: карточка игры, вклеенная в страницу</title>
<style>
  /* Стили хост-страницы — специально агрессивные: лезут в h2, p, ul, li, b,
     button, img, a и даже прямо в классы карточки. Так видно, что блок держит. */
  * { font-family: "Comic Sans MS", "Courier New", monospace; }
  body { margin: 0; padding: 30px 18px 80px; background: #eef3fa; color: #223247; }
  main { max-width: 1080px; margin: 0 auto; }
  h1 { color: #b0341f; font-size: 34px; }
  h2 { color: #b0341f; font-size: 26px; margin: 40px 0 10px; text-transform: uppercase; }
  p { margin: 22px 0; font-size: 19px; line-height: 2; }
  b { color: #b0341f; font-size: 120%; }
  ul { padding-left: 46px; }
  li { list-style: square; margin: 14px 0; }
  a { color: #0a7d3c; text-decoration: underline wavy; }
  button { border: 3px solid #0a7d3c; background: #ffe97a; color: #223247; padding: 18px 26px; font-size: 20px; }
  img { border: 6px dashed #7a1fa2; max-width: 60px; }
  .sp-card__title { color: #ff2fb0; }
  .sp-card__list { background: #ffe97a; }
  .dark { background: #10203a; color: #cfe0f5; padding: 26px; border-radius: 18px; }
  .narrow { max-width: 560px; }
</style>
</head>
<body>
<main>
  <h1>Обычная страница сайта</h1>
  <p>Ниже — <code>game.card.html</code>: описание слева, миниатюра справа. Внутри только
     разметка, свои стили и картинка — ни одного скрипта. Миниатюра и обе кнопки ведут
     на страницу игры, вторая кнопка — на GitHub.</p>

  <h2>1. Карточка на светлой странице</h2>
__CARD__

  <h2>2. Та же карточка в узкой колонке — складывается сама, по ширине контейнера</h2>
  <div class="narrow">
__CARD2__
  </div>

  <h2>3. На тёмном фоне</h2>
  <div class="dark">
    <p>Карточка самодостаточна: свой фон, свои шрифты, свои отступы.</p>
  </div>
</main>
</body>
</html>
'@
    $cardExample = $cardExample.Replace('__CARD2__', $cardSnippet2).Replace('__CARD__', $cardSnippet)
    Write-Text -Path $cardExamplePath -Text $cardExample
    Write-Host ("  готово: {0}  ({1})" -f (Split-Path -Leaf $cardExamplePath), (Kb-Of (Size-Of $cardExamplePath)))
}

# ----------------------------------------------------------------------------
#  7. Проверки
# ----------------------------------------------------------------------------
if (-not $SkipChecks) {
    Log-Step '7. Проверка артефактов'

    # --- самодостаточная страница ---
    $out1 = To-Lf (Read-Text $standalonePath)
    Check-That ($out1 -match '(?i)<!doctype html>') 'standalone: есть <!DOCTYPE html>'
    Check-That $doc.Charset 'standalone: объявлена кодировка (meta charset)'
    Check-That ($doc.Title -ne '') 'standalone: есть <title>'
    if (-not $doc.Viewport) { Log-Warn 'standalone: нет meta viewport — на телефоне будет крупно' }
    $scripts1 = @([regex]::Matches($out1, '(?is)<script\b([^>]*)>'))
    Check-That (-not ($scripts1 | Where-Object { $_.Groups[1].Value -match '(?i)\bsrc\s*=' })) 'standalone: все скрипты инлайновые'
    $refs = @(Get-ExternalRefs $out1)
    Check-That ($refs.Count -eq 0) ('standalone: нет внешних ресурсов' + $(if ($refs.Count) { ' — найдено: ' + ($refs -join ', ') } else { '' }))
    $jsOut = @([regex]::Matches($out1, '(?is)<script\b[^>]*>(.*?)</script>')) | ForEach-Object { $_.Groups[1].Value.Trim() }
    $srcJs = @($doc.Scripts | ForEach-Object { $_.Trim() })
    Check-That (($jsOut -join "`n") -eq ($srcJs -join "`n")) 'standalone: код игры не изменён'

    # --- встраиваемый div ---
    $out2 = To-Lf (Read-Text $divPath)
    $divCss = ([regex]::Match($out2, '(?is)<style[^>]*>(.*?)</style>')).Groups[1].Value
    $divJs  = ([regex]::Match($out2, '(?is)<script[^>]*>(.*?)</script>')).Groups[1].Value
    $out2Tags = Clear-HtmlProse $out2
    Check-That ($out2 -match '(?is)^\s*<!--[\s\S]*?<div\b') 'div: файл начинается с HTML-комментария и корневой разметки'
    Check-That ($out2Tags -notmatch '(?is)<(!doctype|html|head|body|meta|title)\b') 'div: внутри нет каркаса страницы (doctype/html/head/body/meta/title)'
    $roots = @([regex]::Matches($out2Tags, '(?is)<div[^>]*\bclass\s*=\s*"[^"]*\b' + [regex]::Escape($RootClass) + '\b[^"]*"'))
    Check-That ($roots.Count -eq 1) ('div: ровно один корневой элемент (найдено ' + $roots.Count + ')')
    Check-That ($out2Tags -notmatch '(?is)<[a-z][\w-]*[^>]*\sid\s*=') 'div: в разметке блока не осталось id'
    $unscoped = @(Test-CssScoped -Css $divCss -Root ('.' + $RootClass))
    Check-That ($unscoped.Count -eq 0) ('div: все CSS-селекторы в области блока' + $(if ($unscoped.Count) { ' — вне: ' + ($unscoped -join ' | ') } else { '' }))
    Check-That ($divJs.TrimStart().StartsWith('/*')) 'div: скрипт начинается с шапки сборки'
    Check-That ($divJs -match '(?s)\(function \(spDoc, spWin\)[\s\S]*\}\)\(document, window\);') 'div: код игры обёрнут в изолированную IIFE'
    Check-That ($divJs -notmatch '(?i)</script') 'div: в JS нет досрочного закрытия </script>'
    foreach ($id in ($IdMap.Keys | Sort-Object)) {
        Check-That ($divJs.Contains($IdMap[$id])) ('div: перенос id "' + $id + '" в класс прописан в песочнице' + ' [map: ' + $IdMap[$id] + ']')
    }
    $refs2 = @(Get-ExternalRefs $out2)
    Check-That ($refs2.Count -eq 0) ('div: нет внешних ресурсов' + $(if ($refs2.Count) { ' — найдено: ' + ($refs2 -join ', ') } else { '' }))

    # --- синтаксис JS через node, если он под рукой ---
    $node = Get-Command node -ErrorAction SilentlyContinue
    if ($node) {
        $tmp = Join-Path $OutDir '.syntax-check.js'
        Write-Text -Path $tmp -Text $divJs
        $prevEAP = $ErrorActionPreference
        $ErrorActionPreference = 'SilentlyContinue'
        $check = & $node.Source --check $tmp 2>&1
        $code = $LASTEXITCODE
        $ErrorActionPreference = $prevEAP
        Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue
        Check-That ($code -eq 0) ('div: синтаксис JS проверен node --check' + $(if ($code -ne 0) { " — $check" } else { '' }))
    }
    else {
        Log-Warn 'node не найден — синтаксис JS блока не проверялся'
    }

    # --- пример ---
    if (-not $NoExample) {
        $out3 = To-Lf (Read-Text $examplePath)
        $inExamples = @([regex]::Matches((Clear-HtmlProse $out3), '(?is)<div[^>]*\bclass\s*=\s*"[^"]*\b' + [regex]::Escape($RootClass) + '\b[^"]*"')).Count
        Check-That ($inExamples -eq 3) ("пример: блок вклеен $($inExamples) раз(а) — ожидается 3")
        $hostTags = @([regex]::Matches((Clear-HtmlProse $out3), '(?is)<(h1|p|main|button|code)\b')).Count
        Check-That ($hostTags -gt 0) "пример: вёрстка хост-страницы на месте"
    }

    # --- карточка ---
    if (-not $NoCard -and (Test-Path -LiteralPath $cardPath)) {
        $out4 = To-Lf (Read-Text $cardPath)
        $out4Tags = Clear-HtmlProse $out4
        Check-That ($out4Tags -notmatch '(?is)<(!doctype|html|head|body|meta|title)\b') 'карточка: внутри нет каркаса страницы'
        $cardRoots = @([regex]::Matches($out4Tags, '(?is)<div[^>]*\bclass\s*=\s*"sp-card"')).Count
        Check-That ($cardRoots -eq 1) "карточка: ровно один корневой элемент (найдено $cardRoots)"
        Check-That ($out4Tags -notmatch '(?is)<[a-z][\w-]*[^>]*\sid\s*=') 'карточка: внутри нет id'
        $cardCss = ([regex]::Match($out4, '(?is)<style[^>]*>(.*?)</style>')).Groups[1].Value
        $badCard = @(Test-CssScoped -Css $cardCss -Roots @('.sp-card'))
        Check-That ($badCard.Count -eq 0) ('карточка: все селекторы в области .sp-card' + $(if ($badCard.Count) { ' — вне: ' + ($badCard -join ' | ') } else { '' }))
        Check-That ($out4 -notmatch '(?is)<script\b') 'карточка: ни одного скрипта'
        Check-That ($out4 -notmatch [regex]::Escape($RootClass)) 'карточка: без разметки и стилей самой игры'
        Check-That (([regex]::Matches($out4, ('href="' + [regex]::Escape($GameUrl) + '"'))).Count -ge 3) "карточка: миниатюра и кнопки ведут на $GameUrl"
        Check-That (([regex]::Matches($out4, ('href="' + [regex]::Escape($GithubUrl) + '"'))).Count -ge 2) "карточка: есть ссылка на GitHub ($GithubUrl)"
        Check-That ($out4 -match 'src="data:image/png;base64,') 'карточка: миниатюра зашита как data: URI'
        $chips = @([regex]::Matches($out4, '(?is)<span>([^<]+)</span>') | ForEach-Object { $_.Groups[1].Value })
        Check-That ($chips.Count -eq 2) ('карточка: лишних плашек нет — осталось: ' + ($chips -join ' · '))
        $refs4 = @(Get-ExternalRefs $out4)
        Check-That ($refs4.Count -eq 0) ('карточка: нет внешних ресурсов' + $(if ($refs4.Count) { ' — найдено: ' + ($refs4 -join ', ') } else { '' }))
    }
}

# ----------------------------------------------------------------------------
#  8. build-info.txt
# ----------------------------------------------------------------------------
Log-Step '8. manifest сборки'
$artifacts = @($standalonePath)
if (-not $NoIndex) { $artifacts += (Join-Path $OutDir 'index.html') }
$artifacts += $divPath
if (-not $NoCard) { $artifacts += $cardPath }
if (Test-Path -LiteralPath $cardExamplePath) { $artifacts += $cardExamplePath }
if (-not $NoExample) { $artifacts += $examplePath }

$info = New-Object System.Collections.Generic.List[string]
$info.Add('Снежные пятнашки — состав сборки')
$info.Add('=================================')
$info.Add('собрано   : ' + (Get-Date).ToString('yyyy-MM-dd HH:mm:ss'))
$info.Add('исходник  : ' + $Source)
$info.Add('размер    : ' + (Size-Of $Source) + ' байт')
$info.Add('sha256    : ' + $srcHash)
$info.Add('скрипт    : ' + (Join-Path $ScriptDir 'build.ps1'))
$info.Add('PowerShell: ' + $PSVersionTable.PSVersion.ToString())
$info.Add('встроено локальных файлов: ' + $script:Inlined)
$info.Add('')
foreach ($a in $artifacts) {
    if (Test-Path -LiteralPath $a) {
        $fi = Get-Item -LiteralPath $a
        $info.Add(('{0,-26} {1,8} байт  {2}' -f $fi.Name, $fi.Length, (Get-FileHash -LiteralPath $a -Algorithm SHA256).Hash.Substring(0, 16)))
    }
}
$info.Add('')
$info.Add('game.html      — самостоятельная страница: двойной клик, itch.io, любой статический хостинг.')
$info.Add('index.html     — её же копия под именем, которое ждут itch.io и GitHub Pages.')
$info.Add('game.div.html  — самодостаточный <div> для встройки в чужую страницу (стили+скрипт внутри).')
$info.Add('                 Вставлять целиком внутрь <body>. Работает несколько раз на одной странице.')
$info.Add('                 Изоляция: селекторы приписаны к .' + $RootClass + ', id заменены классами,' )
$info.Add('                 document/window — песочница блока, клавиатура — только в фокусе,')
$info.Add('                 document.title — не трогается. API: элемент.' + $ApiKey + ' -> play/restart/destroy.')
$info.Add('game.div.example.html — то же, уже вклеенное в страницу с конфликтующими стилями.')
if (-not $NoCard) {
    $info.Add('game.card.html     — карточка для встройки: описание слева, миниатюра справа. Только')
    $info.Add('                   HTML и CSS, без скриптов. Миниатюра и кнопки -> ' + $GameUrl)
    $info.Add('                   Вторая кнопка и ссылка на исходники -> ' + $GithubUrl)
    $info.Add('                   Миниатюра: ' + $(if ($previewPath) { $previewPath } else { 'нет' }))
}
if (Test-Path -LiteralPath $cardExamplePath) {
    $info.Add('game.card.example.html — карточка, вклеенная в страницу с агрессивными стилями (×2).')
}
if ($script:Warnings.Count) {
    $info.Add('')
    $info.Add('Предупреждения сборки:')
    foreach ($w in $script:Warnings) { $info.Add(' - ' + $w) }
}
$infoPath = Join-Path $OutDir 'build-info.txt'
Write-Text -Path $infoPath -Text (($info -join "`n") + "`n")
Write-Host ("  готово: build-info.txt")

# ----------------------------------------------------------------------------
#  Итог
# ----------------------------------------------------------------------------
Write-Host ''
if ($script:Failed) {
    Write-Host 'СБОРКА ЗАВЕРШЕНА С ОШИБКАМИ ПРОВЕРОК' -ForegroundColor Red
    foreach ($a in $artifacts) { if (Test-Path -LiteralPath $a) { Write-Host ('  ' + (Resolve-Path -LiteralPath $a).Path) } }
    exit 1
}
Write-Host 'Готово.' -ForegroundColor Green
foreach ($a in $artifacts) {
    if (Test-Path -LiteralPath $a) {
        Write-Host ('  {0,-26} {1}' -f (Split-Path -Leaf $a), (Kb-Of (Size-Of $a))) -ForegroundColor White
    }
}
Write-Host ''
Write-Host '  Встроить: скопировать всё из game.div.html внутрь <body> нужной страницы.'
if ($script:Warnings.Count) {
    Write-Host ''
    Write-Host ('  Предупреждений: ' + $script:Warnings.Count + ' (см. build-info.txt)') -ForegroundColor Yellow
}

if ($Open) { Start-Process $standalonePath }
