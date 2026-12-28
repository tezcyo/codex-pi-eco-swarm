#Requires -Version 7.0
param([string]$Source=(Split-Path $PSScriptRoot -Parent),[string]$Destination=(Join-Path (Split-Path $PSScriptRoot -Parent) 'swarm.zip'))
$ErrorActionPreference='Stop'
$pw=(Get-Process -Id $PID).Path
$dir=Join-Path ([IO.Path]::GetTempPath()) ('eco-package-'+[guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($dir)
try {
 $dst=[IO.Path]::GetFullPath($Destination)
 $zip="$dir/candidate.zip"
 $z=[IO.Compression.ZipFile]::Open($zip,[IO.Compression.ZipArchiveMode]::Create)
 try {
  foreach($file in 'SKILL.md','agents/openai.yaml','scripts/find.ps1','references/find-skills.md','scripts/pi.ps1','scripts/review.ps1','scripts/experience.ps1','references/scheduling.md','references/execution.md','references/maintenance.md'){
   [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile($z,(Join-Path $Source "swarm/$file"),"swarm/$file")
  }
  [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile($z,(Join-Path $Source '安装与使用.md'),'安装与使用.md')
  foreach($f in 'experience.md','performance.json'){
   $writer=[IO.StreamWriter]::new($z.CreateEntry("swarm/references/$f").Open(),[Text.UTF8Encoding]::new($false))
   try{if($f -eq 'experience.md'){$writer.WriteLine('# Swarm')}else{$writer.WriteLine('{"schema":1,"rows":{},"recent":[],"legacy":{}}')}}finally{$writer.Dispose()}
  }
 }finally{$z.Dispose()}
 Expand-Archive -LiteralPath $zip -DestinationPath "$dir/unpacked"
 & $pw -NoProfile -File "$PSScriptRoot/Regression.ps1" -Root "$dir/unpacked/swarm"
 if($LASTEXITCODE -ne 0){throw 'Regression failed. Previous ZIP retained.'}
 [IO.File]::Move($zip,$dst,$true)
 "Validated ZIP $dst"
}finally{
 if((Resolve-Path -LiteralPath $dir).ProviderPath -eq [IO.Path]::GetFullPath($dir) -and (Split-Path $dir -Leaf) -match '^eco-package-[a-f0-9]{32}$' -and !(Get-ChildItem -LiteralPath $dir -Recurse -Force -Attributes ReparsePoint)){Remove-Item -LiteralPath $dir -Recurse -Force}
}