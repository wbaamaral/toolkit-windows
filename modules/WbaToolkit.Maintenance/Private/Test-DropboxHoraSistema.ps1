# Projeto: wba-toolkit
# Autor: wbaamaral

function Test-DropboxHoraSistema {
    <#
    .SYNOPSIS
        Checagem de saude: hora do sistema sincronizada (W32Time).

    .DESCRIPTION
        AVISO se o servico de horario nao responder ou se a fonte de tempo nao for
        um servidor de rede (nome ou IP), isto e, o relogio local.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding()]
    param()

    $result = Get-DropboxTimeSyncStatus
    $output = [string]$result.Output

    if ($result.ExitCode -ne 0 -or [string]::IsNullOrWhiteSpace($output)) {
        return New-DropboxCheckResult -Categoria 'Sistema' -Nome 'Hora do sistema' -Status 'AVISO' `
            -Detalhe 'O servico de horario (W32Time) nao respondeu ou nao esta em execucao.' `
            -Recomendacao 'Execute scripts/sincronizar-relogio.ps1.' -Penalidade 10
    }

    # O texto do w32tm e traduzido (ADR 0034): em vez de procurar "Last Successful Sync Time",
    # verifica se a fonte de tempo e um servidor de rede (nome ou IP) e nao o relogio local.
    if (-not (Test-TimeSourceIsNetworkPeer -Source $result.Output)) {
        return New-DropboxCheckResult -Categoria 'Sistema' -Nome 'Hora do sistema' -Status 'AVISO' `
            -Detalhe "A hora nao esta sendo sincronizada com servidor de rede (fonte: $($output.Trim()))." `
            -Recomendacao 'Execute scripts/sincronizar-relogio.ps1.' -Penalidade 10
    }

    return New-DropboxCheckResult -Categoria 'Sistema' -Nome 'Hora do sistema' -Status 'OK' `
        -Detalhe "Hora sincronizada com servidor de rede ($($output.Trim()))."
}
