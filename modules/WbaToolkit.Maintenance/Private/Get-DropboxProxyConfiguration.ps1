# Projeto: wba-toolkit
# Autor: wbaamaral

function Get-DropboxProxyConfiguration {
    <#
    .SYNOPSIS
        Consulta a configuracao de proxy do WinHTTP no sistema.

    .DESCRIPTION
        Le o valor binario WinHttpSettings em
        HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Internet Settings\Connections,
        o mesmo que 'netsh winhttp show proxy' exibe. A saida do netsh e traduzida
        ("Direct access" / "Acesso direto"), por isso nao e lida como texto (ADR 0034).

        Estrutura do valor: DWORD versao, DWORD contador, DWORD flags (1 = acesso direto,
        bit 2 = proxy definido), DWORD tamanho + texto ASCII do proxy, DWORD tamanho + texto
        ASCII da lista de excecoes. Valor ausente equivale a acesso direto.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
        Objeto com Direct ($true, $false ou $null quando indeterminado), ProxyServer, Bypass e Error.
    #>
    [CmdletBinding()]
    param()

    $connections = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Internet Settings\Connections'
    try {
        $key = Get-Item -LiteralPath $connections -ErrorAction Stop
        $bytes = $key.GetValue('WinHttpSettings', $null)
    }
    catch {
        # Chave ausente: WinHTTP nunca foi configurado, o padrao e acesso direto.
        if ($_.Exception -is [System.Management.Automation.ItemNotFoundException]) {
            return [pscustomobject]@{ Direct = $true; ProxyServer = ''; Bypass = ''; Error = $null }
        }
        return [pscustomobject]@{ Direct = $null; ProxyServer = ''; Bypass = ''; Error = $_.Exception.Message }
    }

    if ($null -eq $bytes) {
        return [pscustomobject]@{ Direct = $true; ProxyServer = ''; Bypass = ''; Error = $null }
    }

    return ConvertFrom-WinHttpSetting -Bytes ([byte[]]$bytes)
}
