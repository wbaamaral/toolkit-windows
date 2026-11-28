# Projeto: wba-toolkit
# Autor: wbaamaral

function ConvertFrom-WinHttpSetting {
    <#
    .SYNOPSIS
        Interpreta o valor binario WinHttpSettings (ver Get-DropboxProxyConfiguration).
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][AllowEmptyCollection()][byte[]]$Bytes)

    try {
        if ($Bytes.Length -lt 12) { throw "WinHttpSettings com $($Bytes.Length) bytes." }
        $flags = [BitConverter]::ToInt32($Bytes, 8)
        $offset = 12
        $proxy = ''
        $bypass = ''
        if ($Bytes.Length -ge $offset + 4) {
            $len = [BitConverter]::ToInt32($Bytes, $offset); $offset += 4
            if ($len -gt 0) { $proxy = [System.Text.Encoding]::ASCII.GetString($Bytes, $offset, $len); $offset += $len }
        }
        if ($Bytes.Length -ge $offset + 4) {
            $len = [BitConverter]::ToInt32($Bytes, $offset); $offset += 4
            if ($len -gt 0) { $bypass = [System.Text.Encoding]::ASCII.GetString($Bytes, $offset, $len) }
        }
        $direct = (($flags -band 2) -eq 0) -or [string]::IsNullOrWhiteSpace($proxy)
        return [pscustomobject]@{ Direct = $direct; ProxyServer = $proxy; Bypass = $bypass; Error = $null }
    }
    catch {
        return [pscustomobject]@{ Direct = $null; ProxyServer = ''; Bypass = ''; Error = $_.Exception.Message }
    }
}
