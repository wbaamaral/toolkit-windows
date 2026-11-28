function Test-TimeSourceIsNetworkPeer {
    <#
    .SYNOPSIS
        Indica se a saida de 'w32tm /query /source' e um par de rede (NTP ou controlador).

    .DESCRIPTION
        Os nomes das fontes locais ("Local CMOS Clock", "Free-running System Clock",
        "VM IC Time Synchronization Provider") sao traduzidos pelo Windows, entao nao podem
        ser comparados como texto (ADR 0034). Um par de rede sempre aparece como nome DNS,
        nome NetBIOS ou endereco IP, opcionalmente seguido de ",0x<flags>" — sem espacos.
        Qualquer saida com espaco, vazia ou com varias palavras e tratada como fonte local.

    .PARAMETER Source
        Texto devolvido por 'w32tm /query /source' (uma ou mais linhas).

    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [AllowNull()]
        [AllowEmptyString()]
        $Source
    )

    $texto = (@($Source) | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) } |
            ForEach-Object { ([string]$_).Trim() }) -join ' '
    if ([string]::IsNullOrWhiteSpace($texto)) {
        return $false
    }

    # Nome DNS/NetBIOS, IPv4 ou IPv6 (com ou sem colchetes), flags opcionais.
    return [bool]($texto -match '^\[?[A-Za-z0-9][A-Za-z0-9\.\-_:%]*\]?(,0x[0-9A-Fa-f]+)?$')
}
