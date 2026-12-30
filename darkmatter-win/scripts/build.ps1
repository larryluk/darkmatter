$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
Set-Location $root
$version = '1.2.2'
$config = if ($env:CONFIG) { $env:CONFIG } else { 'Release' }
dotnet build src\DarkMatter.Core\DarkMatter.Core.csproj -c $config --nologo
dotnet build src\DarkMatter.App\DarkMatter.App.csproj -c $config --nologo
if (Test-Path tests\DarkMatter.Tests\DarkMatter.Tests.csproj) {
  dotnet build tests\DarkMatter.Tests\DarkMatter.Tests.csproj -c $config --nologo
}
$out = "src\DarkMatter.App\bin\$config\net48"
if (-not (Test-Path "$out\DarkMatter.exe")) { throw "missing $out\DarkMatter.exe" }
if (Test-Path dist\DarkMatter) { Remove-Item -Recurse -Force dist\DarkMatter }
New-Item -ItemType Directory -Force -Path dist\DarkMatter | Out-Null
Copy-Item -Recurse -Force "$out\*" dist\DarkMatter\
$zip = "dist\DarkMatter-win-$version.zip"
if (Test-Path $zip) { Remove-Item -Force $zip }
Compress-Archive -Path dist\DarkMatter -DestinationPath $zip
Write-Host "== built dist\DarkMatter and $zip =="
