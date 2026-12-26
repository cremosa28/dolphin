# SPDX-License-Identifier: GPL-2.0-or-later
# Read-only provisioning preflight. Does not display identity, device IDs or profile contents.
[CmdletBinding(DefaultParameterSetName='File')]
param(
  [Parameter(Mandatory=$true, ParameterSetName='File')][string]$Path,
  [Parameter(Mandatory=$true, ParameterSetName='Test')][switch]$SelfTest
)
$ErrorActionPreference='Stop'
function Get-CapabilityReport([byte[]]$XmlBytes) {
  $settings=New-Object System.Xml.XmlReaderSettings
  $settings.DtdProcessing=[System.Xml.DtdProcessing]::Ignore
  $settings.XmlResolver=$null
  $stream=New-Object IO.MemoryStream(,$XmlBytes)
  $reader=[System.Xml.XmlReader]::Create($stream,$settings)
  try {
    $xml=New-Object System.Xml.XmlDocument
    $xml.XmlResolver=$null
    $xml.Load($reader)
  } finally { $reader.Dispose(); $stream.Dispose() }
  $ent=$xml.SelectSingleNode("/plist/dict/key[.='Entitlements']/following-sibling::*[1][self::dict]")
  if (!$ent) { throw 'No Entitlements dictionary in profile' }
  $ne=$ent.SelectSingleNode("key[.='com.apple.developer.networking.networkextension']/following-sibling::*[1][self::array]")
  $debug=$ent.SelectSingleNode("key[.='get-task-allow']/following-sibling::*[1]")
  $groups=$ent.SelectSingleNode("key[.='com.apple.security.application-groups']/following-sibling::*[1][self::array]")
  $expires=$xml.SelectSingleNode("/plist/dict/key[.='ExpirationDate']/following-sibling::*[1][self::date]")
  $valid=$null
  if ($expires) { $valid=([DateTimeOffset]::Parse($expires.InnerText) -gt [DateTimeOffset]::UtcNow) }
  [pscustomobject]@{
    PacketTunnelGranted=[bool]($ne -and $ne.SelectSingleNode("string[.='packet-tunnel-provider']"))
    DebuggingGranted=[bool]($debug -and $debug.Name -eq 'true')
    AppGroupsGranted=[bool]($groups -and $groups.SelectSingleNode('string'))
    NotExpired=$valid
  }
}
function Read-Profile([byte[]]$Bytes) {
  Add-Type -AssemblyName System.Security
  $cms=New-Object System.Security.Cryptography.Pkcs.SignedCms
  $cms.Decode($Bytes)
  # This is a structure/permission inspection, not a trust or code signature check.
  Get-CapabilityReport $cms.ContentInfo.Content
}
if ($SelfTest) {
  $prefix='<?xml version="1.0"?><plist><dict><key>Entitlements</key><dict>'
  $suffix='</dict></dict></plist>'
  $test1=Get-CapabilityReport ([Text.Encoding]::UTF8.GetBytes($prefix+'<key>get-task-allow</key><true/>'+$suffix))
  if ($test1.PacketTunnelGranted -or !$test1.DebuggingGranted -or $test1.AppGroupsGranted) { throw 'Free-like profile test failed' }
  $test2=Get-CapabilityReport ([Text.Encoding]::UTF8.GetBytes($prefix+'<key>com.apple.developer.networking.networkextension</key><array><string>packet-tunnel-provider</string></array><key>get-task-allow</key><false/>'+$suffix))
  if (!$test2.PacketTunnelGranted -or $test2.DebuggingGranted) { throw 'Tunnel profile test failed' }
  $test3=Get-CapabilityReport ([Text.Encoding]::UTF8.GetBytes($prefix+'<key>com.apple.developer.networking.networkextension</key><array><string>dns-proxy</string></array>'+$suffix))
  if ($test3.PacketTunnelGranted) { throw 'Wrong capability test failed' }
  Write-Output 'PASS: debugging-only, packet tunnel, unrelated network capability'
  return
}
$resolved=(Resolve-Path -LiteralPath $Path).Path
if ([IO.Path]::GetExtension($resolved) -ieq '.ipa') {
  Add-Type -AssemblyName System.IO.Compression.FileSystem
  $zip=[IO.Compression.ZipFile]::OpenRead($resolved)
  try {
    $entries=@($zip.Entries | Where-Object { $_.FullName -match '^Payload/[^/]+\.app/(?:PlugIns/[^/]+\.appex/)?embedded\.mobileprovision$' })
    if ($entries.Count -eq 0) { Write-Output 'INCONCLUSIVE: no embedded provisioning profile (unsigned IPA or profile absent).'; return }
    $i=0
    foreach ($entry in $entries) {
      $i++
      if ($entry.Length -gt 4194304) { throw 'Profile exceeds size limit' }
      $stream=$entry.Open()
      $memory=New-Object IO.MemoryStream
      try { $stream.CopyTo($memory); $report=Read-Profile $memory.ToArray() } finally { $stream.Dispose(); $memory.Dispose() }
      $report | Add-Member NoteProperty Component $(if ($entry.FullName -match '/PlugIns/') {'extension'} else {'app'})
      $report | Add-Member NoteProperty Index $i
      $report | ConvertTo-Json -Compress
    }
  } finally { $zip.Dispose() }
} else {
  if ([IO.Path]::GetExtension($resolved) -ine '.mobileprovision') { throw 'Expected a signed IPA or mobileprovision file' }
  if ((Get-Item -LiteralPath $resolved).Length -gt 4194304) { throw 'Profile exceeds size limit' }
  Read-Profile ([IO.File]::ReadAllBytes($resolved)) | ConvertTo-Json -Compress
}
