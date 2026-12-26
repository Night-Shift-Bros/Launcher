# Windows PowerShell 5.1 or PowerShell 7. Keys never leave the publisher's account.
[CmdletBinding()]
param(
 [Parameter(Mandatory)][ValidateSet('kepler','the-village','launcher')][string]$Game,
 [switch]$Setup, [string]$Version, [string]$Zip, [string]$Exe,
 [string]$ApproveKeplerKey, [string]$Stage, [switch]$Placeholder,
 [string]$Installer
)
$ErrorActionPreference='Stop'
$ProgressPreference='SilentlyContinue'
$Game=$Game.ToLowerInvariant()
$repo='Night-Shift-Bros/Launcher'
$utf8=[Text.UTF8Encoding]::new($false)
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
  $guard=@('-f',"author[name]=$($who.login)",'-f',"author[email]=$noReply",'-f',"committer[name]=$($who.login)",'-f',"committer[email]=$noReply")
  if($old.sha){$guard+=@('-f',"sha=$($old.sha)")}
  $null=Invoke-GitHubChecked api --method PUT "repos/$repo/contents/$name" -f 'branch=catalog' -f "message=Publish $name $Version" -f "content=$enc" @guard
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
  $null=Invoke-GitHubChecked release create $tag -R $repo --target catalog --draft --title "$Game $Version" --notes "Windows x64 | Night Shift Bros" --latest=false
 }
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
 $value=Protect-Entry $entry
 if($old.text){
  try{$before=Read-Entry $old.text $pub}catch{
   $before=Read-Entry $old.text $root
   if($Game -ne 'kepler' -or $before.version -ne '0.0.0'){throw 'Unexpected signer.'}
  }
  if($before.id -ne $Game){throw 'Wrong product.'}
  if([version]$before.version -ge [version]$Version){
   if($value -ceq $old.text){Write-Output 'Already published and unchanged.';return}
   throw 'Use a new, higher version.'
  }
 }
 Publish-Binaries $tag $files
 Save-Catalog "$Game.json" $value $old
}finally{$key.Dispose()}

