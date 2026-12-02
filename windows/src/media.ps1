# Lê a central de mídia do Windows (SMTC) e escreve uma linha JSON por segundo:
# música, artista, posição, duração, se está tocando e a capa (base64, só quando a música muda).
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Runtime.WindowsRuntime
$asTask = ([System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object {
  $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1'
})[0]
function Await($op, [type]$type) {
  $task = $asTask.MakeGenericMethod($type).Invoke($null, @($op))
  $task.Wait(-1) | Out-Null
  $task.Result
}
$null = [Windows.Media.Control.GlobalSystemMediaTransportControlsSessionManager, Windows.Media.Control, ContentType = WindowsRuntime]
$null = [Windows.Storage.Streams.IRandomAccessStreamWithContentType, Windows.Storage.Streams, ContentType = WindowsRuntime]
$asStream = [System.IO.WindowsRuntimeStreamExtensions].GetMethod('AsStreamForRead', [type[]]@([Windows.Storage.Streams.IInputStream]))
$mgr = Await ([Windows.Media.Control.GlobalSystemMediaTransportControlsSessionManager]::RequestAsync()) ([Windows.Media.Control.GlobalSystemMediaTransportControlsSessionManager])

$lastKey = ''
while ($true) {
  $out = @{ running = $false }
  try {
    $s = $mgr.GetSessions() | Where-Object { $_.SourceAppUserModelId -like '*Spotify*' } | Select-Object -First 1
    if ($s) {
      $p = Await ($s.TryGetMediaPropertiesAsync()) ([Windows.Media.Control.GlobalSystemMediaTransportControlsSessionMediaProperties])
      $tl = $s.GetTimelineProperties()
      $pb = $s.GetPlaybackInfo()
      $playing = "$($pb.PlaybackStatus)" -eq 'Playing'
      $pos = $tl.Position.TotalSeconds
      # A posição só é atualizada em eventos; soma o tempo que passou desde então.
      if ($playing -and $tl.LastUpdatedTime.Year -gt 2000) { $pos += ([DateTimeOffset]::Now - $tl.LastUpdatedTime).TotalSeconds }
      $dur = ($tl.EndTime - $tl.StartTime).TotalSeconds
      $out = @{ running = $true; title = $p.Title; artist = $p.Artist; playing = $playing; pos = [math]::Max(0, [math]::Min($pos, $dur)); dur = $dur }
      $key = "$($p.Title)|$($p.Artist)"
      if ($key -ne $lastKey -and $p.Thumbnail) {
        try {
          $stream = Await ($p.Thumbnail.OpenReadAsync()) ([Windows.Storage.Streams.IRandomAccessStreamWithContentType])
          # Chamada por reflexão: o PowerShell 5.1 não converte o objeto COM para IInputStream sozinho.
          $net = $asStream.Invoke($null, @($stream))
          $ms = New-Object System.IO.MemoryStream
          $net.CopyTo($ms)
          $out.art = 'data:image/png;base64,' + [Convert]::ToBase64String($ms.ToArray())
          $ms.Dispose(); $net.Dispose()
        } catch { $out.artError = "$($_.Exception.Message)" }
        $lastKey = $key
      }
    }
  } catch { $out = @{ running = $false; error = "$($_.Exception.Message)" } }
  [Console]::Out.WriteLine(($out | ConvertTo-Json -Compress))
  [Console]::Out.Flush()
  Start-Sleep -Milliseconds 1000
}
