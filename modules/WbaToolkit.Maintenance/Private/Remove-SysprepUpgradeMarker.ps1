function Remove-SysprepUpgradeMarker {
    <#
    .SYNOPSIS
        Remove o marcador de instalacao atualizada (HKLM\SYSTEM\Setup\Upgrade) com backup.

    .DESCRIPTION
        O sysprep recusa generalizar instalacoes atualizadas a partir de outra versao do
        Windows; o marcador e a chave HKLM\SYSTEM\Setup\Upgrade (BCK-075). A chave e
        exportada com 'reg export' antes da remocao; sem exportacao confirmada, nada e
        removido. A ativacao do Windows nao e tocada.

        Nao lanca excecao: o resultado informa o que aconteceu (BCK-078).

    .PARAMETER BackupDirectory
        Pasta onde gravar o backup 'setup-upgrade.reg'. Criada quando nao existir.

    .OUTPUTS
        PSCustomObject com Status (Ausente, Simulado, Removido, FalhaBackup ou FalhaRemocao),
        BackupPath e Error.
    #>
    [CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'High')]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$BackupDirectory
    )

    $chaveReg = 'HKLM\SYSTEM\Setup\Upgrade'
    $caminho  = 'HKLM:\SYSTEM\Setup\Upgrade'

    $novoResultado = {
        param([string]$Status, [string]$BackupPath, [string]$Erro)
        [pscustomobject]@{ Status = $Status; BackupPath = $BackupPath; Error = $Erro }
    }

    if (-not (Test-Path -LiteralPath $caminho)) {
        return (& $novoResultado 'Ausente' $null $null)
    }

    if (-not $PSCmdlet.ShouldProcess($chaveReg, 'Exportar e remover o marcador de instalacao atualizada')) {
        return (& $novoResultado 'Simulado' $null $null)
    }

    $backupPath = Join-Path $BackupDirectory 'setup-upgrade.reg'
    try {
        if (-not (Test-Path -LiteralPath $BackupDirectory -PathType Container)) {
            New-Item -ItemType Directory -Path $BackupDirectory -Force -ErrorAction Stop | Out-Null
        }
    }
    catch {
        return (& $novoResultado 'FalhaBackup' $backupPath "Nao foi possivel criar a pasta de backups: $($_.Exception.Message)")
    }

    $export = Invoke-ExternalCommand -FilePath 'reg.exe' -ArgumentList @('export', $chaveReg, $backupPath, '/y')
    if ($export.ExitCode -ne 0 -or -not (Test-Path -LiteralPath $backupPath -PathType Leaf)) {
        return (& $novoResultado 'FalhaBackup' $backupPath "reg export retornou codigo $($export.ExitCode): $($export.Output)")
    }

    try {
        Remove-Item -LiteralPath $caminho -Recurse -Force -ErrorAction Stop
    }
    catch {
        return (& $novoResultado 'FalhaRemocao' $backupPath $_.Exception.Message)
    }

    return (& $novoResultado 'Removido' $backupPath $null)
}
