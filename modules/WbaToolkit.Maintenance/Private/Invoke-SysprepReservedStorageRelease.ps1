function Invoke-SysprepReservedStorageRelease {
    <#
    .SYNOPSIS
        Libera o armazenamento reservado para o sysprep deixar de recusar com 0x800F0975.

    .DESCRIPTION
        Com o armazenamento reservado em uso por atualizacao ou servicing, o sysprep recusa
        generalizar (0x800F0975). Passos (BCK-077), cada um com resultado proprio (BCK-078):

        1. Backup  - exporta ReserveManager (quando existir) para a pasta de backups;
        2. Chave   - grava ReserveManager\ShippedWithReserves = 0;
        3. Dism    - Invoke-ComponentStoreCleanup -Level Standard (StartComponentCleanup);
        4. Servicos - para wuauserv e bits;
        5. Cache   - remove o conteudo de SoftwareDistribution\Download, item a item;
        6. Reinicio dos servicos.

        Um passo com falha nao interrompe os seguintes, mas Success so e $true quando todos
        deram certo: nenhum sucesso e informado sem ter acontecido. O efeito so vale depois
        de reiniciar a maquina.

    .PARAMETER BackupDirectory
        Pasta onde gravar o backup 'reserve-manager.reg'. Criada quando nao existir.

    .OUTPUTS
        PSCustomObject com Success, ValorAnterior (ShippedWithReserves antes do ajuste, ou
        $null) e Steps (Passo, Sucesso, Detalhe).
    #>
    [CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'High')]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$BackupDirectory
    )

    $chaveReg = 'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\ReserveManager'
    $caminho  = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\ReserveManager'
    $servicos = @('wuauserv', 'bits')
    $passos   = New-Object 'System.Collections.Generic.List[object]'
    $valorAnterior = $null

    $registrar = {
        param([string]$Passo, [bool]$Sucesso, [string]$Detalhe)
        $passos.Add([pscustomobject]@{ Passo = $Passo; Sucesso = $Sucesso; Detalhe = $Detalhe })
    }

    if (-not $PSCmdlet.ShouldProcess($chaveReg, 'Liberar o armazenamento reservado (registro, DISM e cache do Windows Update)')) {
        return [pscustomobject]@{ Success = $false; ValorAnterior = $null; Steps = @() }
    }

    # 1. Backup da chave, quando existir. Sem backup o ajuste ainda e reversivel pelo
    #    ValorAnterior registrado, mas a falha fica visivel.
    if (Test-Path -LiteralPath $caminho) {
        try {
            $propriedade = (Get-Item -LiteralPath $caminho -ErrorAction Stop).GetValue('ShippedWithReserves', $null)
            if ($null -ne $propriedade) { $valorAnterior = [int]$propriedade }

            if (-not (Test-Path -LiteralPath $BackupDirectory -PathType Container)) {
                New-Item -ItemType Directory -Path $BackupDirectory -Force -ErrorAction Stop | Out-Null
            }
            $backupPath = Join-Path $BackupDirectory 'reserve-manager.reg'
            $export = Invoke-ExternalCommand -FilePath 'reg.exe' -ArgumentList @('export', $chaveReg, $backupPath, '/y')
            if ($export.ExitCode -eq 0) {
                & $registrar 'Backup' $true "ReserveManager exportada para $backupPath (ShippedWithReserves anterior: $valorAnterior)."
            }
            else {
                & $registrar 'Backup' $false "reg export retornou codigo $($export.ExitCode) (ShippedWithReserves anterior: $valorAnterior)."
            }
        }
        catch {
            & $registrar 'Backup' $false "Backup de ReserveManager falhou: $($_.Exception.Message)"
        }
    }

    # 2. ShippedWithReserves = 0.
    try {
        if (-not (Test-Path -LiteralPath $caminho)) {
            New-Item -Path $caminho -Force -ErrorAction Stop | Out-Null
        }
        # [int] grava REG_DWORD sem depender do parametro dinamico -Type do provedor de registro.
        Set-ItemProperty -Path $caminho -Name 'ShippedWithReserves' -Value ([int]0) -ErrorAction Stop
        & $registrar 'Chave' $true 'ReserveManager\ShippedWithReserves = 0 definido.'
    }
    catch {
        & $registrar 'Chave' $false "Nao foi possivel definir ShippedWithReserves = 0: $($_.Exception.Message)"
    }

    # 3. StartComponentCleanup.
    try {
        $dism = Invoke-ComponentStoreCleanup -Level Standard -Confirm:$false
        $sucessoDism = [bool]($dism -and $dism.Success -and $dism.ExitCode -eq 0)
        & $registrar 'Dism' $sucessoDism "StartComponentCleanup ExitCode $($dism.ExitCode)."
    }
    catch {
        & $registrar 'Dism' $false "StartComponentCleanup falhou: $($_.Exception.Message)"
    }

    # 4. Parar os servicos que usam o cache.
    $servicosParados = $true
    foreach ($nome in $servicos) {
        try {
            Stop-Service -Name $nome -Force -ErrorAction Stop
            & $registrar "Parar $nome" $true "Servico $nome parado."
        }
        catch {
            $servicosParados = $false
            & $registrar "Parar $nome" $false "Nao foi possivel parar ${nome}: $($_.Exception.Message)"
        }
    }

    # 5. Cache de download do Windows Update, item a item.
    $cache = Join-Path $env:SystemRoot 'SoftwareDistribution\Download'
    if (-not $servicosParados) {
        & $registrar 'Cache' $false "Cache nao limpo: os servicos do Windows Update continuam em execucao ($cache)."
    }
    elseif (-not (Test-Path -LiteralPath $cache -PathType Container)) {
        & $registrar 'Cache' $true "Cache de atualizacao ausente, nada a limpar ($cache)."
    }
    else {
        $falhasCache = New-Object 'System.Collections.Generic.List[string]'
        $itens = @()
        try {
            $itens = @(Get-ChildItem -LiteralPath $cache -Force -ErrorAction Stop)
        }
        catch {
            $falhasCache.Add("listar ${cache}: $($_.Exception.Message)")
        }
        foreach ($item in $itens) {
            try {
                Remove-Item -LiteralPath $item.FullName -Recurse -Force -ErrorAction Stop
            }
            catch {
                $falhasCache.Add("$($item.Name): $($_.Exception.Message)")
            }
        }
        if ($falhasCache.Count -eq 0) {
            & $registrar 'Cache' $true "Cache de atualizacao limpo: $($itens.Count) item(ns) removido(s) de $cache."
        }
        else {
            & $registrar 'Cache' $false ("Cache limpo parcialmente: $($falhasCache.Count) falha(s). " + ($falhasCache -join '; '))
        }
    }

    # 6. Devolver os servicos.
    foreach ($nome in $servicos) {
        try {
            Start-Service -Name $nome -ErrorAction Stop
            & $registrar "Iniciar $nome" $true "Servico $nome iniciado."
        }
        catch {
            & $registrar "Iniciar $nome" $false "Nao foi possivel iniciar ${nome}: $($_.Exception.Message)"
        }
    }

    $falhas = @($passos | Where-Object { -not $_.Sucesso })
    [pscustomobject]@{
        Success       = ($falhas.Count -eq 0)
        ValorAnterior = $valorAnterior
        Steps         = $passos.ToArray()
    }
}
