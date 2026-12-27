# Windows PowerShell 5.1 or PowerShell 7. Keys never leave the publisher's account.
[CmdletBinding()]
param(
 [Parameter(Mandatory)][ValidateSet('kepler','the-village','launcher')][string]$Game,
 [switch]$Setup, [string]$Version, [string]$Zip, [string]$Exe,
 [string]$ApproveKeplerKey, [string]$Stage, [switch]$Placeholder,
 [string]$Installer, [string]$NotesFile, [switch]$Backfill, [string]$PublishedUtc,
 [string]$Page, [switch]$PublishPage
)
$ErrorActionPreference='Stop'
$ProgressPreference='SilentlyContinue'
$Game=$Game.ToLowerInvariant()
$repo='Night-Shift-Bros/Launcher'
$utf8=[Text.UTF8Encoding]::new($false)
if($PublishPage -and (!$Page -or $Stage)){throw 'Use -PublishPage with -Page, without -Stage.'}
if($Page -and ($Game -eq 'launcher' -or $Version -or $Zip -or $Setup -or $ApproveKeplerKey -or $Placeholder -or $Installer -or $Backfill -or $NotesFile -or $Exe -or $PublishedUtc)){throw 'Publish pages separately from builds and keys.'}
$localMode=!!$Stage
if($localMode){
 $Stage=[IO.Path]::GetFullPath($Stage)
 [void][IO.Directory]::CreateDirectory($Stage)
}
Add-Type -AssemblyName System.Security
Add-Type -AssemblyName System.IO.Compression.FileSystem
$vault=Join-Path $env:LOCALAPPDATA 'NightShiftBros\ReleaseKeys'
if($env:NSB_TEST_VAULT){
 if(!$localMode){throw 'Test keys cannot publish.'}
 $vault=$env:NSB_TEST_VAULT
}
function New-StudioRsa {
 $p=New-Object Security.Cryptography.CspParameters(24)
 $p.Flags=[Security.Cryptography.CspProviderFlags]::CreateEphemeralKey
 return [Security.Cryptography.RSACryptoServiceProvider]::new(3072,$p)
}
function Open-StudioKey([string]$name) {
 $path=Join-Path $vault "$name.dpapi"
 $rsa=New-StudioRsa
 if(Test-Path -LiteralPath $path){
  $bytes=[Security.Cryptography.ProtectedData]::Unprotect([IO.File]::ReadAllBytes($path),$null,'CurrentUser')
  try{$rsa.ImportCspBlob($bytes)}finally{[array]::Clear($bytes,0,$bytes.Length)}
 }elseif($Setup){
  [void][IO.Directory]::CreateDirectory($vault)
  $bytes=$rsa.ExportCspBlob($true)
  try{$enc=[Security.Cryptography.ProtectedData]::Protect($bytes,$null,'CurrentUser')}finally{[array]::Clear($bytes,0,$bytes.Length)}
  $stream=[IO.File]::Open($path,'CreateNew','Write','None')
  try{$stream.Write($enc,0,$enc.Length)}finally{$stream.Dispose()}
 }else{throw "Run -Game $Game -Setup once on this account."}
 return $rsa
}
function Protect-Entry($entry) {
 $bytes=$utf8.GetBytes(($entry|ConvertTo-Json -Compress -Depth 6))
 $sig=$key.SignData($bytes,'SHA256')
 return ([ordered]@{data=[Convert]::ToBase64String($bytes);signature=[Convert]::ToBase64String($sig)}|ConvertTo-Json -Compress)
}
function Read-Entry([string]$text,[string]$public){
 $rsa=New-StudioRsa
 try{
  $rsa.ImportCspBlob([convert]::FromBase64String($public))
  if(!$rsa.PublicOnly -or $rsa.KeySize -lt 3072){throw 'Expected a public key.'}
  $o=$text|ConvertFrom-Json
  $r=[convert]::FromBase64String($o.data)
  if(!$rsa.VerifyData($r,'SHA256',[convert]::FromBase64String($o.signature))){throw 'Bad signature.'}
  return ($utf8.GetString($r)|ConvertFrom-Json)
 }finally{$rsa.Dispose()}
}
function Invoke-GitHubChecked {
 $out=& gh @args
 if($LASTEXITCODE -ne 0){throw 'GitHub operation failed. Confirm gh auth status and repository access.'}
 return ($out -join [Environment]::NewLine)
}
function Read-Catalog([string]$name){
 if($localMode){
  $file=Join-Path $Stage $name
  if(Test-Path -LiteralPath $file){return @{text=[IO.File]::ReadAllText($file);sha=(Get-FileHash -LiteralPath $file).Hash}}
  return @{text='';sha=''}
 }
 $all=(Invoke-GitHubChecked api "repos/$repo/contents?ref=catalog")|ConvertFrom-Json
 if(!($all|Where-Object name -eq $name)){
  if($name -notin @('launcher.json','the-village.json')){throw 'Missing catalog data.'}
  return @{text='';sha=''}
 }
 $item=(Invoke-GitHubChecked api "repos/$repo/contents/${name}?ref=catalog")|ConvertFrom-Json
 return @{text=$utf8.GetString([convert]::FromBase64String($item.content));sha=$item.sha}
}
function Save-Catalog([string]$name,[string]$value,$old){
 if($localMode){
  if((Read-Catalog $name).sha -ne $old.sha){throw 'Concurrent update.'}
  [IO.File]::WriteAllText((Join-Path $Stage $name),$value,$utf8)
 }else{
  $enc=[Convert]::ToBase64String($utf8.GetBytes($value))
  $who=(Invoke-GitHubChecked api user)|ConvertFrom-Json
  $noReply="$($who.id)+$($who.login)@users.noreply.github.com"
  $actor=@{name=$who.login;email=$noReply}
  $request=@{author=$actor;committer=$actor;branch='catalog';message="Publish $name $Version";content=$enc}
  if($old.sha){$request.sha=$old.sha}
  $tmp=[IO.Path]::GetTempFileName()
  try{
   [IO.File]::WriteAllText($tmp,($request|ConvertTo-Json -Compress -Depth 5),$utf8)
   $null=Invoke-GitHubChecked api --method PUT "repos/$repo/contents/$name" --input $tmp
  }finally{[IO.File]::Delete($tmp)}
 }
 if((Read-Catalog $name).text -cne $value){throw 'Catalog entry did not match. Check before retrying.'}
 Write-Output "Verified $name"
}
function Assert-GameZip([string]$file){
 $z=[IO.Compression.ZipFile]::OpenRead($file)
 try{
  $found=$false; $seen=@{}; $len=0L
  foreach($e in $z.Entries){
   $n=$e.FullName.Replace('\','/').TrimEnd('/')
   if(!$n -or $seen.ContainsKey($n) -or $n -match '(^|/)(\.{1,2}|\.git|\.env[^/]*|[^/]*[. ])(/|$)|[:*?"<>|]|^/|//|\.(dpapi|pfx|key|pem)$|DoNotShip' -or (($e.ExternalAttributes -shr 16) -band 61440) -eq 40960){throw 'Unsafe or private ZIP entry.'}
   $seen[$n]=1; $len+=$e.Length
   if($len -gt 16GB -or $seen.Count -gt 50000){throw 'Archive is too large.'}
   if($n -ceq $Exe -and $n -match '\.exe$'){
    $st=$e.Open()
    try{$found=($st.ReadByte() -eq 77 -and $st.ReadByte() -eq 90)}finally{$st.Dispose()}
   }
  }
  if(!$found){throw 'Executable not found. Use its exact path relative to the ZIP root.'}
 }finally{$z.Dispose()}
}
function Read-PatchNotes {
 if(!$NotesFile){throw 'Supply -NotesFile with approved public release notes in UTF-8.'}
 $notesPath=(Get-Item -LiteralPath $NotesFile).FullName
 if([IO.Path]::GetExtension($notesPath) -notin @('.txt','.md')){throw 'Use a .txt or .md notes file.'}
 $plain=[IO.File]::ReadAllText($notesPath,[Text.UTF8Encoding]::new($false,$true)).Replace([string][char]13,'').Trim()
 if(!$plain -or $utf8.GetByteCount($plain) -gt 1600 -or $plain -match '[\x00-\x08\x0b\x0c\x0e-\x1f]|@(everyone|here)|discord(app)?\.com/api/.+webhooks|-----BEGIN .*PRIVATE KEY|github_pat_|gh[pousr]_' -or ($plain -split '\n').Count -gt 18){throw 'Use 1 to 1600 UTF-8 bytes and up to 18 lines of public patch notes.'}
 return $plain
}
function Get-PublicationTime([string]$tag){
 if($localMode){
  if(!$PublishedUtc){return [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ')}
  $stamp=$PublishedUtc
 }else{
  $stamp=Invoke-GitHubChecked release view $tag -R $repo --json publishedAt --jq '.publishedAt'
 }
 if($stamp -notmatch '^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ$'){throw 'GitHub publication time unavailable.'}
 return [DateTimeOffset]::Parse($stamp).UtcDateTime.ToString('yyyy-MM-ddTHH:mm:ssZ')
}
function Get-StudioHistory($oldEntry,[string]$stamp){
 $rows=@([ordered]@{version=$Version;publishedAt=$stamp;notes=$notes})
 if($oldEntry.history){
  foreach($prior in $oldEntry.history){
   if($rows.Count -ge 20){break}
   if($prior.version -eq $Version){continue}
   $when=[DateTimeOffset]$prior.publishedAt
   $rows+=[ordered]@{version=$prior.version;publishedAt=$when.UtcDateTime.ToString('yyyy-MM-ddTHH:mm:ssZ');notes=$prior.notes}
  }
 }
 return $rows
}
function Set-ReleaseText([string]$tag,[switch]$Create){
 $tmp=[IO.Path]::GetTempFileName()
 try{
  [IO.File]::WriteAllText($tmp,$notes,$utf8)
  if($Create){
   $null=Invoke-GitHubChecked release create $tag -R $repo --target catalog --draft --title "$Game $Version" --notes-file $tmp --latest=false
  }else{
   $null=Invoke-GitHubChecked release edit $tag -R $repo --notes-file $tmp
  }
 }finally{[IO.File]::Delete($tmp)}
}
function Assert-ReleaseText([string]$tag){
 $actual=$utf8.GetString([Convert]::FromBase64String((Invoke-GitHubChecked release view $tag -R $repo --json body --jq '.body | @base64')))
 if($actual.Replace([string][char]13,'').Trim() -cne $notes){throw 'GitHub notes differ. Check the release before retrying.'}
}
function Publish-Binaries([string]$tag,[array]$files){
 if($localMode){
  $dest=Join-Path $Stage $tag
  [void][IO.Directory]::CreateDirectory($dest)
  foreach($f in $files){
   $to=Join-Path $dest $f.Name
   if(!(Test-Path -LiteralPath $to)){[IO.File]::Copy($f.FullName,$to)}
   if((Get-FileHash -LiteralPath $to).Hash -ne (Get-FileHash -LiteralPath $f.FullName).Hash){throw 'Conflicting local release.'}
  }
  return
 }
 $list=(Invoke-GitHubChecked release list -R $repo --limit 100 --json 'tagName,isDraft')|ConvertFrom-Json
 $existing=$list|Where-Object tagName -eq $tag
 if(!$existing){
  Set-ReleaseText $tag -Create
 }
 Assert-ReleaseText $tag
 $release=(Invoke-GitHubChecked release view $tag -R $repo --json 'assets,isDraft')|ConvertFrom-Json
 foreach($f in $files){
  $a=$release.assets|Where-Object name -eq $f.Name
  if(!$a){
   if(!$release.isDraft){throw 'Published tag has different files.'}
   $null=Invoke-GitHubChecked release upload $tag $f.FullName -R $repo
  }elseif($a.digest -ne ('sha256:'+(Get-FileHash -LiteralPath $f.FullName).Hash)){throw 'Existing release has a conflicting digest.'}
 }
 if($release.isDraft){
  $latest=if($Game -eq 'launcher'){'--latest'}else{'--latest=false'}
  $null=Invoke-GitHubChecked release edit $tag --draft=false $latest -R $repo
 }
 foreach($f in $files){
  $temp=[IO.Path]::GetTempFileName()
  try{
   $url="https://github.com/$repo/releases/download/$tag/$($f.Name)"
   & curl.exe -q -fsSL --proto '=https' --proto-redir '=https' --retry 2 -o $temp $url
   if($LASTEXITCODE -ne 0 -or (Get-FileHash -LiteralPath $temp).Hash -ne (Get-FileHash -LiteralPath $f.FullName).Hash){throw 'Public download verification failed. Catalog unchanged.'}
  }finally{[IO.File]::Delete($temp)}
 }
}
if($Page){
 . (Join-Path $PSScriptRoot 'GamePage.ps1')
 Invoke-GamePage
 return
}
$signer=if($Game -eq 'kepler' -and !$Placeholder){'kepler'}else{'studio'}
$key=Open-StudioKey $signer
try{
 $pub=[Convert]::ToBase64String($key.ExportCspBlob($false))
 if($Setup){Write-Output $pub;return}
 $rootPath=Join-Path $PSScriptRoot 'studio.pub'
 $root=[IO.File]::ReadAllText($rootPath).Trim()
 if($signer -eq 'studio' -and $root -cne $pub){throw 'Wrong studio key.'}
 if($Placeholder -and (!$localMode -or $Game -ne 'kepler')){throw 'Only the initial Kepler placeholder can be staged.'}
 $trust=Read-Catalog 'trust.json'
 $previous=if($trust.text){Read-Entry $trust.text $root}
 if($ApproveKeplerKey -or !$previous){
  if($signer -ne 'studio'){throw 'Studio approval required.'}
  if($ApproveKeplerKey){
   $k=New-StudioRsa
   try{$k.ImportCspBlob([Convert]::FromBase64String($ApproveKeplerKey));if(!$k.PublicOnly -or $k.KeySize -ne 3072){throw 'Invalid Kepler key.'}}finally{$k.Dispose()}
  }
  $newTrust=Protect-Entry ([ordered]@{id='trust';revision=1+[int]$previous.revision;kepler=[string]$ApproveKeplerKey})
  Save-Catalog 'trust.json' $newTrust $trust
  if($ApproveKeplerKey){return}
 }elseif($Game -eq 'kepler' -and !$Placeholder -and $previous.kepler -cne $pub){throw 'Ask Floveet to approve the public key returned by -Setup.'}
 $old=Read-Catalog "$Game.json"
 if($Placeholder){
  if($old.text){throw 'Kepler already initialized.'}
  Save-Catalog 'kepler.json' (Protect-Entry @{id='kepler';version='0.0.0'}) $old
  return
 }
 if($Version -notmatch '^(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)$' -or [version]$Version -le [version]'0.0.0'){throw 'Expected a version like 1.0.0.'}
 if(!$localMode -and $PublishedUtc){throw 'Only local tests may override the publication time.'}
 $notes=Read-PatchNotes
 $before=$null
 if($old.text){
  try{$before=Read-Entry $old.text $pub}catch{
   $before=Read-Entry $old.text $root
   if($Game -ne 'kepler' -or $before.version -ne '0.0.0'){throw 'Unexpected signer.'}
  }
  if($before.id -ne $Game){throw 'Wrong product.'}
 }
 if($Backfill){
  if(!$before -or $before.version -ne $Version -or $before.history -or $Version -eq '0.0.0'){throw 'Backfill is only for the existing release without notes.'}
  $tag="$Game-v$Version"
  if(!$localMode){
   $live=(Invoke-GitHubChecked release view $tag -R $repo --json 'body,assets,isDraft')|ConvertFrom-Json
   $match=$live.assets | Where-Object name -eq $before.asset
   if($live.isDraft -or !$match -or $match.digest -ne ('sha256:'+$before.sha256)){throw 'Release mismatch. No backfill.'}
   if($live.body.Trim() -eq 'Windows x64 | Night Shift Bros'){Set-ReleaseText $tag}
   Assert-ReleaseText $tag
  }
  $date=Get-PublicationTime $tag
  $before | Add-Member -NotePropertyName history -NotePropertyValue @(Get-StudioHistory $null $date)
  Save-Catalog "$Game.json" (Protect-Entry $before) $old
  return
 }
 $file=Get-Item -LiteralPath $Zip
 if($file.Length -ge 2GB -or $file.Name -notmatch '^[a-zA-Z0-9][a-zA-Z0-9._-]+$'){throw 'Expected a safe file name and less than 2 GiB.'}
 $tag="$Game-v$Version"
 $sha=(Get-FileHash -LiteralPath $file.FullName).Hash
 $entry=[ordered]@{id=$Game;version=$Version;asset=$file.Name;sha256=$sha;size=$file.Length}
 $files=@($file)
 if($Game -eq 'launcher'){
  $setupFile=Get-Item -LiteralPath $Installer
  if($setupFile.Name -ne 'NightShiftLauncher-win-Setup.exe' -or $file.Name -ne "NightShiftLauncher-$Version-full.nupkg"){throw 'Wrong launcher package.'}
  $entry['feed']=[Convert]::ToBase64String([IO.File]::ReadAllBytes((Join-Path $file.DirectoryName 'releases.win.json')))
  $entry['setupSha256']=(Get-FileHash -LiteralPath $setupFile.FullName).Hash
  $files+=$setupFile
 }else{
  if($file.Extension -ne '.zip'){throw 'Expected a game ZIP.'}
  $Exe=$Exe.Replace('\','/')
  Assert-GameZip $file.FullName
  $entry['exe']=$Exe
 }
 if($before -and [version]$before.version -ge [version]$Version){
  if($before.version -eq $Version -and $before.sha256 -eq $sha -and $before.asset -ceq $file.Name -and
     $before.exe -ceq $entry.exe -and $before.setupSha256 -eq $entry.setupSha256 -and $before.feed -ceq $entry.feed -and
     $before.history -and $before.history[0].notes -ceq $notes){
   Write-Output 'Already published and unchanged.';return
  }
  throw 'Use a new, higher version.'
 }
 Publish-Binaries $tag $files
 $entry['history']=@(Get-StudioHistory $before (Get-PublicationTime $tag))
 $value=Protect-Entry $entry
 if($utf8.GetByteCount($value) -gt 131072){throw 'Catalog too large.'}
 Save-Catalog "$Game.json" $value $old
}finally{$key.Dispose()}

