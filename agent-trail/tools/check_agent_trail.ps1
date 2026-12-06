param(
    [string] $Root = (Join-Path $PSScriptRoot '..\..')
)

$ErrorActionPreference = 'Stop'
$Root = [IO.Path]::GetFullPath($Root)
$errors = [Collections.Generic.List[string]]::new()
$warnings = [Collections.Generic.List[string]]::new()
$untracked = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
$trackingChecked = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
$gitAvailable = $false
$utf8 = [Text.UTF8Encoding]::new($false, $false)
$copies = @(
    @{ Kind = 'top'; Name = 'version-control rule' },
    @{ Kind = 'bullet'; Name = 'End every analysis or implementation task' },
    @{ Kind = 'bullet'; Name = 'Worth harvesting:' },
    @{ Kind = 'adapted'; Name = 'code is the truth'; Source = 'The code is the truth.'; Target = '- The code is the truth; docs can be stale.' }
)

function Add-Error([string] $Message) {
    $script:errors.Add($Message)
}

function Add-Warning([string] $Message) {
    $script:warnings.Add($Message)
}

function Read-Text([string] $Path) {
    return [IO.File]::ReadAllText($Path, $script:utf8).TrimStart([char]0xFEFF)
}

function Resolve-LocalPath([string] $Base, [string] $Target, [string] $Source) {
    try {
        $targetPath = [Uri]::UnescapeDataString($Target).Replace('\', '/')
    } catch {
        Add-Error "${Source}: invalid path: $Target"
        return $null
    }
    if ($targetPath.StartsWith('/') -or $targetPath -match '^[A-Za-z]:') {
        Add-Error "${Source}: absolute path is not allowed: $Target"
        return $null
    }

    $basePath = [IO.Path]::GetFullPath($Base)
    try {
        $fullPath = [IO.Path]::GetFullPath((Join-Path $basePath $targetPath))
    } catch {
        Add-Error "${Source}: invalid path: $Target"
        return $null
    }
    $rootPrefix = $script:Root.TrimEnd('\', '/') + [IO.Path]::DirectorySeparatorChar
    if ($fullPath -ne $script:Root -and
        -not $fullPath.StartsWith($rootPrefix, [StringComparison]::OrdinalIgnoreCase)) {
        Add-Error "${Source}: path leaves repository: $Target"
        return $null
    }

    $relative = $fullPath.Substring($script:Root.Length).TrimStart('\', '/')
    $current = $script:Root
    foreach ($segment in ($relative -split '[/\\]')) {
        if (-not $segment) { continue }
        if (-not [IO.Directory]::Exists($current)) {
            Add-Error "${Source}: missing path: $Target"
            return $null
        }
        $entries = [IO.Directory]::EnumerateFileSystemEntries($current)
        $exact = $null
        foreach ($entry in $entries) {
            if ([IO.Path]::GetFileName($entry) -ceq $segment) {
                $exact = $entry
                break
            }
        }
        if (-not $exact) {
            Add-Error "${Source}: missing path or incorrect case: $Target"
            return $null
        }
        if (([IO.File]::GetAttributes($exact) -band [IO.FileAttributes]::ReparsePoint) -ne 0) {
            Add-Error "${Source}: path crosses a link or junction: $Target"
            return $null
        }
        $current = $exact
    }
    return $current
}

function Get-RelativePath([string] $Path) {
    return $Path.Substring($script:Root.Length).TrimStart('\', '/').Replace('\', '/')
}

function Check-TrackedPath([string] $Path) {
    if (-not $script:gitAvailable -or $Path -eq $script:Root) { return }
    $relative = Get-RelativePath $Path
    if (-not $script:trackingChecked.Add($relative)) { return }
    try {
        $files = @(& git --literal-pathspecs -C $script:Root ls-files -- $relative 2>$null)
        if ($LASTEXITCODE -ne 0) {
            Add-Error "Git could not check tracking for: $relative"
        } elseif (-not $files.Count) {
            [void]$script:untracked.Add($relative)
        }
    } catch {
        Add-Error "Git could not check tracking for: $relative"
    }
}

function Get-MarkdownLinks([string] $Text) {
    $withoutFences = [regex]::Replace($Text, '(?ms)^\s*(```+|~~~+).*?^\s*\1[^\r\n]*', '')
    $definitions = @{}
    $definitionPattern = '(?m)^ {0,3}\[(?<label>[^\]\r\n]+)\]:[ \t]*(?:<(?<angle>[^>\r\n]+)>|(?<bare>\S+))[^\r\n]*\r?$'
    foreach ($definition in [regex]::Matches($withoutFences, $definitionPattern)) {
        $label = [regex]::Replace($definition.Groups['label'].Value.Trim(), '\s+', ' ').ToLowerInvariant()
        if (-not $definitions.ContainsKey($label)) {
            $definitions[$label] = if ($definition.Groups['angle'].Success) {
                $definition.Groups['angle'].Value
            } else {
                $definition.Groups['bare'].Value
            }
        }
    }
    $withoutFences = [regex]::Replace($withoutFences, $definitionPattern, '')
    $paragraphs = $withoutFences -split '(?:\r?\n){2,}'
    foreach ($paragraph in $paragraphs) {
        $withoutCode = [regex]::Replace($paragraph, '(?s)(`+)(?!`)(.*?)\1', '')
        $inlinePattern = '\[[^\]]+\]\([ \t]*(?:<(?<angle>[^>\r\n]+)>|(?<bare>[^)\s]+))(?:\s+"[^"]*")?[ \t]*\)'
        foreach ($match in [regex]::Matches($withoutCode, $inlinePattern)) {
            if ($match.Groups['angle'].Success) { $match.Groups['angle'].Value }
            else { $match.Groups['bare'].Value }
        }
        $withoutInline = [regex]::Replace($withoutCode, $inlinePattern, '')
        $referencePattern = '\[(?<text>[^\]\r\n]+)\]\[(?<label>[^\]\r\n]*)\]'
        foreach ($match in [regex]::Matches($withoutInline, $referencePattern)) {
            $label = if ($match.Groups['label'].Value) { $match.Groups['label'].Value } else { $match.Groups['text'].Value }
            $label = [regex]::Replace($label.Trim(), '\s+', ' ').ToLowerInvariant()
            if ($definitions.ContainsKey($label)) { $definitions[$label] }
        }
        $withoutReferences = [regex]::Replace($withoutInline, $referencePattern, '')
        foreach ($match in [regex]::Matches($withoutReferences, '\[(?<label>[^\]\r\n]+)\](?!\s*[\[(])')) {
            $label = [regex]::Replace($match.Groups['label'].Value.Trim(), '\s+', ' ').ToLowerInvariant()
            if ($definitions.ContainsKey($label)) { $definitions[$label] }
        }
    }
}

function Get-Anchors([string] $Text) {
    $counts = @{}
    $anchors = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    $withoutFences = [regex]::Replace($Text, '(?ms)^\s*(```+|~~~+).*?^\s*\1[^\r\n]*', '')
    foreach ($match in [regex]::Matches($withoutFences, '(?m)^#{1,6}\s+(.+?)\s*#*\s*$')) {
        $heading = $match.Groups[1].Value.ToLowerInvariant()
        $heading = [regex]::Replace($heading, '<[^>]+>', '')
        $heading = [regex]::Replace($heading, '[^\p{L}\p{N}_\-\s]', '')
        $heading = [regex]::Replace($heading.Trim(), '\s', '-')
        if ($counts.ContainsKey($heading)) {
            $counts[$heading]++
            [void]$anchors.Add("$heading-$($counts[$heading])")
        } else {
            $counts[$heading] = 0
            [void]$anchors.Add($heading)
        }
    }
    foreach ($match in [regex]::Matches($withoutFences, '(?i)\bid\s*=\s*["'']([^"'']+)["'']')) {
        [void]$anchors.Add($match.Groups[1].Value)
    }
    return ,$anchors
}

function Check-Link([string] $File, [string] $Link) {
    if ($Link -match '^(?:[a-z][a-z0-9+.-]*:|//)' ) { return }
    $source = Get-RelativePath $File
    $parts = $Link.Split('#', 2)
    $target = $parts[0]
    if ($target -match '\?') { $target = $target.Split('?', 2)[0] }
    if ($target) {
        $resolved = Resolve-LocalPath (Split-Path -Parent $File) $target $source
        if (-not $resolved) { return }
        Check-TrackedPath $resolved
    } else {
        $resolved = $File
    }
    if ($parts.Length -eq 2 -and $parts[1]) {
        if (-not [IO.File]::Exists($resolved)) {
            Add-Error "${source}: anchor target is not a file: $Link"
            return
        }
        $anchor = [Uri]::UnescapeDataString($parts[1])
        $anchors = Get-Anchors (Read-Text $resolved)
        if (-not $anchors.Contains($anchor)) {
            Add-Error "${source}: missing anchor: $Link"
        }
    }
}

function Check-CodePaths([string] $File, [string] $Text, [string[]] $RootNames) {
    $withoutFences = [regex]::Replace($Text, '(?ms)^\s*(```+|~~~+).*?^\s*\1[^\r\n]*', '')
    foreach ($paragraph in ($withoutFences -split '(?:\r?\n){2,}')) {
        foreach ($match in [regex]::Matches($paragraph, '(?s)(`+)(?!`)(.*?)\1')) {
            $span = $match.Groups[2].Value.Trim()
            $candidates = @($span)
            $wholeExists = $false
            try {
                $wholeExists = Test-Path -LiteralPath (Join-Path $script:Root $span) -ErrorAction SilentlyContinue
            } catch {}
            if (-not $wholeExists) {
                $candidates = @($span -split '\s+')
            }
            foreach ($candidate in $candidates) {
                $candidate = $candidate.Trim('(', ')', ',', ';')
                if ($candidate -match '^(?:[A-Za-z]:[/\\]|\\\\)' -and
                    -not (Test-Path -LiteralPath $candidate -ErrorAction SilentlyContinue)) {
                    Add-Warning "$(Get-RelativePath $File): external path not found: $candidate"
                    continue
                }
                $parts = $candidate -split '[/\\]', 2
                if ($parts.Length -ne 2 -or $RootNames -cnotcontains $parts[0]) { continue }
                $resolved = Resolve-LocalPath $script:Root $candidate (Get-RelativePath $File)
                if ($resolved) { Check-TrackedPath $resolved }
            }
        }
    }
}

function Get-Bullet([string] $Text, [string] $Prefix) {
    $pattern = '(?ms)^- ' + [regex]::Escape($Prefix) + '.*?(?=^\s*$|^- |^## |\z)'
    $match = [regex]::Match($Text, $pattern)
    if (-not $match.Success) { return $null }
    return ([regex]::Replace($match.Value.Trim(), '\s+', ' '))
}

function Get-TopRule([string] $Text) {
    $match = [regex]::Match($Text, '(?ms)^## Top rule .+?\r?\n(?<rule>.+?)(?=^\s*$|^## |\z)')
    if (-not $match.Success) { return $null }
    return ([regex]::Replace($match.Groups['rule'].Value.Trim(), '\s+', ' '))
}

try {
    $null = & git -C $Root ls-files -z 2>&1
    if ($LASTEXITCODE -ne 0) {
        Add-Error 'Git could not enumerate tracked files.'
    } else {
        $gitAvailable = $true
    }
} catch {
    Add-Error 'Git could not enumerate tracked files.'
}

$rootFile = Join-Path $Root 'AGENTS.md'
$adapterFile = Join-Path $Root '.github\copilot-instructions.md'
$rootText = $null
$adapterText = $null
if ([IO.File]::Exists($rootFile)) {
    $rootText = Read-Text $rootFile
} else {
    Add-Error 'Missing AGENTS.md.'
}
if ([IO.File]::Exists($adapterFile)) {
    $adapterText = Read-Text $adapterFile
} else {
    Add-Error 'Missing Visual Studio Copilot adapter.'
}

foreach ($forbidden in @('CLAUDE.md', '.claude\CLAUDE.md')) {
    if (Test-Path -LiteralPath (Join-Path $Root $forbidden)) {
        Add-Error "Forbidden adapter: $forbidden"
    }
}

$dir = $Root
$homePath = if ($HOME) { [IO.Path]::GetFullPath($HOME).TrimEnd('\', '/') } else { '' }
while ($dir) {
    foreach ($name in @('CLAUDE.md', '.claude\CLAUDE.md', 'CLAUDE.local.md')) {
        if ($name -eq '.claude\CLAUDE.md' -and $homePath -and
            $dir.TrimEnd('\', '/') -eq $homePath) { continue }
        $candidate = Join-Path $dir $name
        if (Test-Path -LiteralPath $candidate) {
            Add-Warning "Claude instruction may suppress AGENTS.md: $candidate. Ask its owner or set Project instructions to claude-md-and-agents-md."
        }
    }
    $dir = [IO.Directory]::GetParent($dir)
    if ($dir) { $dir = $dir.FullName }
}

$indexPath = $null
$playbookDir = $null
if ($rootText) {
    $indexMatch = [regex]::Match($rootText, '(?i)\[topic index\]\(([^)]+)\)')
    if ($indexMatch.Success) {
        $indexPath = Resolve-LocalPath $Root $indexMatch.Groups[1].Value 'AGENTS.md'
    } else {
        Add-Error 'AGENTS.md does not declare a topic index.'
    }
    if ($rootText -notmatch '(?m)^- Agent-trail documents are ') {
        Add-Error 'AGENTS.md does not declare the agent-trail documents whitelist.'
    }
    $folderMatch = [regex]::Match($rootText, '(?i)\[playbook folder\]\(([^)]+)\)')
    if ($folderMatch.Success) {
        $playbookDir = Resolve-LocalPath $Root $folderMatch.Groups[1].Value 'AGENTS.md'
        if ($playbookDir -and -not [IO.Directory]::Exists($playbookDir)) {
            Add-Error 'The declared playbook folder is not a directory.'
            $playbookDir = $null
        }
    } else {
        Add-Error 'AGENTS.md does not declare a playbook folder.'
    }
}

if ($rootText -and $adapterText) {
    if ($adapterText -notmatch '\[AGENTS\.md\]\(\.\./AGENTS\.md\)') {
        Add-Error 'Copilot adapter must point to AGENTS.md.'
    }
    foreach ($copyRule in $copies) {
        if ($copyRule.Kind -eq 'top') {
            $source = Get-TopRule $rootText
            $copyMatches = $source -and ([regex]::Replace($adapterText, '\s+', ' ').Contains($source))
        } elseif ($copyRule.Kind -eq 'adapted') {
            $copyMatches = $rootText.Contains($copyRule.Source) -and $adapterText.Contains($copyRule.Target)
        } else {
            $source = Get-Bullet $rootText $copyRule.Name
            $copy = Get-Bullet $adapterText $copyRule.Name
            $copyMatches = $source -and $copy -and $source -ceq $copy
        }
        if (-not $copyMatches) {
            Add-Error "Copilot adapter does not repeat the root rule: $($copyRule.Name)"
        }
    }
}

$documents = [Collections.Generic.List[string]]::new()
if ($rootText) { $documents.Add($rootFile) }
if ($adapterText) { $documents.Add($adapterFile) }
if ($indexPath -and [IO.File]::Exists($indexPath)) {
    $trailDir = Split-Path -Parent $indexPath
    $documents.Add($indexPath)
    $rootLinks = @(Get-MarkdownLinks $rootText)
    $indexes = [Collections.Generic.Queue[string]]::new()
    $visitedIndexes = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $topicEntries = @{}
    $indexes.Enqueue($indexPath)
    while ($indexes.Count) {
        $currentIndex = $indexes.Dequeue()
        if (-not $visitedIndexes.Add($currentIndex)) { continue }
        $indexText = Read-Text $currentIndex
        $definitionPattern = '(?m)^ {0,3}\[[^\]\r\n]+\]:[^\r\n]*\r?$'
        $definitions = @([regex]::Matches($indexText, $definitionPattern) | ForEach-Object { $_.Value }) -join "`n"
        foreach ($line in ($indexText -split '\r?\n')) {
            foreach ($link in (Get-MarkdownLinks ($line + "`n" + $definitions))) {
                if ($link -match '^(?:[a-z][a-z0-9+.-]*:|//|#)') { continue }
                $target = ($link -split '#', 2)[0]
                try {
                    $target = [IO.Path]::GetFullPath((Join-Path (Split-Path -Parent $currentIndex) ([Uri]::UnescapeDataString($target))))
                } catch { continue }
                $trailPrefix = $trailDir.TrimEnd('\', '/') + [IO.Path]::DirectorySeparatorChar
                if (-not $target.StartsWith($trailPrefix, [StringComparison]::OrdinalIgnoreCase) -or
                    -not [IO.File]::Exists($target) -or [IO.Path]::GetExtension($target) -ine '.md') { continue }
                if ([IO.Path]::GetFileName($target) -ieq 'index.md') {
                    $indexes.Enqueue($target)
                } else {
                    if (-not $topicEntries.ContainsKey($target)) {
                        $topicEntries[$target] = [Collections.Generic.List[string]]::new()
                    }
                    $topicEntries[$target].Add($line)
                }
            }
        }
    }
    foreach ($file in (Get-ChildItem -LiteralPath $trailDir -Filter '*.md' -File -Recurse)) {
        if ($file.FullName -eq $indexPath) { continue }
        $documents.Add($file.FullName)
        $relativeToRoot = Get-RelativePath $file.FullName
        $rootEntries = @($rootLinks | Where-Object { ($_ -split '#', 2)[0] -ceq $relativeToRoot })
        $inPlaybookDir = $playbookDir -and $file.FullName.StartsWith(
            $playbookDir.TrimEnd('\', '/') + [IO.Path]::DirectorySeparatorChar,
            [StringComparison]::OrdinalIgnoreCase)
        if ($inPlaybookDir) {
            if (-not $rootEntries.Count) {
                Add-Error "Playbook not linked from AGENTS.md: $relativeToRoot"
            }
        } elseif ($file.Name -ieq 'index.md') {
            if (-not $visitedIndexes.Contains($file.FullName)) {
                Add-Error "Sub-index not linked from an index: $relativeToRoot"
            }
        } elseif ($topicEntries.ContainsKey($file.FullName)) {
            $topicText = Read-Text $file.FullName
            $when = [regex]::Match($topicText, '(?m)^# [^\r\n]+\r?\n(?<when>\*\*Read when:\*\* [^\r\n]+)')
            if (-not $when.Success -or -not @($topicEntries[$file.FullName] | Where-Object {
                $_.Contains($when.Groups['when'].Value)
            }).Count) {
                Add-Error "Topic when-to-read line is missing or absent from index: $relativeToRoot"
            }
        } else {
            Add-Error "Topic not linked from index: $relativeToRoot"
        }
    }
} elseif ($indexPath) {
    Add-Error 'The declared topic index is not a file.'
}

$wrapperDeclaration = if ($rootText) { [regex]::Match($rootText, '(?m)^- Trail wrappers:.*$') } else { $null }
if ($rootText -and (-not $wrapperDeclaration -or -not $wrapperDeclaration.Success)) {
    Add-Error 'AGENTS.md does not declare trail wrappers.'
} elseif ($wrapperDeclaration -and $wrapperDeclaration.Success) {
    foreach ($wrapperLink in (Get-MarkdownLinks $wrapperDeclaration.Value)) {
        $wrapperPath = Resolve-LocalPath $Root $wrapperLink 'AGENTS.md'
        if (-not $wrapperPath -or -not [IO.File]::Exists($wrapperPath)) { continue }
        $skill = Get-Item -LiteralPath $wrapperPath
        $documents.Add($wrapperPath)
        $text = Read-Text $wrapperPath
        $front = [regex]::Match($text, '(?s)\A---\s*\r?\n(?<body>.*?)\r?\n---')
        $name = if ($front.Success) { [regex]::Match($front.Groups['body'].Value, '(?m)^name:\s*["'']?([^"''\r\n]+?)["'']?\s*$') } else { $null }
        if (-not $name -or -not $name.Success -or $name.Groups[1].Value -cne $skill.Directory.Name) {
            Add-Error "Skill front-matter name does not match folder: $(Get-RelativePath $skill.FullName)"
        }
        $skillLinks = @(Get-MarkdownLinks $text)
        $hasPlaybook = $false
        foreach ($link in $skillLinks) {
            $path = ($link -split '#', 2)[0]
            if ($playbookDir -and $path -match '\.md$') {
                $target = Resolve-LocalPath $skill.Directory.FullName $path (Get-RelativePath $skill.FullName)
                if ($target -and $target.StartsWith(
                    $playbookDir.TrimEnd('\', '/') + [IO.Path]::DirectorySeparatorChar,
                    [StringComparison]::OrdinalIgnoreCase)) { $hasPlaybook = $true }
            }
        }
        if (-not $hasPlaybook) {
            Add-Error "Skill has no playbook link: $(Get-RelativePath $skill.FullName)"
        }
    }
}

$rootNames = @(Get-ChildItem -LiteralPath $Root -Force | ForEach-Object { $_.Name })
foreach ($file in $documents) {
    Check-TrackedPath $file
    $text = Read-Text $file
    foreach ($link in (Get-MarkdownLinks $text)) { Check-Link $file $link }
    Check-CodePaths $file $text $rootNames
}

if ($untracked.Count) {
    Add-Warning "Paths not tracked by Git (pending additions may be expected): $(@($untracked | Sort-Object) -join ', ')"
}
foreach ($warning in $warnings) { Write-Output "WARNING: $warning" }
foreach ($item in $errors) { Write-Output "ERROR: $item" }
Write-Output "Agent trail: $($errors.Count) error(s), $($warnings.Count) warning(s)."
if ($errors.Count) { exit 1 }
exit 0
