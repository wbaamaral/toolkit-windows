# Projeto: wba-toolkit
# Autor: wbaamaral

function Test-DropboxProxy {
    <#
    .SYNOPSIS
        Checagem de saude: proxy do sistema configurado (WinHTTP).

    .DESCRIPTION
        Sempre AVISO informativo -- proxy configurado nao e necessariamente um
        problema, mas e relevante para o diagnostico quando a conectividade falha.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding()]
    param()

    # Configuracao lida do registro, nao do texto traduzido do netsh (ADR 0034).
    $result = Get-DropboxProxyConfiguration

    if ($result -and $result.Direct -eq $true) {
        return New-DropboxCheckResult -Categoria 'Rede' -Nome 'Proxy do sistema' -Status 'OK' `
            -Detalhe 'Nenhum proxy configurado no WinHTTP (acesso direto).'
    }

    if ($result -and $result.Direct -eq $false) {
        $bypass = if ([string]::IsNullOrWhiteSpace([string]$result.Bypass)) { '' } else { " (excecoes: $($result.Bypass))" }
        return New-DropboxCheckResult -Categoria 'Rede' -Nome 'Proxy do sistema' -Status 'AVISO' `
            -Detalhe "Proxy do sistema configurado no WinHTTP: $($result.ProxyServer)$bypass" `
            -Recomendacao 'Se a conectividade com o Dropbox falhar, verifique se o proxy libera os hosts do Dropbox.' `
            -Penalidade 5
    }

    return New-DropboxCheckResult -Categoria 'Rede' -Nome 'Proxy do sistema' -Status 'AVISO' `
        -Detalhe 'Nao foi possivel determinar a configuracao de proxy do sistema.' -Penalidade 5
}
