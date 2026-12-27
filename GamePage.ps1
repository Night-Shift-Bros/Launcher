# Loaded by Publish.ps1. Keep changes separate from game releases.
function Invoke-PageApi([string]$path,$object,[string]$method='POST'){
 $temp=[IO.Path]::GetTempFileName()
 try{
  [IO.File]::WriteAllText($temp,($object|ConvertTo-Json -Compress -Depth 10),$utf8)
  return ((Invoke-GitHubChecked api --method $method "repos/$repo/git/$path" --input $temp)|ConvertFrom-Json)
 }finally{[IO.File]::Delete($temp)}
}
function Test-PageImage([byte[]]$bytes,[string]$type){
 Add-Type -AssemblyName System.Drawing
 $stream=[IO.MemoryStream]::new($bytes)
 try{
  $im=[Drawing.Image]::FromStream($stream,$false,$true)
  try{
   $expected=if($type -eq 'png'){[Drawing.Imaging.ImageFormat]::Png}else{[Drawing.Imaging.ImageFormat]::Jpeg}
   if($im.RawFormat.Guid -ne $expected.Guid -or [Math]::Max($im.Width,$im.Height) -gt 4096 -or $im.Width*$im.Height -gt 9000000){throw 'Use a PNG or JPG up to 4096 pixels per side and 9 megapixels.'}
  }finally{$im.Dispose()}
 }finally{$stream.Dispose()}
}
function Read-PageMedia([string]$part){
 $types=if($part -eq 'trailer'){@('mp4')}else{@('png','jpg')}
 $result=$null
 foreach($ext in $types){
  $file=Join-Path $source "$part.$ext"
  if(!(Test-Path -LiteralPath $file -PathType Leaf)){continue}
  if($result){throw "Provide only one $part file."}
  $item=Get-Item -LiteralPath $file
  $max=if($ext -eq 'mp4'){32MB}else{5MB}
  if($item.Length -lt 12 -or $item.Length -gt $max -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)){throw "Invalid or oversized $part file."}
  $bytes=[IO.File]::ReadAllBytes($item.FullName)
  if($ext -eq 'mp4'){
   if([Text.Encoding]::ASCII.GetString($bytes,4,4) -cne 'ftyp'){throw 'Expected an MP4 file.'}
  }else{Test-PageImage $bytes $ext}
  $sha=[Security.Cryptography.SHA256]::Create()
  try{$digest=[BitConverter]::ToString($sha.ComputeHash($bytes)).Replace('-','').ToLowerInvariant()}finally{$sha.Dispose()}
  $name="$digest.$ext"
  $media[$name]=$bytes
  $result=[ordered]@{file=$name;size=$bytes.Length}
  Write-Host "  $($item.Name) ($($bytes.Length) bytes)"
 }
 return $result
}
function Invoke-GamePage {
 $folder=Get-Item -LiteralPath $Page
 if(!$folder.PSIsContainer -or ($folder.Attributes -band [IO.FileAttributes]::ReparsePoint)){throw 'Choose a regular page folder.'}
 $source=$folder.FullName
 $inputFile=Get-Item -LiteralPath (Join-Path $source 'page.json')
 if($inputFile.Length -gt 8192 -or ($inputFile.Attributes -band [IO.FileAttributes]::ReparsePoint)){throw 'Expected a small page.json file.'}
 $copy=[IO.File]::ReadAllText($inputFile.FullName,[Text.UTF8Encoding]::new($false,$true))|ConvertFrom-Json
 $limits=@{subtitle=36;description=210;facts=44}
 foreach($n in $limits.Keys){
  $value=$copy.$n
  if($value -isnot [string] -or $value.Length -gt $limits[$n] -or ($n -ne 'facts' -and !$value.Trim()) -or $value -match '[\x00-\x1f\x7f]'){throw "Check $n in page.json. Use one line up to $($limits[$n]) characters."}
 }
 $media=@{}
 Write-Host "Game page for $Game"
 Write-Host $copy.subtitle
 Write-Host $copy.description
 Write-Host $copy.facts
 $cover=Read-PageMedia 'cover'
 $shots=@()
 for($i=1;$i -le 4;$i++){
  $shot=Read-PageMedia "shot$i"
  if($shot){$shots+=$shot}
 }
 $trailer=Read-PageMedia 'trailer'
 if(!$cover){Write-Host 'Using the built-in cover.'}
 if(!$PublishPage -and !$localMode){Write-Output 'Preview only. Nothing uploaded.';return}
 $fileName="$Game-page.json"
 $root=[IO.File]::ReadAllText((Join-Path $PSScriptRoot 'studio.pub')).Trim()
 if($localMode){
  $trustRaw=[IO.File]::ReadAllText((Join-Path $Stage 'trust.json'))
  $oldFile=Join-Path $Stage $fileName
  $oldRaw=if(Test-Path -LiteralPath $oldFile){[IO.File]::ReadAllText($oldFile)}else{''}
 }else{
  $head=(Invoke-GitHubChecked api "repos/$repo/commits/catalog")|ConvertFrom-Json
  $trustRaw=(Read-Catalog 'trust.json').text
  $files=(Invoke-GitHubChecked api "repos/$repo/contents?ref=catalog") | ConvertFrom-Json
  $oldRaw=if($files|Where-Object name -eq $fileName){(Read-Catalog $fileName).text}else{''}
 }
 $trust=Read-Entry $trustRaw $root
 if($trust.id -cne 'trust'){throw 'Unexpected trust file.'}
 $expected=if($Game -eq 'kepler'){$trust.kepler}else{$root}
 if(!$expected){throw 'Publisher key not yet approved.'}
 $signer=if($Game -eq 'kepler'){'kepler'}else{'studio'}
 $key=Open-StudioKey $signer
 try{
  if([Convert]::ToBase64String($key.ExportCspBlob($false)) -cne $expected){throw 'This Windows account does not hold the approved key for this game.'}
  $revision=1
  if($oldRaw){
   $prior=Read-Entry $oldRaw $expected
   if($prior.id -cne $Game -or $prior.schema -cne 'nsb-page-1'){throw 'Incorrect previous page.'}
   $revision=[int]$prior.revision+1
  }
  $entry=[ordered]@{schema='nsb-page-1';id=$Game;revision=$revision;subtitle=$copy.subtitle;description=$copy.description;facts=$copy.facts;cover=$cover;shots=$shots;trailer=$trailer}
  if($oldRaw){
   $entry.revision=$revision-1
   if((Protect-Entry $entry) -ceq $oldRaw.Trim()){Write-Output 'Page already up to date.';return}
   $entry.revision=$revision
  }
  $signed=Protect-Entry $entry
  $check=Read-Entry $signed $expected
  if($check.id -cne $Game -or $check.revision -ne $revision){throw 'Page verification failed.'}
 }finally{$key.Dispose()}
 if($localMode){
  $dir=Join-Path $Stage "pages/$Game"
  [void][IO.Directory]::CreateDirectory($dir)
  foreach($name in $media.Keys){[IO.File]::WriteAllBytes((Join-Path $dir $name),$media[$name])}
  [IO.File]::WriteAllText($oldFile,$signed,$utf8)
  Write-Output "Staged $fileName, revision $revision"
  return
 }
 Write-PageCommit $head $Game $revision $media $fileName $signed
}
function Write-PageCommit($head,$Game,$revision,$media,$fileName,$signed){
 # Git blobs are immutable. Publish a single tree and update the branch only by fast-forward.
 $who=(Invoke-GitHubChecked api user)|ConvertFrom-Json
 $actor=@{name=$who.login;email="$($who.id)+$($who.login)@users.noreply.github.com"}
 $entries=@()
 foreach($name in $media.Keys){
  $blob=Invoke-PageApi 'blobs' @{encoding='base64';content=[Convert]::ToBase64String($media[$name])}
  if(!$blob.sha){throw 'No media blob returned.'}
  $entries+=@{path="pages/$Game/$name";type='blob';mode='100644';sha=$blob.sha}
 }
 $entries+=@{path=$fileName;type='blob';mode='100644';content=$signed}
 $tree=Invoke-PageApi 'trees' @{base_tree=$head.commit.tree.sha;tree=$entries}
 $commit=Invoke-PageApi 'commits' @{message="Update $Game game page (revision $revision)";tree=$tree.sha;parents=@($head.sha);author=$actor;committer=$actor}
 $null=Invoke-PageApi 'refs/heads/catalog' @{sha=$commit.sha;force=$false} 'PATCH'
 if((Read-Catalog $fileName).text -cne $signed){throw 'Check the catalog before retrying.'}
 Write-Output "Published $Game page, revision $revision. Refresh the launcher."
}
