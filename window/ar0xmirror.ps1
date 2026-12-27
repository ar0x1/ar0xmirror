#requires -Version 5.1
<#
.SYNOPSIS
  ar0xmirror for Windows - mirror a website with GNU Wget.

.DESCRIPTION
  Native PowerShell counterpart to the Bash ar0xmirror script. It supports the
  same command-line options, saved settings, history, logs, reports, and an
  optional Python local preview. GNU Wget must be available as wget.exe.

.EXAMPLE
  pwsh -NoProfile -File .\ar0xmirror.ps1 example.com --yes

.EXAMPLE
  .\ar0xmirror.ps1 example.com/pricing --page --out ~\Sites
#>

$ErrorActionPreference = 'Stop'
# PowerShell 7 can promote native stderr to errors; Wget uses stderr for progress.
$PSNativeCommandUseErrorActionPreference = $false

$script:Version = '3.0.0'
$script:NoColor = $false
$script:PlainMode = $false
$script:IsWindowsPlatform = ($env:OS -eq 'Windows_NT')
if (Get-Variable -Name IsWindows -ErrorAction SilentlyContinue) {
  $script:IsWindowsPlatform = [bool]$IsWindows
}
# Windows PowerShell 5.1 may default to an older TLS version on some systems.
if ($script:IsWindowsPlatform -and $PSVersionTable.PSVersion.Major -lt 6) {
  try {
    [System.Net.ServicePointManager]::SecurityProtocol = [System.Net.ServicePointManager]::SecurityProtocol -bor [System.Net.SecurityProtocolType]::Tls12
  } catch { }
}

function Write-Line {
  param(
    [Parameter(Mandatory = $true)][string]$Text,
    [string]$Color = 'Gray'
  )

  if ($script:PlainMode) {
    Write-Output $Text
    return
  }
  if (-not $script:NoColor -and -not [Console]::IsOutputRedirected) {
    Write-Host $Text -ForegroundColor $Color
  } else {
    Write-Host $Text
  }
}

function Write-ErrorLine {
  param([Parameter(Mandatory = $true)][string]$Text)
  [Console]::Error.WriteLine($Text)
}

function Get-HomeDirectory {
  $homePath = $env:USERPROFILE
  if ([string]::IsNullOrWhiteSpace($homePath)) { $homePath = $env:HOME }
  if ([string]::IsNullOrWhiteSpace($homePath)) { $homePath = [Environment]::CurrentDirectory }
  return $homePath
}

$script:HomeDirectory = Get-HomeDirectory
if ($script:IsWindowsPlatform -and -not [string]::IsNullOrWhiteSpace($env:LOCALAPPDATA)) {
  $script:ConfigDirectory = Join-Path $env:LOCALAPPDATA 'ar0xmirror'
} else {
  $script:ConfigDirectory = Join-Path (Join-Path $script:HomeDirectory '.config') 'ar0xmirror'
}
$script:ConfigPath = Join-Path $script:ConfigDirectory 'config'
$script:HistoryPath = Join-Path $script:ConfigDirectory 'history'
$script:LogDirectory = Join-Path $script:ConfigDirectory 'logs'
$script:DefaultDestination = Join-Path $script:HomeDirectory 'Downloads'
$script:WgetPath = ''
$script:Capabilities = @{}
$script:DestinationAbsolute = ''
$script:TargetPath = ''
$script:LogPath = ''
$script:WgetArguments = @()
$script:WgetExitCode = 1
$script:MirrorExitCode = 1
$script:LastMirror = $null
$script:MainExitCode = 1

function New-DefaultSettings {
  return @{
    Destination = $script:DefaultDestination
    Mode = 'site'
    Depth = ''
    Wait = '0'
    Limit = ''
    Agent = ''
    Domains = ''
    Robots = $true
    ExtraArgs = @()
  }
}

$script:Settings = New-DefaultSettings

function Show-Usage {
  $text = @"
ar0x mirror $script:Version (Windows PowerShell) - mirror a website with GNU Wget

usage:
  ar0xmirror.ps1                      interactive menu
  ar0xmirror.ps1 example.com          start with a site prefilled
  ar0xmirror.ps1 example.com --yes    mirror immediately, no menus
  ar0xmirror.cmd example.com -y       CMD launcher equivalent

options:
  -y, --yes             run now with saved settings and command-line overrides
  -o, --out DIR         destination folder (default: ~/Downloads)
  -d, --depth N         full-site crawl depth (0 = unlimited)
  -w, --wait SEC        randomized wait between requests, in seconds
  -r, --limit RATE      bandwidth limit, such as 500k or 2m
  -u, --agent UA        chrome | firefox | safari | mobile | text | custom
  -D, --domains LIST    additional comma-separated domains for site mode
      --page, --single  single page plus required assets
      --ignore-robots   do not obey robots.txt
      --plain           plain output for scripts, pipes, and CI
      --no-color        disable colours (NO_COLOR is also respected)
      --history         print mirror history
  -h, --help            show this help
  -v, --version         show version
  -- FLAGS...           pass additional flags directly to Wget

Windows notes:
  Use ~\Downloads or a full path such as C:\Sites for destinations.
  URLs with ports use '+' in the local host folder when Wget supports
  --restrict-file-names=windows (for example, example.com+8080).

files:   %LOCALAPPDATA%\ar0xmirror\{config,history,logs\}
env:     AR0X_PORT (preview port, default 8000) and NO_COLOR

examples:
  ar0xmirror.cmd example.com -y -o ~\Sites -w 1 -r 2m
  ar0xmirror.cmd blog.example.com --depth 3
  ar0xmirror.cmd example.com/pricing --page
  ar0xmirror.cmd example.com -y -- --no-check-certificate
"@
  Write-Line $text
}

function Expand-Destination {
  param([Parameter(Mandatory = $true)][string]$Path)

  $expanded = $Path.Trim()
  if ($expanded -eq '~') {
    $expanded = $script:HomeDirectory
  } elseif ($expanded.StartsWith('~/') -or $expanded.StartsWith('~\')) {
    $expanded = Join-Path $script:HomeDirectory $expanded.Substring(2)
  }
  try {
    return $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($expanded)
  } catch {
    throw "Invalid destination path: $Path"
  }
}

function Ensure-Directory {
  param([Parameter(Mandatory = $true)][string]$Path)
  if (-not [System.IO.Directory]::Exists($Path)) {
    [void][System.IO.Directory]::CreateDirectory($Path)
  }
}

function Test-DirectoryWritable {
  param([Parameter(Mandatory = $true)][string]$Path)
  $testPath = Join-Path $Path ('.ar0xmirror-' + [Guid]::NewGuid().ToString('N') + '.tmp')
  try {
    [System.IO.File]::WriteAllText($testPath, 'ok')
    Remove-Item -LiteralPath $testPath -Force -ErrorAction Stop
    return $true
  } catch {
    if (Test-Path -LiteralPath $testPath) {
      Remove-Item -LiteralPath $testPath -Force -ErrorAction SilentlyContinue
    }
    return $false
  }
}

function ConvertTo-Target {
  param([Parameter(Mandatory = $true)][string]$TargetText)

  $raw = $TargetText.Trim()
  $raw = $raw -replace '[\p{Cc}]', ''
  if ([string]::IsNullOrWhiteSpace($raw) -or $raw.Contains(' ')) {
    throw 'enter a site such as example.com or https://example.com/page'
  }

  $schemeGiven = $false
  if ($raw -match '^([A-Za-z][A-Za-z0-9+.-]*)://') {
    $scheme = $Matches[1].ToLowerInvariant()
    $schemeGiven = $true
    if ($scheme -ne 'http' -and $scheme -ne 'https') {
      throw 'only http:// and https:// targets are supported'
    }
  } else {
    if ($raw.StartsWith('//')) { $raw = $raw.Substring(2) }
    $raw = 'https://' + $raw
  }
  $raw = $raw -replace '#.*$', ''

  $uri = $null
  if (-not [Uri]::TryCreate($raw, [UriKind]::Absolute, [ref]$uri)) {
    throw "'$TargetText' does not look like a site"
  }
  if ($uri.Scheme -ne 'http' -and $uri.Scheme -ne 'https') {
    throw 'only http:// and https:// targets are supported'
  }
  if ($uri.HostNameType -eq [UriHostNameType]::IPv6) {
    throw 'IPv6 targets are not supported; use localhost, an IPv4 address, or a hostname'
  }
  if ($uri.HostNameType -eq [UriHostNameType]::Unknown -or [string]::IsNullOrWhiteSpace($uri.Host)) {
    throw "'$TargetText' does not contain a valid host"
  }
  if (-not [string]::IsNullOrEmpty($uri.UserInfo)) {
    throw 'credentials in URLs are not supported'
  }

  $hostName = $uri.Host.ToLowerInvariant()
  $authority = $hostName
  if (-not $uri.IsDefaultPort) {
    $authority = $authority + ':' + $uri.Port.ToString()
  }
  $path = $uri.PathAndQuery
  if ([string]::IsNullOrEmpty($path)) { $path = '/' }
  $url = $uri.Scheme + '://' + $authority + $path

  return [pscustomobject]@{
    Scheme = $uri.Scheme
    SchemeGiven = $schemeGiven
    HostName = $hostName
    Authority = $authority
    Host = $authority
    Path = $path
    Url = $url
    Site = $authority + $path
    OriginalAuthority = $authority
    Redirected = $false
  }
}

function Resolve-UserAgent {
  param([string]$Name)
  if ([string]::IsNullOrWhiteSpace($Name)) { return '' }
  switch ($Name.ToLowerInvariant()) {
    'chrome'  { return 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36'; break }
    'firefox' { return 'Mozilla/5.0 (Windows NT 10.0; Win64; x64; rv:125.0) Gecko/20100101 Firefox/125.0'; break }
    'safari'  { return 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.4 Safari/605.1.15'; break }
    'mobile'  { return 'Mozilla/5.0 (iPhone; CPU iPhone OS 17_4 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.4 Mobile/15E148 Safari/604.1'; break }
    'text'    { return 'Lynx/2.9.0 libwww-FM/2.14'; break }
    default   { return $Name }
  }
}

function Invoke-HttpProbe {
  param(
    [Parameter(Mandatory = $true)][string]$Url,
    [string]$UserAgent = ''
  )

  $result = @{ Code = 0; FinalUrl = $Url; ContentType = ''; Seconds = '-'; Error = '' }
  $handler = $null
  $client = $null
  $request = $null
  $response = $null
  $stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
  try {
    $handler = [System.Net.Http.HttpClientHandler]::new()
    $handler.AllowAutoRedirect = $true
    $handler.MaxAutomaticRedirections = 10
    $client = [System.Net.Http.HttpClient]::new($handler)
    $client.Timeout = [TimeSpan]::FromSeconds(20)
    $request = [System.Net.Http.HttpRequestMessage]::new([System.Net.Http.HttpMethod]::Get, $Url)
    if (-not [string]::IsNullOrWhiteSpace($UserAgent)) {
      [void]$request.Headers.TryAddWithoutValidation('User-Agent', $UserAgent)
    }
    $response = $client.SendAsync($request, [System.Net.Http.HttpCompletionOption]::ResponseHeadersRead).GetAwaiter().GetResult()
    $result.Code = [int]$response.StatusCode
    if ($null -ne $response.RequestMessage -and $null -ne $response.RequestMessage.RequestUri) {
      $result.FinalUrl = $response.RequestMessage.RequestUri.AbsoluteUri
    }
    if ($null -ne $response.Content -and $null -ne $response.Content.Headers.ContentType) {
      $result.ContentType = $response.Content.Headers.ContentType.MediaType
    }
  } catch {
    $result.Error = $_.Exception.Message
  } finally {
    $stopwatch.Stop()
    $result.Seconds = $stopwatch.Elapsed.TotalSeconds.ToString('0.00', [Globalization.CultureInfo]::InvariantCulture)
    if ($null -ne $response) { $response.Dispose() }
    if ($null -ne $request) { $request.Dispose() }
    if ($null -ne $client) { $client.Dispose() }
    elseif ($null -ne $handler) { $handler.Dispose() }
  }
  return $result
}

function Invoke-SitePreflight {
  param(
    [Parameter(Mandatory = $true)]$Target,
    [string]$UserAgent = ''
  )

  $probe = Invoke-HttpProbe -Url ($Target.Url) -UserAgent $UserAgent
  if ($probe.Code -eq 0 -and -not $Target.SchemeGiven -and $Target.Scheme -eq 'https') {
    $httpUrl = 'http://' + $Target.Authority + $Target.Path
    $httpProbe = Invoke-HttpProbe -Url $httpUrl -UserAgent $UserAgent
    if ($httpProbe.Code -ne 0) {
      $Target.Scheme = 'http'
      $Target.Url = $httpUrl
      $Target.Site = $Target.Authority + $Target.Path
      $probe = $httpProbe
    }
  }

  if ($probe.Code -ne 0) {
    return @{ Target = $Target; Probe = $probe; Fatal = $true }
  }

  if (-not [string]::IsNullOrWhiteSpace($probe.FinalUrl) -and $probe.FinalUrl -ne $Target.Url) {
    try {
      $finalTarget = ConvertTo-Target -TargetText ($probe.FinalUrl)
      $Target.Scheme = $finalTarget.Scheme
      $Target.HostName = $finalTarget.HostName
      $Target.Authority = $finalTarget.Authority
      $Target.Host = $finalTarget.Host
      $Target.Path = $finalTarget.Path
      $Target.Url = $finalTarget.Url
      $Target.Site = $finalTarget.Site
      $Target.Redirected = ($finalTarget.Authority -ne $Target.OriginalAuthority)
    } catch {
      # Keep the original target if a server returns an unusual redirect.
    }
  }
  return @{ Target = $Target; Probe = $probe; Fatal = $false }
}

function Write-ProbeResult {
  param($Probe, $Target)
  if ($Probe.Code -eq 0) {
    Write-Line "status  no response from $($Target.Authority)" 'Red'
    return
  }
  $message = "HTTP $($Probe.Code)"
  if (-not [string]::IsNullOrWhiteSpace($Probe.ContentType)) {
    $message += " - $($Probe.ContentType)"
  }
  if ($Probe.Seconds -ne '-') { $message += " - $($Probe.Seconds)s" }
  $color = 'Green'
  if ($Probe.Code -ge 400) { $color = 'Yellow' }
  Write-Line "status  $message" $color
  if ($Target.Redirected) { Write-Line "via     $($Target.Authority)" 'DarkGray' }
}

function ConvertFrom-ExtraString {
  param([string]$Text)
  $result = [System.Collections.Generic.List[string]]::new()
  $current = [System.Text.StringBuilder]::new()
  $doubleQuoted = $false
  $singleQuoted = $false
  $started = $false
  for ($i = 0; $i -lt $Text.Length; $i++) {
    $char = $Text[$i]
    if ($char -eq '\' -and $doubleQuoted -and ($i + 1) -lt $Text.Length -and $Text[$i + 1] -eq '"') {
      [void]$current.Append('"')
      $i++
      $started = $true
      continue
    }
    if ($char -eq '"' -and -not $singleQuoted) {
      $doubleQuoted = -not $doubleQuoted
      $started = $true
      continue
    }
    if ($char -eq "'" -and -not $doubleQuoted) {
      $singleQuoted = -not $singleQuoted
      $started = $true
      continue
    }
    if ([char]::IsWhiteSpace($char) -and -not $doubleQuoted -and -not $singleQuoted) {
      if ($started) {
        $result.Add($current.ToString())
        [void]$current.Clear()
        $started = $false
      }
      continue
    }
    [void]$current.Append($char)
    $started = $true
  }
  if ($doubleQuoted -or $singleQuoted) { throw 'unclosed quote in extra Wget flags' }
  if ($started) { $result.Add($current.ToString()) }
  return $result.ToArray()
}

function Load-Configuration {
  $script:Settings = New-DefaultSettings
  if (-not (Test-Path -LiteralPath $script:ConfigPath -PathType Leaf)) { return }
  foreach ($line in [System.IO.File]::ReadLines($script:ConfigPath)) {
    $equals = $line.IndexOf('=')
    if ($equals -lt 1) { continue }
    $key = $line.Substring(0, $equals)
    $value = $line.Substring($equals + 1)
    switch ($key) {
      'DEST'    { if (-not [string]::IsNullOrWhiteSpace($value)) { $script:Settings.Destination = $value } }
      'MODE'    { if ($value -eq 'site' -or $value -eq 'page') { $script:Settings.Mode = $value } }
      'DEPTH'   { if ($value -match '^[0-9]+$') { $script:Settings.Depth = $(if ($value -eq '0') { '' } else { $value }) } }
      'WAIT'    { if ($value -match '^[0-9]+(\.[0-9]+)?$') { $script:Settings.Wait = $value } }
      'LIMIT'   { if ($value -match '^[0-9]+[kKmM]?$') { $script:Settings.Limit = $value } }
      'UA'      { $script:Settings.Agent = $value -replace '[\p{Cc}]', '' }
      'DOMAINS' { if ($value -match '^[A-Za-z0-9.,-]*$') { $script:Settings.Domains = $value } }
      'ROBOTS'  { $script:Settings.Robots = ($value -ne 'off') }
      'EXTRA'   {
        if ($value.StartsWith('[') -or $value.StartsWith('"')) {
          try {
            $parsed = ConvertFrom-Json -InputObject $value
            $items = [System.Collections.Generic.List[string]]::new()
            foreach ($item in @($parsed)) {
              if ($null -ne $item) { $items.Add([string]$item) }
            }
            $script:Settings.ExtraArgs = $items.ToArray()
          } catch {
            $script:Settings.ExtraArgs = @(ConvertFrom-ExtraString $value)
          }
        } else {
          $script:Settings.ExtraArgs = @(ConvertFrom-ExtraString $value)
        }
      }
    }
  }
}

function Save-Configuration {
  Ensure-Directory $script:ConfigDirectory
  $extraValues = @()
  if ($null -ne $script:Settings.ExtraArgs) { $extraValues = [string[]]@($script:Settings.ExtraArgs) }
  $extraJson = '[]'
  if ($extraValues.Count -gt 0) { $extraJson = ConvertTo-Json -InputObject $extraValues -Compress }
  if ([string]::IsNullOrEmpty($extraJson) -or $extraJson -eq 'null') { $extraJson = '[]' }
  $depth = $script:Settings.Depth
  $robots = if ($script:Settings.Robots) { 'on' } else { 'off' }
  $lines = [System.Collections.Generic.List[string]]::new()
  $lines.Add("DEST=$($script:Settings.Destination)")
  $lines.Add("MODE=$($script:Settings.Mode)")
  $lines.Add("DEPTH=$depth")
  $lines.Add("WAIT=$($script:Settings.Wait)")
  $lines.Add("LIMIT=$($script:Settings.Limit)")
  $lines.Add("UA=$($script:Settings.Agent)")
  $lines.Add("DOMAINS=$($script:Settings.Domains)")
  $lines.Add("ROBOTS=$robots")
  $lines.Add("EXTRA=$extraJson")
  [System.IO.File]::WriteAllLines($script:ConfigPath, $lines.ToArray(), [System.Text.Encoding]::UTF8)
}

function Reset-Settings {
  $script:Settings = New-DefaultSettings
}

function Parse-Cli {
  param([string[]]$CliArgs)
  $cli = @{
    Command = 'run'
    Target = $null
    Auto = $false
    Plain = $false
    NoColor = $false
    Overrides = @{}
    ExtraArgs = $null
  }
  $count = $CliArgs.Count
  $i = 0
  while ($i -lt $count) {
    $argument = [string]$CliArgs[$i]
    if ($argument -ceq '--') {
      $items = [System.Collections.Generic.List[string]]::new()
      for ($j = $i + 1; $j -lt $count; $j++) { $items.Add([string]$CliArgs[$j]) }
      $cli.ExtraArgs = $items.ToArray()
      break
    }

    $optionName = $argument
    $inlineValue = $null
    if ($argument.StartsWith('--') -and $argument.Contains('=')) {
      $equals = $argument.IndexOf('=')
      $optionName = $argument.Substring(0, $equals)
      $inlineValue = $argument.Substring($equals + 1)
    }

    # Accept both dash forms so forwarded long options are not mistaken for
    # additional Wget flags after the target.
    $canonical = switch -CaseSensitive ($optionName) {
      '-h'              { 'help'; break }
      '--help'          { 'help'; break }
      '-help'           { 'help'; break }
      '-v'              { 'version'; break }
      '--version'       { 'version'; break }
      '-version'        { 'version'; break }
      '--history'       { 'history'; break }
      '-history'        { 'history'; break }
      '-y'              { 'yes'; break }
      '--yes'           { 'yes'; break }
      '-yes'            { 'yes'; break }
      '--plain'         { 'plain'; break }
      '-plain'          { 'plain'; break }
      '--no-color'      { 'no-color'; break }
      '-no-color'       { 'no-color'; break }
      '--page'          { 'page'; break }
      '-page'           { 'page'; break }
      '--single'        { 'page'; break }
      '-single'         { 'page'; break }
      '--ignore-robots' { 'ignore-robots'; break }
      '-ignore-robots'  { 'ignore-robots'; break }
      '-o'              { 'out'; break }
      '--out'           { 'out'; break }
      '-out'            { 'out'; break }
      '-d'              { 'depth'; break }
      '--depth'         { 'depth'; break }
      '-depth'          { 'depth'; break }
      '-w'              { 'wait'; break }
      '--wait'          { 'wait'; break }
      '-wait'           { 'wait'; break }
      '-r'              { 'limit'; break }
      '--limit'         { 'limit'; break }
      '-limit'          { 'limit'; break }
      '-u'              { 'agent'; break }
      '--agent'         { 'agent'; break }
      '-agent'          { 'agent'; break }
      '-D'              { 'domains'; break }
      '--domains'       { 'domains'; break }
      '-domains'        { 'domains'; break }
      default           { $null }
    }

    if ($null -eq $canonical) {
      if ($argument.StartsWith('-')) {
        if ($null -ne $cli.Target) {
          # PowerShell may consume the -- delimiter before invoking a script.
          # Once a site is present, preserve the remaining arguments as Wget flags.
          $items = [System.Collections.Generic.List[string]]::new()
          for ($j = $i; $j -lt $count; $j++) { $items.Add([string]$CliArgs[$j]) }
          $cli.ExtraArgs = $items.ToArray()
          break
        }
        throw "unknown option: $argument"
      }
      if ($null -ne $cli.Target) { throw 'one site at a time' }
      $cli.Target = $argument
      $i++
      continue
    }

    $valueOptions = @('out', 'depth', 'wait', 'limit', 'agent', 'domains')
    if ($valueOptions -contains $canonical) {
      $value = $inlineValue
      if ($null -eq $value) {
        if ($i + 1 -ge $count) { throw "$optionName needs a value" }
        $i++
        $value = [string]$CliArgs[$i]
      }
      switch ($canonical) {
        'out' {
          if ([string]::IsNullOrWhiteSpace($value)) { throw 'empty --out' }
          $cli.Overrides['Destination'] = $value
        }
        'depth' {
          $number = 0
          if ($value -notmatch '^[0-9]+$' -or -not [int]::TryParse($value, [ref]$number)) {
            throw 'depth must be a whole number'
          }
          $cli.Overrides['Depth'] = $(if ($number -eq 0) { '' } else { [string]$number })
        }
        'wait' {
          if ($value -notmatch '^[0-9]+(\.[0-9]+)?$') { throw 'wait must be a number of seconds' }
          $cli.Overrides['Wait'] = $value
        }
        'limit' {
          if ($value -notmatch '^[0-9]+[kKmM]?$') { throw 'limit looks like 500k or 2m' }
          $cli.Overrides['Limit'] = $value
        }
        'agent' { $cli.Overrides['Agent'] = $value -replace '[\p{Cc}]', '' }
        'domains' {
          if ($value -notmatch '^[A-Za-z0-9.,-]*$') { throw 'domains: comma-separated hostnames' }
          $cli.Overrides['Domains'] = $value
        }
      }
      $i++
      continue
    }

    if ($null -ne $inlineValue) { throw "$optionName does not take a value" }
    switch ($canonical) {
      'help'          { $cli.Command = 'help' }
      'version'       { $cli.Command = 'version' }
      'history'       { $cli.Command = 'history' }
      'yes'           { $cli.Auto = $true }
      'plain'         { $cli.Plain = $true }
      'no-color'      { $cli.NoColor = $true }
      'page'          { $cli.Overrides['Mode'] = 'page' }
      'ignore-robots' { $cli.Overrides['Robots'] = $false }
    }
    $i++
  }
  return $cli
}

function Apply-CliOverrides {
  param($Cli)
  foreach ($key in $Cli.Overrides.Keys) {
    $script:Settings[$key] = $Cli.Overrides[$key]
  }
  if ($null -ne $Cli.ExtraArgs) {
    $script:Settings.ExtraArgs = @($Cli.ExtraArgs)
  }
}

function Get-RecentTargets {
  $recent = [System.Collections.Generic.List[object]]::new()
  if (-not (Test-Path -LiteralPath $script:HistoryPath -PathType Leaf)) { return $recent.ToArray() }
  $seen = @{}
  $lines = @([System.IO.File]::ReadLines($script:HistoryPath))
  for ($i = $lines.Count - 1; $i -ge 0; $i--) {
    $parts = $lines[$i].Split("`t")
    if ($parts.Count -lt 2 -or $seen.ContainsKey($parts[1])) { continue }
    $seen[$parts[1]] = $true
    $recent.Add([pscustomobject]@{ Url = $parts[1]; Meta = "$($parts[2]) - $($parts[3])" })
    if ($recent.Count -ge 3) { break }
  }
  return $recent.ToArray()
}

function Show-History {
  if (-not (Test-Path -LiteralPath $script:HistoryPath -PathType Leaf)) {
    Write-Line 'no mirrors yet.'
    return
  }
  $lines = @([System.IO.File]::ReadLines($script:HistoryPath))
  if ($lines.Count -eq 0) { Write-Line 'no mirrors yet.'; return }
  Write-Line 'DATE              SITE                                     FILES      SIZE'
  for ($i = $lines.Count - 1; $i -ge 0; $i--) {
    $parts = $lines[$i].Split("`t")
    if ($parts.Count -lt 4) { continue }
    Write-Line ('{0,-17}  {1,-40}  {2,-10} {3}' -f $parts[0], $parts[1], $parts[2], $parts[3])
  }
}

function Get-WgetCapabilities {
  $command = Get-Command wget -CommandType Application -ErrorAction SilentlyContinue
  if ($null -eq $command) {
    throw 'GNU Wget not found. Install wget.exe and add its folder to PATH.'
  }
  $script:WgetPath = $command.Source
  $versionText = (& $script:WgetPath --version 2>&1 | Out-String)
  if ($versionText -notmatch 'GNU Wget') {
    throw 'GNU Wget required. BusyBox wget and other Wget implementations are not supported.'
  }
  $helpText = (& $script:WgetPath --help 2>&1 | Out-String)
  return @{
    RetryHttp = ($helpText -match 'retry-on-http-error')
    Compression = ($helpText -match '--compression')
    RestrictFileNames = ($helpText -match 'restrict-file-names')
    Version = $versionText
  }
}

function Get-SafeHostName {
  param($Target, $Capabilities)
  $name = $Target.Authority
  if ($Capabilities.RestrictFileNames) { $name = $name.Replace(':', '+') }
  foreach ($invalid in [System.IO.Path]::GetInvalidFileNameChars()) {
    $name = $name.Replace([string]$invalid, '+')
  }
  return $name
}

function Build-WgetArguments {
  param(
    $Target,
    $Settings,
    $Capabilities,
    [string]$DestinationAbsolute
  )

  if ($script:IsWindowsPlatform -and $Target.Authority.Contains(':') -and -not $Capabilities.RestrictFileNames) {
    throw 'This Wget lacks --restrict-file-names=windows. Update GNU Wget to mirror URLs with ports on Windows.'
  }

  $items = [System.Collections.Generic.List[string]]::new()
  if ($Settings.Mode -eq 'page') { $items.Add('-pkEHN') } else { $items.Add('-mkEpnp') }
  $items.Add('-nv')
  $items.Add('-P')
  $items.Add($DestinationAbsolute)
  $items.Add('--tries=4')
  $items.Add('--timeout=30')
  $items.Add('--waitretry=3')
  $items.Add('--retry-connrefused')
  if ($Capabilities.RetryHttp) { $items.Add('--retry-on-http-error=429,503') }
  if ($Capabilities.Compression) { $items.Add('--compression=auto') }
  if ($Capabilities.RestrictFileNames) { $items.Add('--restrict-file-names=windows') }
  if ($Settings.Mode -eq 'site' -and -not [string]::IsNullOrWhiteSpace($Settings.Depth)) {
    $items.Add('-l')
    $items.Add([string]$Settings.Depth)
  }
  $waitNumber = 0.0
  if ([double]::TryParse($Settings.Wait, [Globalization.NumberStyles]::AllowDecimalPoint, [Globalization.CultureInfo]::InvariantCulture, [ref]$waitNumber) -and $waitNumber -gt 0) {
    $items.Add("--wait=$($Settings.Wait)")
    $items.Add('--random-wait')
  }
  if (-not [string]::IsNullOrWhiteSpace($Settings.Limit)) { $items.Add("--limit-rate=$($Settings.Limit)") }
  $agent = Resolve-UserAgent $Settings.Agent
  if (-not [string]::IsNullOrWhiteSpace($agent)) { $items.Add("--user-agent=$agent") }
  if (-not $Settings.Robots) {
    $items.Add('-e')
    $items.Add('robots=off')
  }
  if ($Settings.Mode -eq 'site' -and -not [string]::IsNullOrWhiteSpace($Settings.Domains)) {
    $items.Add('-H')
    $items.Add('-D')
    $items.Add("$($Target.HostName),$($Settings.Domains)")
  }
  $extraItems = @()
  if ($null -ne $Settings.ExtraArgs) { $extraItems = @($Settings.ExtraArgs) }
  foreach ($extra in $extraItems) { $items.Add([string]$extra) }
  $items.Add($Target.Url)
  return $items.ToArray()
}

function New-LogPath {
  param($Target, $Capabilities)
  try {
    Ensure-Directory $script:LogDirectory
    $safeHost = Get-SafeHostName $Target $Capabilities
    $stamp = Get-Date -Format 'yyyyMMdd-HHmmss-fff'
    $path = Join-Path $script:LogDirectory "$safeHost-$stamp.log"
    [System.IO.File]::WriteAllText($path, '')
    $oldLogs = @(Get-ChildItem -LiteralPath $script:LogDirectory -Filter '*.log' -File -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending)
    for ($i = 10; $i -lt $oldLogs.Count; $i++) {
      Remove-Item -LiteralPath $oldLogs[$i].FullName -Force -ErrorAction SilentlyContinue
    }
    return $path
  } catch {
    return (Join-Path ([System.IO.Path]::GetTempPath()) "ar0xmirror-$([Guid]::NewGuid().ToString('N')).log")
  }
}

function Prepare-Run {
  param($Target, $Capabilities)
  $destination = Expand-Destination $script:Settings.Destination
  $safeHost = Get-SafeHostName $Target $Capabilities
  $targetPath = Join-Path $destination $safeHost
  Ensure-Directory $destination
  Ensure-Directory $targetPath
  if (-not (Test-DirectoryWritable $targetPath)) {
    throw "Cannot write to folder: $targetPath"
  }
  $script:DestinationAbsolute = $destination
  $script:TargetPath = $targetPath
  $script:LogPath = New-LogPath $Target $Capabilities
  $script:WgetArguments = Build-WgetArguments $Target $script:Settings $Capabilities $destination
}

function Quote-CommandArgument {
  param([string]$Value)
  if ($Value.Length -eq 0) { return '""' }
  if ($Value -match '[\s"]') { return '"' + $Value.Replace('"', '\"') + '"' }
  return $Value
}

function Format-CommandLine {
  param([string]$FileName, [string[]]$Arguments)
  $parts = [System.Collections.Generic.List[string]]::new()
  $parts.Add($FileName)
  foreach ($argument in $Arguments) { $parts.Add((Quote-CommandArgument $argument)) }
  return [string]::Join(' ', $parts.ToArray())
}

function Write-LogHeader {
  param([string]$LogPath, [string[]]$Arguments)
  $commandText = Format-CommandLine 'wget' $Arguments
  $header = '# ar0xmirror ' + $script:Version + ' (Windows)' + [Environment]::NewLine + '# wget ' + $commandText
  [System.IO.File]::WriteAllText($LogPath, $header + [Environment]::NewLine, [System.Text.Encoding]::UTF8)
}

function Invoke-Wget {
  param([string[]]$Arguments, [string]$LogPath)
  $previousErrorActionPreference = $ErrorActionPreference
  try {
    if (-not (Test-Path -LiteralPath $script:WgetPath -PathType Leaf)) {
      throw 'Wget executable was not found.'
    }
    # Windows PowerShell 5.1 can turn redirected native stderr into a
    # terminating error when ErrorActionPreference is Stop. Wget also uses
    # stderr for ordinary progress, so scope Continue to this invocation.
    $ErrorActionPreference = 'Continue'
    $PSNativeCommandUseErrorActionPreference = $false
    if ($script:PlainMode) {
      & $script:WgetPath @Arguments 2>&1 |
        ForEach-Object { [string]$_ } |
        Tee-Object -FilePath $LogPath -Append -ErrorAction Stop
    } else {
      & $script:WgetPath @Arguments 2>&1 |
        ForEach-Object { [string]$_ } |
        Tee-Object -FilePath $LogPath -Append -ErrorAction Stop |
        Out-Host
    }
    $exitCode = $LASTEXITCODE
    if ($null -eq $exitCode) { throw 'Wget did not return an exit code.' }
    $script:WgetExitCode = [int]$exitCode
  } catch {
    Write-ErrorLine "ar0xmirror: could not run Wget: $($_.Exception.Message)"
    $script:WgetExitCode = 1
  } finally {
    $ErrorActionPreference = $previousErrorActionPreference
  }
}

function Get-BrokenLinks {
  param([string]$LogPath)
  $links = [System.Collections.Generic.List[string]]::new()
  if (-not (Test-Path -LiteralPath $LogPath -PathType Leaf)) { return $links.ToArray() }
  $current = ''
  foreach ($line in [System.IO.File]::ReadLines($LogPath)) {
    if ($line -match '^https?://.*:$') {
      $current = $line.Substring(0, $line.Length - 1)
      continue
    }
    if ($line -match 'ERROR [0-9]+') {
      if (-not [string]::IsNullOrEmpty($current) -and $current -notmatch 'robots\.txt$' -and -not $links.Contains($current)) {
        $links.Add($current)
      }
      $current = ''
    }
  }
  return $links.ToArray()
}

function Get-FileReport {
  param([string]$TargetPath, [string]$LogPath)
  $files = @(Get-ChildItem -LiteralPath $TargetPath -Recurse -File -ErrorAction SilentlyContinue)
  $counts = @{ Pages = 0; Styles = 0; Scripts = 0; Images = 0; Fonts = 0; Media = 0; Other = 0 }
  $bytes = [long]0
  foreach ($file in $files) {
    $bytes += [long]$file.Length
    $extension = $file.Extension.TrimStart('.').ToLowerInvariant()
    if ($extension -in @('html', 'htm', 'xhtml', 'php', 'asp', 'aspx', 'jsp')) { $counts.Pages++ }
    elseif ($extension -eq 'css') { $counts.Styles++ }
    elseif ($extension -in @('js', 'mjs', 'json', 'map')) { $counts.Scripts++ }
    elseif ($extension -in @('png', 'jpg', 'jpeg', 'gif', 'webp', 'svg', 'ico', 'avif', 'bmp')) { $counts.Images++ }
    elseif ($extension -in @('woff', 'woff2', 'ttf', 'otf', 'eot')) { $counts.Fonts++ }
    elseif ($extension -in @('mp4', 'webm', 'mp3', 'ogg', 'wav', 'mov', 'm4a', 'm4v', 'flac')) { $counts.Media++ }
    else { $counts.Other++ }
  }
  $broken = @(Get-BrokenLinks $LogPath)
  return @{
    Files = $files.Count
    Bytes = $bytes
    Pages = $counts.Pages
    Styles = $counts.Styles
    Scripts = $counts.Scripts
    Images = $counts.Images
    Fonts = $counts.Fonts
    Media = $counts.Media
    Other = $counts.Other
    Broken = $broken
    BrokenCount = $broken.Count
  }
}

function Format-Bytes {
  param([double]$Bytes)
  if ($Bytes -lt 1024) { return ('{0} B' -f [int]$Bytes) }
  $units = @('B', 'KB', 'MB', 'GB', 'TB')
  $value = [double]$Bytes
  $index = 0
  while ($value -ge 1024 -and $index -lt $units.Count - 1) {
    $value /= 1024
    $index++
  }
  return ('{0:N1} {1}' -f $value, $units[$index])
}

function Format-Duration {
  param([TimeSpan]$Elapsed)
  $total = [int]$Elapsed.TotalSeconds
  if ($total -ge 3600) {
    return ('{0}:{1:D2}:{2:D2}' -f [int]($total / 3600), [int](($total % 3600) / 60), $total % 60)
  }
  return ('{0:D2}:{1:D2}' -f [int]($total / 60), $total % 60)
}

function Add-History {
  param($Target, $Report, [string]$Destination)
  try {
    Ensure-Directory $script:ConfigDirectory
    $date = Get-Date -Format 'yyyy-MM-dd HH:mm'
    $safeDestination = $Destination.Replace("`t", ' ').Replace("`r", ' ').Replace("`n", ' ')
    $line = $date + "`t" + $Target.Url + "`t" + $Report.Files + ' files' + "`t" + (Format-Bytes $Report.Bytes) + "`t" + $safeDestination
    Add-Content -LiteralPath $script:HistoryPath -Value $line -Encoding UTF8
  } catch {
    Write-Line 'warning: could not save mirror history' 'Yellow'
  }
}

function Write-MirrorReport {
  param($Target, $Report, [TimeSpan]$Elapsed, [int]$WgetExitCode, [string]$Destination)
  $script:LastReportSuccess = ($WgetExitCode -eq 0 -or ($WgetExitCode -eq 8 -and $Report.Files -gt 0))
  $success = $script:LastReportSuccess
  if ($WgetExitCode -eq 130) {
    Write-Line 'MIRROR INTERRUPTED' 'Yellow'
  } elseif ($success) {
    Write-Line 'MIRROR COMPLETE' 'Green'
  } else {
    Write-Line "MIRROR FAILED - Wget exit $WgetExitCode" 'Red'
  }
  Write-Line "  site    $($Target.Authority)"
  Write-Line "  files   $($Report.Files) ($($Report.Pages) pages)"
  Write-Line "  size    $(Format-Bytes $Report.Bytes)"
  Write-Line "  time    $(Format-Duration -Elapsed $Elapsed)"
  Write-Line "  saved   $script:TargetPath"
  if ($Report.BrokenCount -gt 0 -and $success) {
    Write-Line "  broken  $($Report.BrokenCount) link(s)" 'Yellow'
    $shownBroken = @($Report.Broken | Select-Object -First 5)
    foreach ($link in $shownBroken) { Write-Line "          $link" 'DarkGray' }
  }
  Write-Line "  log     $script:LogPath" 'DarkGray'
}

function Invoke-Mirror {
  param($Target)
  $script:LastMirror = $null
  try {
    Prepare-Run $Target $script:Capabilities
  } catch {
    Write-ErrorLine "ar0xmirror: $($_.Exception.Message)"
    $script:MirrorExitCode = 1
    return
  }

  Write-LogHeader $script:LogPath $script:WgetArguments
  if ($script:PlainMode) {
    Write-Line "into    $script:TargetPath"
    Write-Line "log     $script:LogPath"
    Write-Line ''
  } else {
    Write-Line "Mirroring $($Target.Url)" 'Cyan'
    Write-Line "into    $script:TargetPath" 'DarkGray'
  }
  $stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
  Invoke-Wget $script:WgetArguments $script:LogPath
  $stopwatch.Stop()
  $report = Get-FileReport $script:TargetPath $script:LogPath
  # Keep the TimeSpan intact. Positional argument-mode parsing can split
  # $stopwatch.Elapsed.TotalSeconds and bind its text (for example 00:01)
  # to an integer parameter instead of passing numeric seconds.
  $elapsed = $stopwatch.Elapsed
  Write-MirrorReport -Target $Target -Report $report -Elapsed $elapsed -WgetExitCode $script:WgetExitCode -Destination $script:DestinationAbsolute
  $success = $script:LastReportSuccess
  $script:LastMirror = @{
    Target = $Target
    TargetPath = $script:TargetPath
    DestinationPath = $script:DestinationAbsolute
    LogPath = $script:LogPath
    HostFolder = (Get-SafeHostName $Target $script:Capabilities)
    Success = $success
  }
  if ($success) { Add-History $Target $report $script:DestinationAbsolute }
  if ($script:WgetExitCode -eq 130) { $script:MirrorExitCode = 130 }
  elseif ($success) { $script:MirrorExitCode = 0 }
  else { $script:MirrorExitCode = 1 }
}

function Read-InitialTarget {
  $recent = @(Get-RecentTargets)
  if ($recent.Count -gt 0) {
    Write-Line 'Recent sites:' 'DarkGray'
    for ($i = 0; $i -lt $recent.Count; $i++) {
      Write-Line "  $($i + 1)  $($recent[$i].Url)  $($recent[$i].Meta)" 'DarkGray'
    }
  }
  $value = Read-Host 'Site to mirror'
  if ([string]::IsNullOrWhiteSpace($value) -and $recent.Count -gt 0) { $value = $recent[0].Url }
  if ([string]::IsNullOrWhiteSpace($value)) { return $null }
  return (ConvertTo-Target $value)
}

function Show-InteractiveSettings {
  param($Target)
  $dirty = $false
  while ($true) {
    Write-Line ''
    Write-Line 'READY TO MIRROR' 'Cyan'
    Write-Line "  site    $($Target.Site)"
    Write-Line "  mode    $($script:Settings.Mode)"
    Write-Line "  into    $($script:Settings.Destination)\$((Get-SafeHostName $Target $script:Capabilities))"
    if (-not [string]::IsNullOrWhiteSpace($script:Settings.Depth)) { Write-Line "  depth   $($script:Settings.Depth)" }
    if ($script:Settings.Wait -ne '0') { Write-Line "  wait    $($script:Settings.Wait)s (randomized)" }
    if (-not [string]::IsNullOrWhiteSpace($script:Settings.Limit)) { Write-Line "  limit   $($script:Settings.Limit)/s" }
    if (-not [string]::IsNullOrWhiteSpace($script:Settings.Agent)) { Write-Line "  agent   $($script:Settings.Agent)" }
    if (-not [string]::IsNullOrWhiteSpace($script:Settings.Domains) -and $script:Settings.Mode -eq 'site') { Write-Line "  cdn     $($script:Settings.Domains)" }
    if (-not $script:Settings.Robots) { Write-Line '  robots  ignored' 'Yellow' }
    if (@($script:Settings.ExtraArgs).Count -gt 0) { Write-Line "  extra   $($script:Settings.ExtraArgs -join ' ')" }
    Write-Line 'Enter=start - f=folder - m=mode - l=depth - w=wait - r=rate' 'DarkGray'
    Write-Line 'u=agent - c=domains - t=robots - x=flags - z=reset - b=site - q=quit' 'DarkGray'
    try {
      $destination = Expand-Destination $script:Settings.Destination
      $arguments = Build-WgetArguments $Target $script:Settings $script:Capabilities $destination
      Write-Line ("  wget {0}" -f (Format-CommandLine 'wget' $arguments)) 'DarkGray'
    } catch {
      Write-Line "  destination check: $($_.Exception.Message)" 'Yellow'
    }

    $choice = Read-Host 'Setting'
    if ($null -eq $choice) { return 'quit' }
    $choice = $choice.Trim().ToLowerInvariant()
    switch ($choice) {
      '' {
        if ($dirty) {
          try { Save-Configuration } catch { Write-Line 'warning: could not save settings' 'Yellow' }
        }
        return 'start'
      }
      'q' { return 'quit' }
      'b' { return 'back' }
      'z' { Reset-Settings; $dirty = $true; continue }
      'm' { $script:Settings.Mode = $(if ($script:Settings.Mode -eq 'site') { 'page' } else { 'site' }); $dirty = $true; continue }
      't' { $script:Settings.Robots = -not $script:Settings.Robots; $dirty = $true; continue }
      'f' {
        $value = Read-Host 'Destination folder'
        if (-not [string]::IsNullOrWhiteSpace($value)) {
          try { $script:Settings.Destination = Expand-Destination $value; $dirty = $true }
          catch { Write-Line -Text ($_.Exception.Message) -Color 'Red' }
        }
        continue
      }
      'l' {
        $value = Read-Host 'Depth (0 = unlimited; Enter keeps current)'
        if (-not [string]::IsNullOrWhiteSpace($value)) {
          $number = 0
          if ($value -notmatch '^[0-9]+$' -or -not [int]::TryParse($value, [ref]$number)) { Write-Line 'Depth must be a whole number.' 'Red'; continue }
          $script:Settings.Depth = $(if ($number -eq 0) { '' } else { [string]$number })
          $dirty = $true
        }
        continue
      }
      'w' {
        $value = Read-Host 'Wait seconds (0 disables; Enter keeps current)'
        if (-not [string]::IsNullOrWhiteSpace($value)) {
          if ($value -notmatch '^[0-9]+(\.[0-9]+)?$') { Write-Line 'Wait must be a number of seconds.' 'Red'; continue }
          $script:Settings.Wait = $value
          $dirty = $true
        }
        continue
      }
      'r' {
        $value = Read-Host 'Rate limit (empty = off)'
        if ($value -ne '') {
          if ($value -notmatch '^[0-9]+[kKmM]?$') { Write-Line 'Rate limit format: 500k or 2m.' 'Red'; continue }
          $script:Settings.Limit = $value
        } else { $script:Settings.Limit = '' }
        $dirty = $true
        continue
      }
      'u' {
        $value = Read-Host 'Agent (chrome, firefox, safari, mobile, text, custom; empty = default)'
        $script:Settings.Agent = $value -replace '[\p{Cc}]', ''
        $dirty = $true
        continue
      }
      'c' {
        $value = (Read-Host 'Additional domains (comma-separated; empty = none)').Replace(' ', '')
        if ($value -notmatch '^[A-Za-z0-9.,-]*$') { Write-Line 'Domains: comma-separated hostnames.' 'Red'; continue }
        $script:Settings.Domains = $value
        $dirty = $true
        continue
      }
      'x' {
        $value = Read-Host 'Extra Wget flags (empty = none)'
        try { $script:Settings.ExtraArgs = @(ConvertFrom-ExtraString $value); $dirty = $true }
        catch { Write-Line -Text ($_.Exception.Message) -Color 'Red' }
        continue
      }
      default { Write-Line 'Unknown setting.' 'Yellow' }
    }
  }
}

function Open-Path {
  param([Parameter(Mandatory = $true)][string]$Path)
  try {
    if ($script:IsWindowsPlatform) {
      Start-Process -FilePath $Path -ErrorAction Stop
    } else {
      Start-Process -FilePath 'xdg-open' -ArgumentList $Path -ErrorAction Stop
    }
  } catch {
    Write-Line "Could not open: $Path" 'Yellow'
  }
}

function Get-FreePort {
  $startPort = 8000
  if ($env:AR0X_PORT -match '^[0-9]+$' -and [int]$env:AR0X_PORT -gt 0 -and [int]$env:AR0X_PORT -le 65535) {
    $startPort = [int]$env:AR0X_PORT
  }
  # Match the Bash tool: try the requested port and then the next 29 ports.
  for ($offset = 0; $offset -lt 30; $offset++) {
    $port = $startPort + $offset
    if ($port -gt 65535) { break }
    $listener = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, $port)
    try {
      $listener.Start()
      return $port
    } catch {
      # The port is occupied; try the next one.
    } finally {
      try { $listener.Stop() } catch { }
    }
  }
  # Last resort: ask the operating system for an available ephemeral port.
  $listener = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, 0)
  try {
    $listener.Start()
    $endpoint = $listener.LocalEndpoint -as [System.Net.IPEndPoint]
    return $endpoint.Port
  } finally {
    $listener.Stop()
  }
}

function Find-Python {
  foreach ($name in @('py', 'python3', 'python')) {
    $command = Get-Command $name -CommandType Application -ErrorAction SilentlyContinue
    if ($null -eq $command) { continue }
    $version = (& $($command.Source) --version 2>&1 | Out-String)
    if ($version -match 'Python 3\.') { return $command }
  }
  return $null
}

function Start-Preview {
  param($Run)
  $python = Find-Python
  if ($null -eq $python) {
    Write-Line 'Python 3 is not installed; browse to the mirror folder instead.' 'Yellow'
    return
  }
  $port = Get-FreePort
  $process = $null
  $pythonArguments = @()
  if ($python.Name -match '^py(\.exe)?$') { $pythonArguments += '-3' }
  $pythonArguments += @('-m', 'http.server', [string]$port, '--bind', '127.0.0.1')
  try {
    $process = Start-Process -FilePath $python.Source -ArgumentList $pythonArguments -WorkingDirectory $Run.DestinationPath -WindowStyle Hidden -PassThru -ErrorAction Stop
    Start-Sleep -Seconds 1
    if ($process.HasExited) { throw 'The preview server exited immediately.' }
    $url = "http://127.0.0.1:$port/$($Run.HostFolder)/"
    Write-Line "Serving $url" 'Cyan'
    Open-Path $url
    Write-Host 'Press any key to stop the preview server...'
    [void][Console]::ReadKey($true)
  } catch {
    Write-Line "Could not start preview: $($_.Exception.Message)" 'Yellow'
  } finally {
    if ($null -ne $process -and -not $process.HasExited) {
      $process.Kill()
      $process.WaitForExit()
    }
  }
}

function Read-SingleKey {
  try {
    $key = [Console]::ReadKey($true)
    if ($key.Key -eq [ConsoleKey]::Enter) { return '' }
    return [string]$key.KeyChar
  } catch {
    return (Read-Host)
  }
}

function Show-PostActions {
  param($Run)
  while ($true) {
    Write-Host 'o=open - s=serve - l=log - m=mirror another - any other key=exit'
    $key = Read-SingleKey
    if ([string]::IsNullOrEmpty($key)) { return 'exit' }
    switch ($key.ToLowerInvariant()) {
      'o' {
        $what = $Run.TargetPath
        $index = Join-Path $Run.TargetPath 'index.html'
        if (Test-Path -LiteralPath $index -PathType Leaf) { $what = $index }
        Open-Path $what
      }
      's' { Start-Preview $Run }
      'l' {
        Write-Host "Log: $($Run.LogPath)"
        if (Test-Path -LiteralPath $Run.LogPath -PathType Leaf) {
          Get-Content -LiteralPath $Run.LogPath -Tail 15 | ForEach-Object { Write-Host "  $_" }
        }
      }
      'm' { return 'again' }
      default { return 'exit' }
    }
  }
}

function Invoke-Ar0xMirror {
  param([string[]]$CliArgs)
  try {
    $cli = Parse-Cli $CliArgs
  } catch {
    Write-ErrorLine "ar0xmirror: $($_.Exception.Message)"
    Write-ErrorLine "Try 'ar0xmirror.ps1 --help'."
    $script:MainExitCode = 2
    return
  }

  $script:PlainMode = $cli.Plain -or [Console]::IsOutputRedirected -or [Console]::IsInputRedirected
  $script:NoColor = $cli.NoColor -or [Console]::IsOutputRedirected
  if ($env:NO_COLOR) { $script:NoColor = $true }

  if ($cli.Command -eq 'help') { Show-Usage; $script:MainExitCode = 0; return }
  if ($cli.Command -eq 'version') { Write-Line "ar0x mirror $script:Version (Windows)"; $script:MainExitCode = 0; return }
  if ($cli.Command -eq 'history') { Show-History; $script:MainExitCode = 0; return }

  try {
    Load-Configuration
    Apply-CliOverrides $cli
  } catch {
    Write-ErrorLine "ar0xmirror: could not load settings: $($_.Exception.Message)"
    $script:MainExitCode = 1
    return
  }

  $target = $null
  if (-not [string]::IsNullOrWhiteSpace([string]$cli.Target)) {
    try { $target = ConvertTo-Target $cli.Target }
    catch {
      Write-ErrorLine "ar0xmirror: $($_.Exception.Message)"
      $script:MainExitCode = 2
      return
    }
  }

  try {
    $script:Capabilities = Get-WgetCapabilities
  } catch {
    Write-ErrorLine "ar0xmirror: $($_.Exception.Message)"
    $script:MainExitCode = 1
    return
  }

  if ($script:PlainMode) {
    if ($null -eq $target) {
      Write-ErrorLine 'ar0xmirror: plain mode needs a site, for example: ar0xmirror.ps1 example.com --plain'
      $script:MainExitCode = 2
      return
    }
    Write-Line "ar0xmirror $script:Version"
    Write-Line "check   $($target.Site)"
    $agent = Resolve-UserAgent $script:Settings.Agent
    if ([string]::IsNullOrWhiteSpace($agent)) { $agent = "Wget/$script:Version" }
    $preflight = Invoke-SitePreflight -Target $target -UserAgent $agent
    $target = $preflight.Target
    Write-ProbeResult -Probe ($preflight.Probe) -Target $target
    if ($preflight.Fatal) { $script:MainExitCode = 1; return }
    Invoke-Mirror -Target $target
    $script:MainExitCode = $script:MirrorExitCode
    return
  }

  while ($true) {
    if ($null -eq $target) {
      try { $target = Read-InitialTarget }
      catch { Write-ErrorLine "ar0xmirror: $($_.Exception.Message)"; $script:MainExitCode = 2; return }
      if ($null -eq $target) { $script:MainExitCode = 0; return }
    }

    Write-Line "Checking $($target.Url) ..." 'DarkGray'
    $agent = Resolve-UserAgent $script:Settings.Agent
    if ([string]::IsNullOrWhiteSpace($agent)) { $agent = 'Wget' }
    $preflight = Invoke-SitePreflight -Target $target -UserAgent $agent
    $target = $preflight.Target
    Write-ProbeResult -Probe ($preflight.Probe) -Target $target
    if ($preflight.Fatal) {
      if ($cli.Auto) { $script:MainExitCode = 1; return }
      $answer = Read-Host 'No response. Try anyway? [y/N]'
      if ($answer -notmatch '^[yY]') { $target = $null; continue }
    }

    if (-not $cli.Auto) {
      $action = Show-InteractiveSettings $target
      if ($action -eq 'back') { $target = $null; continue }
      if ($action -eq 'quit') { $script:MainExitCode = 0; return }
    }

    Invoke-Mirror -Target $target
    $runCode = $script:MirrorExitCode
    if ($cli.Auto) { $script:MainExitCode = $runCode; return }
    if ($null -eq $script:LastMirror) { $script:MainExitCode = $runCode; return }
    $postAction = Show-PostActions $script:LastMirror
    if ($postAction -eq 'again') { $target = $null; continue }
    $script:MainExitCode = $runCode
    return
  }
}

try {
  Invoke-Ar0xMirror -CliArgs @($args)
} catch {
  Write-ErrorLine "ar0xmirror: $($_.Exception.Message)"
  $script:MainExitCode = 1
}
exit $script:MainExitCode
