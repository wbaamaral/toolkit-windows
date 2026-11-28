function Get-SshFirewallRule {
    <#
    .SYNOPSIS
        Localiza a regra de firewall de entrada do OpenSSH Server pelo Name interno.

    .DESCRIPTION
        ADR 0034, R2: regra e identificada pelo Name, nunca pelo DisplayName. A capability do
        OpenSSH cria a regra com Name 'OpenSSH-Server-In-TCP'; o toolkit passa a criar a sua
        com o mesmo Name. Para nao duplicar regra em maquinas onde versoes anteriores do
        toolkit criaram a regra so com DisplayName 'OpenSSH Server (sshd)' (texto fixo do
        proprio toolkit, nao traduzido pelo Windows), esse DisplayName e aceito como legado.

    .OUTPUTS
        CimInstance MSFT_NetFirewallRule (zero ou mais).
    #>
    [CmdletBinding()]
    [OutputType([System.Object[]])]
    param()

    $nomeInterno     = 'OpenSSH-Server-In-TCP'
    $displayLegado   = 'OpenSSH Server (sshd)'
    $regras = @()
    try { $regras = @(Get-NetFirewallRule -Name $nomeInterno -ErrorAction Stop) }
    catch { Write-Verbose "Regra '$nomeInterno' nao encontrada: $($_.Exception.Message)" }

    if ($regras.Count -eq 0) {
        try { $regras = @(Get-NetFirewallRule -DisplayName $displayLegado -ErrorAction Stop) }
        catch { Write-Verbose "Regra legada '$displayLegado' nao encontrada: $($_.Exception.Message)" }
    }

    $regras
}
