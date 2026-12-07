$Version = '2.1.13.0'

$ErrorActionPreference = 'Stop'

if ($Version -cnotmatch '^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$') {
    throw 'Version must have four numeric components.'
}

$parts = $Version.Split('.')
$numericParts = foreach ($part in $parts) {
    $number = 0
    if (-not [int]::TryParse($part, [ref] $number) -or $number -gt 65535) {
        throw 'Each numeric version component must be between 0 and 65535.'
    }
    $number
}

$date = Get-Date -Format 'yyyy-MM-dd'
$templatePath = Join-Path $PSScriptRoot 'src\version.in'
$headerPath = Join-Path $PSScriptRoot 'src\last\version.h'
$content = [IO.File]::ReadAllText($templatePath)
$tokens = @('MajorVersion', 'MinorVersion', 'MicroVersion', 'WCREV')
for ($i = 0; $i -lt $tokens.Count; $i++) {
    $content = $content.Replace('$' + $tokens[$i] + '$', [string] $numericParts[$i])
}
$content = $content.Replace('$WCDATE$', $date)

[IO.File]::WriteAllText($headerPath, $content, [Text.UTF8Encoding]::new($false))
Write-Output "Updated $headerPath (version $Version, date $date)"
