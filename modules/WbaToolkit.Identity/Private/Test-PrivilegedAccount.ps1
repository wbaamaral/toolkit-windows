function Test-PrivilegedAccount {
    <#
    .SYNOPSIS
        Indica se a conta local informada pertence ao grupo Administradores.

    .DESCRIPTION
        Consulta a associacao de grupos locais para determinar se a conta alvo do
        autologon e privilegiada. Habilitar autologon de uma conta administradora e
        de alto risco de seguranca fisica; o chamador usa este resultado para exigir
        confirmacao explicita.

        A verificacao e feita apenas para contas locais (Domain vazio ou igual ao
        nome da maquina). Para contas de dominio, retorna $false (indeterminado local)
        e cabe ao chamador alertar separadamente. Se a consulta CIM falhar (WMI
        degradado, timeout, ACL), retorna $true (fail-closed) para nao deixar passar
        sem confirmacao uma conta que pode ser privilegiada.

    .PARAMETER UserName
        Nome da conta (sem dominio).

    .PARAMETER Domain
        Dominio/maquina da conta. Quando igual a $env:COMPUTERNAME ou vazio, trata-se
        de conta local.

    .OUTPUTS
        System.Boolean
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory = $true)][string]$UserName,
        [string]$Domain = $env:COMPUTERNAME
    )

    $isLocal = [string]::IsNullOrWhiteSpace($Domain) -or $Domain -ieq $env:COMPUTERNAME -or $Domain -eq '.'
    if (-not $isLocal) {
        return $false
    }

    $adminGroupName = (Get-CimInstanceSafe -ClassName 'Win32_Group' -Filter "LocalAccount=True AND SID='S-1-5-32-544'" |
        Select-Object -First 1 -ExpandProperty Name)
    if ([string]::IsNullOrWhiteSpace($adminGroupName)) {
        # Sem chute de nome traduzido (ADR 0034): sem resolver o grupo pelo SID, nao ha como
        # verificar a associacao com seguranca, entao trata como privilegiada (fail-closed).
        Write-Warning "Test-PrivilegedAccount: grupo Administradores (S-1-5-32-544) nao resolvido. Tratando '$UserName' como privilegiada por seguranca (fail-closed)."
        return $true
    }

    try {
        $members = @(Get-CimInstance -ClassName 'Win32_GroupUser' -Filter "GroupComponent=`"Win32_Group.Domain='$env:COMPUTERNAME',Name='$adminGroupName'`"" -ErrorAction Stop)
        foreach ($m in $members) {
            $part = [string]$m.PartComponent
            if ($part -match 'Name="?([^",]+)"?') {
                if ($Matches[1] -ieq $UserName) { return $true }
            }
        }
    }
    catch {
        Write-Warning "Test-PrivilegedAccount: nao foi possivel verificar associacao ao grupo Administradores ($($_.Exception.Message)). Tratando '$UserName' como privilegiada por seguranca (fail-closed)."
        return $true
    }

    return $false
}
