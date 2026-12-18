# =============================================================================
# [VALIDADO] Execucao real em Windows 10 Pro build 19045 PT-BR (SRVNFE01).
# Validado em 2026-06-22: 6/6 tweaks OK, GPO+AutoLogon+secedit limpos,
# Sysprep generalizou com novo SID, OOBE sem restricao de senha. BCK-022.
# =============================================================================
#requires -version 5.1
<#
.SYNOPSIS
    Preparacao do sistema Windows para criacao de imagem corporativa.

.DESCRIPTION
    Aplica um conjunto curado de tweaks ao perfil Default do Windows, garantindo
    que toda nova conta de usuario criada a partir da imagem herde as configuracoes
    padrao da organizacao.

    O operador e sempre apresentado a uma simulacao completa antes de qualquer
    alteracao no sistema. A execucao real exige confirmacao explicita digitando
    CONFIRMAR. Um backup do perfil Default e criado automaticamente antes das
    modificacoes.

    Compativel com Windows 10 Pro (build 10240+) e Windows 11.

.PARAMETER ApenasDryRun
    Exibe a simulacao completa e encerra sem efetuar alteracoes.
    Util para verificar quais tweaks serao aplicados antes de executar.

.PARAMETER SemSysprep
    Aplica os tweaks ao perfil Default, mas nao oferece executar o sysprep.exe.
    Use quando o sysprep sera iniciado por outra ferramenta ou em etapa posterior.

.PARAMETER Path
    Raiz de relatorios da sessao. Quando omitido, usa a configuracao persistente
    do toolkit ou C:\WBA\Relatorios.

.PARAMETER CopiarRelatorioPara
    Pasta fora da imagem (ex.: compartilhamento \\servidor\imagens\relatorios) para onde a
    pasta da sessao e copiada antes do sysprep. Com a copia confirmada, a pasta local da
    sessao e removida para nao ir para os clones (salvo com -ManterArtefatosNaImagem).

.PARAMETER ManterArtefatosNaImagem
    Mantem na imagem a pasta da sessao, incluindo os backups do NTUSER.DAT e das diretivas.
    Sem esta opcao, os backups sao removidos antes do sysprep.

.PARAMETER RemoverBloqueadoresAppx
    Remove os bloqueadores Appx detectados sem prompt por pacote. A remocao acontece
    logo apos a deteccao, como passo proprio — antes dos tweaks, das confirmacoes e
    da oferta do sysprep, e mesmo que o ambiente venha a ficar bloqueado depois.
    Cada remocao e gravada no log e no relatorio (AppxRemovidos). Com -ApenasDryRun
    apenas lista o que seria removido. Sem o switch, cada bloqueador e oferecido
    individualmente ao operador no ciclo do sysprep.

.PARAMETER RemoverMarcadorUpgrade
    Remove a chave de registro HKLM\SYSTEM\Setup\Upgrade (marcador de instalacao
    atualizada) antes da pre-verificacao, como passo proprio. A chave e exportada
    (reg export) para a pasta de backups da sessao antes de ser removida; se a
    exportacao falhar, nada e removido. Nao toca na ativacao do Windows. A remocao
    nao torna a generalizacao suportada pela Microsoft — para imagem corporativa,
    instalacao limpa continua sendo o caminho recomendado.

.PARAMETER LiberarArmazenamentoReservado
    Ajusta o armazenamento reservado do Windows para o sysprep deixar de recusar
    com 0x800F0975 (reserved storage em uso por atualizacao). Aplica tres passos:
    grava ReserveManager\ShippedWithReserves = 0 (com backup da chave quando
    existir), executa StartComponentCleanup (DISM, nivel Standard) e limpa o cache
    de download do Windows Update. Ao final, ENCERRA instruindo o reinicio da VM —
    o efeito so vale apos o reboot; execute o script de novo para o fluxo normal.
    Com -ApenasDryRun apenas lista os passos. Use este parametro sozinho.

.PARAMETER Help
    Exibe a ajuda resumida do script e encerra.

.USO
    Simular sem alterar o sistema:
        .\preparar-imagem-windows.ps1 -ApenasDryRun

    Aplicar tweaks sem executar sysprep.exe:
        .\preparar-imagem-windows.ps1 -SemSysprep

    Fluxo completo (tweaks + oferta de sysprep.exe):
        .\preparar-imagem-windows.ps1

    Fluxo completo levando relatorio e backups para fora da imagem (VM template):
        .\preparar-imagem-windows.ps1 -CopiarRelatorioPara '\\srv\imagens\relatorios'

.NOTES
    Projeto: wba-windows-toolkit
    Autor: wbaamaral
    Requer execucao como Administrador.
    O backup do perfil Default e gravado em BackupsPath da sessao de relatorios.
#>
param(
    [switch]$ApenasDryRun,
    [switch]$SemSysprep,
    [switch]$Confirmar,
    [switch]$ConfirmarSysprep,
    [Alias('DiretorioSaida')]
    [string]$Path,
    [string[]]$IgnorarBloqueadoresAppx = @(),
    [switch]$RemoverBloqueadoresAppx,
    [switch]$RemoverMarcadorUpgrade,
    [switch]$LiberarArmazenamentoReservado,
    [string]$CopiarRelatorioPara,
    [switch]$ManterArtefatosNaImagem,
    [switch]$Help
)

[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
[Console]::InputEncoding  = [System.Text.Encoding]::UTF8
$OutputEncoding           = [System.Text.Encoding]::UTF8

$PSDefaultParameterValues['Out-File:Encoding']    = 'utf8'
$PSDefaultParameterValues['Set-Content:Encoding'] = 'utf8'
$PSDefaultParameterValues['Add-Content:Encoding'] = 'utf8'

try { chcp 65001 | Out-Null }
catch { Write-Verbose "Nao foi possivel ajustar a pagina de codigo do console para UTF-8: $($_.Exception.Message)" }

$ScriptName = if ($MyInvocation.MyCommand.Name) {
    $MyInvocation.MyCommand.Name
}
else {
    Split-Path -Leaf $PSCommandPath
}

$ScriptPath = $PSCommandPath
$ScriptDir  = $PSScriptRoot

$ScriptVersion       = 'v1.0.0'
$ToolkitRoot         = Split-Path -Parent $PSScriptRoot
$coreModuleRoot      = Join-Path $ToolkitRoot 'modules/WbaToolkit.Core'
$maintModuleRoot     = Join-Path $ToolkitRoot 'modules/WbaToolkit.Maintenance'
$regfilesSysprepDir  = Join-Path $ToolkitRoot 'regfiles/sysprep'

foreach ($moduleRoot in @($coreModuleRoot, $maintModuleRoot)) {
    if (-not (Test-Path -LiteralPath $moduleRoot)) {
        throw "Modulo nao encontrado: $moduleRoot"
    }
}

try {
    foreach ($moduleRoot in @($coreModuleRoot, $maintModuleRoot)) {
        foreach ($sub in @('Private', 'Public')) {
            $dir = Join-Path $moduleRoot $sub
            if (Test-Path -LiteralPath $dir) {
                Get-ChildItem -LiteralPath $dir -Filter '*.ps1' -File | ForEach-Object { . $_.FullName }
            }
        }
    }
}
catch {
    throw "Nao foi possivel carregar os modulos do toolkit: $($_.Exception.Message)"
}

# WBA-DOCS: Category=Maintenance; Manual=Preparacao de Imagem Windows

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Continue'

$script:Session = $null

# ─── helpers locais ──────────────────────────────────────────────────────────

function Write-SysprepLog {
    [CmdletBinding()]
    param(
        [string]$Level = 'INFO',
        [Parameter(Mandatory = $true)][string]$Message
    )
    $logPath = if ($script:Session) { Join-Path $script:Session.LogsPath 'preparar-imagem.log' } else { $null }
    Write-ScriptLog -Message $Message -Level $Level -LogPath $logPath
}

function Save-SysprepPreparationReport {
    param(
        [Parameter(Mandatory = $true)]$Session,
        [Parameter(Mandatory = $true)]$Ambiente,
        [Parameter(Mandatory = $true)]$Resultados,
        [Parameter(Mandatory = $true)][string]$SysprepEstado,
        [bool]$SysprepExecutado    = $false,
        [bool]$SysprepBloqueado    = $false,
        $SysprepExitCode           = $null,
        [object[]]$SysprepBloqueadores = @(),
        [object[]]$AppxRemovidos = @(),
        [string]$MachineSid        = '',
        [string[]]$ErrosAdicionais = @()
    )
    $aplicados = @($Resultados | Where-Object { $_.Success })
    $falhos    = @($Resultados | Where-Object { -not $_.Success })

    $relatorio = [pscustomobject]@{
        Inicio                 = $Session.StartedAt
        Fim                    = Get-Date
        Modo                   = $Session.Mode
        ApenasDryRun           = [bool]$ApenasDryRun
        SemSysprep             = [bool]$SemSysprep
        ComputerName           = $env:COMPUTERNAME
        MachineSidAntesSysprep = $MachineSid
        OsVersion              = $Ambiente.OsVersion
        BuildNumber            = $Ambiente.BuildNumber
        TweaksAplicados        = $aplicados.Count
        TweaksFalhos           = $falhos.Count
        Tweaks                 = @($Resultados)
        SysprepEstado             = $SysprepEstado
        SysprepExecutado          = $SysprepExecutado
        SysprepBloqueado          = $SysprepBloqueado
        SysprepExitCode           = $SysprepExitCode
        SysprepBloqueadores       = @($SysprepBloqueadores)
        AppxRemovidos             = @($AppxRemovidos)
        IgnorarBloqueadoresAppx   = @($IgnorarBloqueadoresAppx)
        Erros                     = @(@($Ambiente.Errors) + @($ErrosAdicionais) | Where-Object { $_ })
        Avisos                    = @($Ambiente.Warnings)
    }

    $jsonPath = Join-Path $Session.Path 'relatorio-preparacao-imagem.json'
    Write-TextFileUtf8 -Path $jsonPath -Content ($relatorio | ConvertTo-Json -Depth 6)
    return $jsonPath
}

function Show-Help {
    [CmdletBinding()]
    param()
    Write-Host ""
    Write-Host "Preparacao de Imagem do Windows (Sysprep) — $script:ScriptVersion" -ForegroundColor Cyan
    Write-Host ""
    Write-Host "Uso:  .\$script:ScriptName [opcoes]"
    Write-Host ""
    Write-Host "  -ApenasDryRun      Simula: nao aplica tweaks nem executa sysprep."
    Write-Host "  -SemSysprep        Aplica os tweaks do perfil Default sem executar sysprep.exe."
    Write-Host "  -Confirmar         Confirma a aplicacao dos tweaks (operacao que altera o sistema)."
    Write-Host "  -ConfirmarSysprep  Confirma a execucao do sysprep /generalize (destrutivo)."
    Write-Host "  -DiretorioSaida '<dir>' Raiz de relatorios. Padrao: ReportsRoot persistente ou C:\WBA\Relatorios"
    Write-Host "  -IgnorarBloqueadoresAppx <pkgs> Lista de pacotes Appx a ignorar na pre-verificacao."
    Write-Host "  -RemoverBloqueadoresAppx Remove os bloqueadores Appx detectados sem prompt por pacote."
    Write-Host "  -RemoverMarcadorUpgrade Remove a chave HKLM\SYSTEM\Setup\Upgrade (com backup)."
    Write-Host "  -LiberarArmazenamentoReservado Ajusta o armazenamento reservado (0x800F0975) e pede reinicio."
    Write-Host "  -CopiarRelatorioPara '<dir>' Copia a sessao para fora da imagem antes do sysprep."
    Write-Host "  -ManterArtefatosNaImagem Nao remove backups e sessao local antes do sysprep."
    Write-Host "  -Help              Esta ajuda."
    Write-Host ""
    Write-Host "Exemplos:"
    Write-Host "  .\$script:ScriptName -ApenasDryRun"
    Write-Host "  .\$script:ScriptName -SemSysprep"
    Write-Host "  .\$script:ScriptName -Confirmar -ConfirmarSysprep"
    Write-Host "  .\$script:ScriptName -CopiarRelatorioPara '\\srv\imagens\relatorios'"
    Write-Host ""
}

# ─── inicializacao ───────────────────────────────────────────────────────────

if ($Help) { Show-Help; exit 0 }

Write-Title "WBA Windows Toolkit - Preparacao de Imagem Windows $ScriptVersion"

if ($ApenasDryRun) {
    Write-Warn 'MODO APENAS DRY-RUN: nenhuma alteracao sera feita no sistema.'
}

$script:Session = Initialize-ScriptSession `
    -ModuleName 'preparar-imagem' `
    -BasePath $Path `
    -ExecutionMode 'Preparacao'

Write-SysprepLog -Message "Sessao iniciada. ApenasDryRun: $ApenasDryRun. SemSysprep: $SemSysprep. IgnorarBloqueadoresAppx: $($IgnorarBloqueadoresAppx -join ', '). RemoverBloqueadoresAppx: $RemoverBloqueadoresAppx. RemoverMarcadorUpgrade: $RemoverMarcadorUpgrade. LiberarArmazenamentoReservado: $LiberarArmazenamentoReservado."
Write-Info "Relatorios em: $($script:Session.Path)"

# ─── sid da maquina ───────────────────────────────────────────────────────────

$machineSid = ''
try {
    $localUser = Get-LocalUser -ErrorAction Stop | Select-Object -First 1
    if ($localUser -and $localUser.SID) {
        $userSid  = $localUser.SID.Value
        $lastDash = $userSid.LastIndexOf('-')
        if ($lastDash -gt 0) {
            $machineSid = $userSid.Substring(0, $lastDash)
        }
    }
}
catch {
    Write-SysprepLog -Level 'WARN' -Message "Nao foi possivel capturar SID da maquina: $($_.Exception.Message)"
}

if ($machineSid) {
    Write-Info "SID da maquina (pre-Sysprep): $machineSid"
    Write-SysprepLog -Message "SID da maquina antes do Sysprep: $machineSid"
}

# ─── passos explicitos antes da pre-verificacao (BCK-075, BCK-077) ────────────────

# Antes da pre-verificacao ainda nao existe $ambiente: o relatorio desses passos usa
# um ambiente vazio e leva o motivo em ErrosAdicionais (BCK-078).
function Exit-SysprepPreStep {
    param([Parameter(Mandatory = $true)][string]$Motivo)
    Write-Fail $Motivo
    Write-SysprepLog -Level 'ERROR' -Message $Motivo
    $ambienteVazio = [pscustomobject]@{ OsVersion = ''; BuildNumber = 0; Errors = @(); Warnings = @() }
    $jsonSaida = Save-SysprepPreparationReport `
        -Session          $script:Session `
        -Ambiente         $ambienteVazio `
        -Resultados       @() `
        -SysprepEstado    'BloqueadoFalhaPreVerificacao' `
        -SysprepBloqueado $true `
        -ErrosAdicionais  @($Motivo) `
        -MachineSid       $machineSid
    Write-SysprepLog -Message "Relatorio gravado: $jsonSaida"
    Write-Title "Sessao encerrada com falha: $($script:Session.Path)"
    exit 1
}

# Os dois passos alteram HKLM: sem elevacao, falhariam um a um (BCK-078). A checagem de
# privilegio da pre-verificacao vem depois deles, entao e repetida aqui.
if (($RemoverMarcadorUpgrade -or $LiberarArmazenamentoReservado) -and -not $ApenasDryRun -and -not (Test-IsAdministrator)) {
    Exit-SysprepPreStep 'Os passos -RemoverMarcadorUpgrade e -LiberarArmazenamentoReservado exigem execucao como Administrador.'
}

# ─── marcador de instalacao atualizada ─────────────────────────────────────────────

# Remocao explicita do marcador de upgrade (BCK-075): a chave HKLM\SYSTEM\Setup\Upgrade
# faz o sysprep recusar instalacoes atualizadas. O switch -RemoverMarcadorUpgrade e a
# autorizacao; a chave e exportada antes de removida e a ativacao nao e tocada.
if ($RemoverMarcadorUpgrade) {
    Write-Section 'Removendo marcador de instalacao atualizada (-RemoverMarcadorUpgrade)'
    if (-not (Test-Path -LiteralPath 'HKLM:\SYSTEM\Setup\Upgrade')) {
        Write-Info 'Marcador ausente: HKLM\SYSTEM\Setup\Upgrade nao existe, nada a remover.'
        Write-SysprepLog -Message '[UPGRADE] HKLM\SYSTEM\Setup\Upgrade ausente; nada a remover.'
    }
    elseif ($ApenasDryRun) {
        Write-Warn 'A remocao nao torna a generalizacao suportada pela Microsoft; a imagem pode herdar residuos do upgrade.'
        Write-Info '  [UPGRADE] seria removido: HKLM\SYSTEM\Setup\Upgrade (com backup na pasta de backups)'
        Write-SysprepLog -Message '[UPGRADE] seria removido (ApenasDryRun): HKLM\SYSTEM\Setup\Upgrade'
    }
    else {
        Write-Warn 'A remocao nao torna a generalizacao suportada pela Microsoft; a imagem pode herdar residuos do upgrade.'
        $marcador = Remove-SysprepUpgradeMarker -BackupDirectory $script:Session.BackupsPath -Confirm:$false
        switch ($marcador.Status) {
            'Removido' {
                Write-SysprepLog -Message "Chave de upgrade exportada: HKLM\SYSTEM\Setup\Upgrade -> $($marcador.BackupPath)"
                Write-Ok "Removido: HKLM\SYSTEM\Setup\Upgrade (backup: $($marcador.BackupPath))"
                Write-SysprepLog -Message 'Chave HKLM\SYSTEM\Setup\Upgrade removida.'
                # Sem -CopiarRelatorioPara, os backups da sessao saem da imagem antes do
                # sysprep (spec 04 §12.4): o operador precisa saber disso agora (BCK-078).
                if (-not $SemSysprep -and -not $CopiarRelatorioPara -and -not $ManterArtefatosNaImagem) {
                    Write-Warn "O backup $($marcador.BackupPath) sera apagado com os demais backups da sessao antes do sysprep. Use -CopiarRelatorioPara para guarda-lo fora da imagem."
                    Write-SysprepLog -Level 'WARN' -Message 'Backup do marcador de upgrade sera removido antes do sysprep (sem -CopiarRelatorioPara).'
                }
            }
            'FalhaBackup' {
                Write-Warn "Falha ao exportar HKLM\SYSTEM\Setup\Upgrade ($($marcador.Error)); chave mantida para nao remover sem backup."
                Write-SysprepLog -Level 'WARN' -Message "Exportacao da chave de upgrade falhou ($($marcador.Error)); remocao ignorada."
            }
            'Ausente' {
                Write-Info 'Marcador ausente: HKLM\SYSTEM\Setup\Upgrade nao existe, nada a remover.'
                Write-SysprepLog -Message '[UPGRADE] HKLM\SYSTEM\Setup\Upgrade ausente; nada a remover.'
            }
            default {
                Exit-SysprepPreStep "Falha ao remover HKLM\SYSTEM\Setup\Upgrade (backup em $($marcador.BackupPath)): $($marcador.Error)"
            }
        }
    }
}

# ─── armazenamento reservado ───────────────────────────────────────────────────────────

# Ajuste do 0x800F0975 (BCK-077): com o armazenamento reservado em uso por atualizacao ou
# servicing, o sysprep recusa ("Audit mode cannot be turned on if reserved storage is in
# use"). O parametro aplica o ajuste e ENCERRA: o efeito so vale apos reiniciar a VM.
if ($LiberarArmazenamentoReservado) {
    Write-Section 'Liberando armazenamento reservado (-LiberarArmazenamentoReservado)'

    # O parametro e usado sozinho (spec 04 §12.6): avisa o que esta execucao nao faz.
    # $PSBoundParameters dentro do scriptblock do Where-Object seria o do proprio bloco.
    $parametrosInformados = $PSBoundParameters
    $parametrosIgnorados = @(
        'SemSysprep', 'Confirmar', 'ConfirmarSysprep', 'IgnorarBloqueadoresAppx',
        'RemoverBloqueadoresAppx', 'CopiarRelatorioPara', 'ManterArtefatosNaImagem'
    ) | Where-Object { $parametrosInformados.ContainsKey($_) }
    if (@($parametrosIgnorados).Count -gt 0) {
        $listaIgnorados = (@($parametrosIgnorados) | ForEach-Object { "-$_" }) -join ', '
        Write-Warn "Ignorados nesta execucao (use -LiberarArmazenamentoReservado sozinho): $listaIgnorados"
        Write-SysprepLog -Level 'WARN' -Message "Parametros ignorados com -LiberarArmazenamentoReservado: $listaIgnorados"
    }
    Write-Warn 'Apos os ajustes, e OBRIGATORIO reiniciar a VM antes do fluxo de preparacao/sysprep.'

    if ($ApenasDryRun) {
        Write-Info '  [RESERVADO] seria definido: ReserveManager\ShippedWithReserves = 0 (com backup da chave)'
        Write-Info '  [RESERVADO] seria executado: StartComponentCleanup (DISM, nivel Standard)'
        Write-Info '  [RESERVADO] seria limpo: C:\Windows\SoftwareDistribution\Download'
        Write-SysprepLog -Message '[RESERVADO] ApenasDryRun: nenhum ajuste aplicado.'
        Write-Ok 'Simulacao concluida. Nenhum ajuste foi aplicado.'
        exit 0
    }

    Write-Info 'Executando os ajustes; o StartComponentCleanup (DISM) pode demorar...'
    $liberacao = Invoke-SysprepReservedStorageRelease -BackupDirectory $script:Session.BackupsPath -Confirm:$false
    foreach ($passo in $liberacao.Steps) {
        if ($passo.Sucesso) {
            Write-Ok $passo.Detalhe
            Write-SysprepLog -Message "[RESERVADO] $($passo.Passo): $($passo.Detalhe)"
        }
        else {
            Write-Warn $passo.Detalhe
            Write-SysprepLog -Level 'WARN' -Message "[RESERVADO] $($passo.Passo): $($passo.Detalhe)"
        }
    }

    if ($liberacao.Success) {
        Write-Ok 'Ajustes aplicados. REINICIE a VM e execute o script novamente para o fluxo de preparacao/sysprep.'
        Write-SysprepLog -Message 'Liberacao do armazenamento reservado concluida.'
        exit 0
    }

    # Nenhum sucesso sem ter acontecido (BCK-078): passo com falha encerra com codigo 1.
    $passosFalhos = (@($liberacao.Steps | Where-Object { -not $_.Sucesso }) | ForEach-Object { $_.Passo }) -join ', '
    Write-Fail "Liberacao do armazenamento reservado incompleta. Passo(s) com falha: $passosFalhos."
    Write-Fail 'Corrija e execute -LiberarArmazenamentoReservado de novo; depois REINICIE a VM.'
    Write-SysprepLog -Level 'ERROR' -Message "Liberacao do armazenamento reservado incompleta: $passosFalhos."
    exit 1
}

# ─── pre-verificacao ──────────────────────────────────────────────────────────

Write-Section 'Verificacao de pre-requisitos'

# O AppXSvc e um servico sob demanda: pode estar parado quando ninguem usou a Store
# recentemente. A validacao/remocao de pacotes Appx exige o servico em execucao, entao
# garantimos isso antes da pre-verificacao (evita bloqueio espurio do Sysprep).
$appxSvc = $null
try { $appxSvc = Get-Service -Name 'AppXSvc' -ErrorAction Stop }
catch { Write-Verbose "Servico AppXSvc indisponivel: $($_.Exception.Message)" }
if ($appxSvc) {
    if ($appxSvc.StartType -eq 'Disabled') {
        Set-Service -Name 'AppXSvc' -StartupType Manual -ErrorAction Stop
        Write-SysprepLog -Message 'AppXSvc estava Disabled; StartType ajustado para Manual.'
    }
    if ($appxSvc.Status -ne 'Running') {
        try {
            Start-Service -Name 'AppXSvc' -ErrorAction Stop
            $appxSvc.WaitForStatus('Running', [TimeSpan]::FromSeconds(15))
            Write-Info 'Servico AppXSvc iniciado para validacao de pacotes Appx.'
            Write-SysprepLog -Message 'AppXSvc iniciado para validacao/remocao de pacotes Appx.'
        }
        catch {
            Write-Warn "Nao foi possivel iniciar o AppXSvc: $($_.Exception.Message)"
            Write-SysprepLog -Level 'WARN' -Message "Falha ao iniciar AppXSvc: $($_.Exception.Message)"
        }
    }
}

# BitLocker, upgrade e reinicio pendente so impedem o sysprep: com -SemSysprep viram aviso.
$politicaEstadoSistema = if ($SemSysprep) { 'Warn' } else { 'Block' }
$ambiente = Test-SysprepEnvironment -AppxPolicy 'Warn' -SystemStatePolicy $politicaEstadoSistema

foreach ($aviso in $ambiente.Warnings) {
    Write-SysprepLog -Level 'WARN' -Message $aviso
}

$autoLogonEncontrado = $ambiente.AutoLogonDetectado
$gpoEncontrado       = $ambiente.GpoDetectado

if ($autoLogonEncontrado) {
    Write-Warn 'AutoLogon detectado (AutoAdminLogon=1). Sera desativado antes da execucao do Sysprep.'
}
if ($gpoEncontrado) {
    Write-Warn 'Diretivas de grupo aplicadas. HKLM:\SOFTWARE\Policies\Microsoft sera exportada e removida antes do Sysprep.'
}

if ($ambiente.SysprepBlockers -and $ambiente.SysprepBlockers.Count -gt 0) {
    Write-Warn 'Foram encontrados pacotes Appx que podem bloquear o sysprep.exe.'
    Write-Warn 'A preparacao do perfil Default pode continuar, mas a generalizacao sera bloqueada ate a correcao.'
    Write-SysprepLog -Level 'WARN' -Message "Appx em modo aviso: $($ambiente.SysprepBlockers.Count) possivel(is) bloqueador(es)."
}

# Pacotes Appx removidos nesta sessao (BCK-074): log, relatorio e reuso pelo ciclo.
$appxRemovidos = @()

# Remocao explicita de bloqueadores (BCK-074): o switch -RemoverBloqueadoresAppx e a
# autorizacao do operador e a remocao acontece aqui, logo apos a deteccao — nao
# depende da oferta do sysprep nem das confirmacoes seguintes. -ApenasDryRun apenas lista.
if ($RemoverBloqueadoresAppx) {
    $paraRemoverAppx = @($ambiente.SysprepBlockers | Where-Object {
        -not ($IgnorarBloqueadoresAppx -and $_.Name -in $IgnorarBloqueadoresAppx)
    })
    if ($paraRemoverAppx.Count -gt 0) {
        Write-Section 'Removendo bloqueadores Appx (-RemoverBloqueadoresAppx)'
        foreach ($bloqueadorRemocao in $paraRemoverAppx) {
            if ($ApenasDryRun) {
                Write-Info "  [APPX] seria removido: $($bloqueadorRemocao.PackageFullName)"
                Write-SysprepLog -Message "[APPX] seria removido (ApenasDryRun): $($bloqueadorRemocao.PackageFullName)"
                continue
            }
            Write-SysprepLog -Message "Remocao autorizada por -RemoverBloqueadoresAppx: $($bloqueadorRemocao.PackageFullName)"
            try {
                Remove-AppxPackage -Package $bloqueadorRemocao.PackageFullName -AllUsers -ErrorAction Stop
                Write-Ok "Removido: $($bloqueadorRemocao.Name)"
                Write-SysprepLog -Message "Appx removido: $($bloqueadorRemocao.PackageFullName)"
                $appxRemovidos += [pscustomobject]@{
                    Name            = $bloqueadorRemocao.Name
                    PackageFullName = $bloqueadorRemocao.PackageFullName
                }
            }
            catch {
                Write-Warn "Falha ao remover '$($bloqueadorRemocao.Name)': $($_.Exception.Message)"
                Write-SysprepLog -Level 'WARN' -Message "Falha ao remover $($bloqueadorRemocao.PackageFullName): $($_.Exception.Message)"
            }
        }
    }
}

# Bloqueadores que continuam a resolver: detectados menos os ja removidos (e menos os
# ignorados por -IgnorarBloqueadoresAppx, que o operador assumiu).
$appxRestantes = @($ambiente.SysprepBlockers | Where-Object {
    $pfn       = $_.PackageFullName
    $ignorado  = ($IgnorarBloqueadoresAppx -and $_.Name -in $IgnorarBloqueadoresAppx)
    $removido  = [bool]($appxRemovidos | Where-Object { $_.PackageFullName -eq $pfn })
    (-not $ignorado) -and (-not $removido)
})

if (-not $ambiente.IsValid) {
    foreach ($erro in $ambiente.Errors) {
        Write-SysprepLog -Level 'ERROR' -Message $erro
        Write-Fail "  - $erro"
    }

    # BloqueadoAppx so quando a falha vem da checagem Appx (BCK-073): SysprepBlockers
    # preenchido em modo Warn e aviso adicional, nao a causa do bloqueio.
    $errosNaoAppx = @($ambiente.ErrorDetails | Where-Object { $_.Source -ne 'Appx' }).Count
    $estadoFalha = if ($errosNaoAppx -eq 0 -and $appxRestantes.Count -gt 0) {
        Write-Fail 'Sysprep bloqueado: existem pacotes Appx instalados para usuario, mas nao provisionados para todos os usuarios.'
        Write-Fail 'Consulte o log e valide manualmente antes de tentar generalizar a imagem.'
        'BloqueadoAppx'
    } else {
        Write-Fail 'Pre-verificacao falhou. Corrija os erros acima antes de generalizar a imagem.'
        if ($appxRestantes.Count -gt 0) {
            Write-Warn "Alem disso, $($appxRestantes.Count) pacote(s) Appx precisarao ser resolvidos antes do sysprep."
        }
        'BloqueadoFalhaPreVerificacao'
    }

    if ($script:Session) {
        $jsonSaida = Save-SysprepPreparationReport `
            -Session             $script:Session `
            -Ambiente            $ambiente `
            -Resultados          @() `
            -SysprepEstado       $estadoFalha `
            -SysprepBloqueado    $true `
            -SysprepBloqueadores @($ambiente.SysprepBlockers) `
            -AppxRemovidos       @($appxRemovidos) `
            -MachineSid          $machineSid
        Write-SysprepLog -Message "Relatorio gravado: $jsonSaida"
    }

    Write-SysprepLog -Message "Pre-verificacao falhou ($estadoFalha). Encerrando."
    exit 1
}

Write-Ok "Sistema: $($ambiente.OsVersion) (build $($ambiente.BuildNumber))"

if ($ambiente.BuildNumber -gt 0 -and $ambiente.BuildNumber -lt 22000) {
    Write-Warn "Windows 10 detectado. Os tweaks sao compativeis; alguns podem nao ter efeito em versoes anteriores ao Windows 11."
    Write-SysprepLog -Level 'WARN' -Message "Windows 10 detectado (build $($ambiente.BuildNumber))."
}

Write-SysprepLog -Message "Pre-verificacao concluida. SO: $($ambiente.OsVersion) (build $($ambiente.BuildNumber))."

# ─── fase simulacao (sempre executada) ───────────────────────────────────────

Write-Section 'Simulacao - Tweaks a aplicar no Perfil Default'

$simulados = @(Invoke-SysprepPreparation -RegFilesDirectory $regfilesSysprepDir -DryRun)

foreach ($s in $simulados) {
    Write-Info "  [TWEAK]  $($s.Tweak)"
}
Write-Info '  [BACKUP] Copia de seguranca do NTUSER.DAT criada antes das modificacoes'
if ($autoLogonEncontrado) {
    Write-Info '  [AUTOLOGON] AutoAdminLogon=0 e DefaultPassword removido do registro Winlogon'
}
if ($gpoEncontrado) {
    Write-Info '  [GPO] HKLM:\SOFTWARE\Policies\Microsoft exportada para a pasta de backups e removida (CurrentVersion\Policies preservada)'
}
Write-Info '  [SECEDIT] Politica de seguranca local resetada para padrao Windows (sem complexidade de senha)'
if (-not $SemSysprep) {
    Write-Info '  [APPX] Ciclo interativo: cada bloqueador Appx detectado sera apresentado ao operador para remocao ou cancelamento'
    if ($Confirmar) {
        Write-Info '  [APPX] Modo -Confirmar: remocao automatica de todos os bloqueadores sem prompt'
    }
    if ($IgnorarBloqueadoresAppx -and $IgnorarBloqueadoresAppx.Count -gt 0) {
        Write-Info "  [APPX] Ignorados (fora do ciclo interativo, Sysprep liberado): $($IgnorarBloqueadoresAppx -join ', ')"
    }
    if ($CopiarRelatorioPara) {
        Write-Info "  [ARTEFATOS] Sessao copiada para '$CopiarRelatorioPara' antes do sysprep"
    }
    if (-not $ManterArtefatosNaImagem) {
        Write-Info '  [ARTEFATOS] Backups da sessao (NTUSER.DAT, diretivas) removidos da imagem antes do sysprep'
    }
    Write-Info '  [SYSPREP] sysprep.exe /oobe /generalize /shutdown /quiet  (somente apos confirmacao separada)'
}

Write-Host ''
Write-Info "$($simulados.Count) tweak(s) serao aplicados ao perfil Default."

if ($ApenasDryRun) {
    Write-SysprepLog -Message 'Modo ApenasDryRun: simulacao concluida. Nenhuma alteracao realizada.'
    Write-Ok 'Simulacao concluida. Nenhuma alteracao foi feita no sistema.'
    exit 0
}

# ─── confirmacao ─────────────────────────────────────────────────────────────

Write-Section 'Confirmacao'
Write-Warn 'ATENCAO: As modificacoes serao aplicadas ao perfil Default do Windows.'
Write-Warn 'Todos os usuarios criados apos este ponto herdarao as configuracoes listadas acima.'
Write-Warn 'Um backup do NTUSER.DAT sera criado automaticamente antes de qualquer alteracao.'
Write-Host ''

$confirmacao = if ($Confirmar) {
    Write-SysprepLog -Message 'Confirmacao automatica via -Confirmar.'
    'CONFIRMAR'
} else {
    Read-UserInput -Question 'Digite CONFIRMAR para prosseguir (qualquer outra entrada cancela)'
}

if ($confirmacao -ne 'CONFIRMAR') {
    Write-SysprepLog -Message 'Operacao cancelada pelo operador na etapa de confirmacao.'
    Write-Info 'Operacao cancelada. Nenhuma alteracao foi feita.'
    exit 0
}

Write-SysprepLog -Message 'Confirmacao recebida. Iniciando aplicacao dos tweaks.'

# ─── limpeza pre-sysprep ──────────────────────────────────────────────────────

if ($autoLogonEncontrado) {
    Write-Section 'Desativando AutoLogon'
    $winlogonReg = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Winlogon'
    Set-ItemProperty -Path $winlogonReg -Name 'AutoAdminLogon' -Value '0' -ErrorAction Stop
    Remove-ItemProperty -Path $winlogonReg -Name 'DefaultPassword' -ErrorAction Stop
    Write-Ok 'AutoLogon desativado (AutoAdminLogon=0). Senha removida do registro.'
    Write-SysprepLog -Message 'AutoLogon desativado e DefaultPassword removido.'
}

if ($gpoEncontrado) {
    Write-Section 'Removendo diretivas de grupo do registro'
    # Somente a arvore de politicas gravada por GPO. HKLM:\...\CurrentVersion\Policies
    # e preservada: contem valores padrao do Windows (UAC: EnableLUA,
    # ConsentPromptBehaviorAdmin, PromptOnSecureDesktop) que o reset do secedit
    # com defltbase.inf NAO recria.
    $gpoPath   = 'HKLM:\SOFTWARE\Policies\Microsoft'
    $gpoRegKey = 'HKLM\SOFTWARE\Policies\Microsoft'
    if (Test-Path -LiteralPath $gpoPath) {
        # Backup reversivel antes de remover: sem exportacao confirmada, nao remove.
        # A pasta de backups da sessao so existe sob demanda (CreateBackups).
        if (-not (Test-Path -LiteralPath $script:Session.BackupsPath -PathType Container)) {
            New-Item -ItemType Directory -Path $script:Session.BackupsPath -Force | Out-Null
        }
        $gpoBackup = Join-Path $script:Session.BackupsPath 'politicas-microsoft.reg'
        $prevEAP = $ErrorActionPreference
        $ErrorActionPreference = 'Continue'
        $null = & reg.exe export $gpoRegKey $gpoBackup /y 2>&1
        $exportExit = $LASTEXITCODE
        $ErrorActionPreference = $prevEAP

        if ($exportExit -eq 0 -and (Test-Path -LiteralPath $gpoBackup -PathType Leaf)) {
            Write-SysprepLog -Message "Chave de diretiva exportada: $gpoPath -> $gpoBackup"
            Remove-Item -LiteralPath $gpoPath -Recurse -Force -ErrorAction Stop
            Write-Ok "Removido: $gpoPath (backup: $gpoBackup)"
            Write-SysprepLog -Message "Chave de diretiva removida: $gpoPath"
        }
        else {
            Write-Warn "Falha ao exportar $gpoPath (reg.exe codigo $exportExit); chave mantida para nao remover sem backup."
            Write-SysprepLog -Message "Exportacao de $gpoPath falhou (codigo $exportExit); remocao ignorada."
        }
    }
}

# A politica de seguranca local (secedit) persiste apos a limpeza do registry e
# sobrevive ao Sysprep. Resetar sempre com defltbase.inf garante que restricoes
# de senha e outras politicas nao bloqueiem o OOBE da imagem generalizada.
Write-Section 'Resetando politica de seguranca local'
$defltBase = Join-Path $env:SystemRoot 'inf\defltbase.inf'
$sdbPath   = Join-Path $env:TEMP "wba_secedit_$([System.Guid]::NewGuid().ToString('N')).sdb"
try {
    $prevEAP = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    $saida = & secedit /configure /cfg $defltBase /db $sdbPath /areas SECURITYPOLICY /quiet 2>&1
    $seceditExit = $LASTEXITCODE
    $ErrorActionPreference = $prevEAP
    if ($seceditExit -ne 0) {
        Write-Warn "secedit falhou ao resetar politica de seguranca (codigo $seceditExit)."
        Write-SysprepLog -Level 'WARN' -Message "secedit /configure falhou (codigo $seceditExit): $($saida -join ' ')"
    }
    else {
        Write-Ok 'Politica de seguranca local resetada para valores padrao (sem complexidade de senha).'
        Write-SysprepLog -Message 'Local Security Policy resetada via secedit defltbase.inf.'
    }
}
finally {
    Remove-Item -LiteralPath $sdbPath -Force -ErrorAction Stop
}

# ─── fase execucao ────────────────────────────────────────────────────────────

Write-Section 'Aplicando tweaks ao Perfil Default'

$resultados = @(
    Invoke-SysprepPreparation `
        -RegFilesDirectory $regfilesSysprepDir `
        -BackupsPath $script:Session.BackupsPath
)

foreach ($r in $resultados) {
    $nivel = if ($r.Success) { 'INFO' } else { 'WARN' }
    Write-SysprepLog -Level $nivel -Message "$($r.Tweak): $($r.Message)"
}

$aplicados = @($resultados | Where-Object { $_.Success })
$falhos    = @($resultados | Where-Object { -not $_.Success })

Write-Host ''
Write-Info "$($aplicados.Count) tweak(s) aplicado(s) com sucesso."

if ($falhos.Count -gt 0) {
    Write-Warn "$($falhos.Count) tweak(s) com falha. Consulte o log: $(Join-Path $script:Session.LogsPath 'preparar-imagem.log')"
}

# ─── bloqueio por falha de tweak (Fase 2) ────────────────────────────────────

if ($falhos.Count -gt 0) {
    Write-Fail "$($falhos.Count) tweak(s) falharam. Sysprep bloqueado para evitar imagem incompleta."
    Write-Fail 'Corrija as falhas e execute novamente antes de generalizar o sistema.'
    Write-SysprepLog -Level 'ERROR' -Message "Sysprep bloqueado: $($falhos.Count) tweak(s) falharam."

    $jsonSaida = Save-SysprepPreparationReport `
        -Session          $script:Session `
        -Ambiente         $ambiente `
        -Resultados       $resultados `
        -SysprepEstado    'BloqueadoFalhaTweaks' `
        -SysprepBloqueado $true `
        -MachineSid       $machineSid
    Write-SysprepLog -Message "Relatorio gravado: $jsonSaida"
    Write-Ok "Relatorio JSON: $jsonSaida"
    Write-Title "Sessao encerrada com falha: $($script:Session.Path)"
    exit 1
}

# ─── sysprep.exe ─────────────────────────────────────────────────────────────

$sysprepEstado    = 'NaoSolicitado'
$sysprepExecutado = $false
$sysprepExitCode  = $null
# So e preenchida quando o sysprep e tentado; o relatorio a consulta mesmo com -SemSysprep (StrictMode).
$validacaoSysprep = $null

if ($SemSysprep) {
    $sysprepEstado = 'IgnoradoPorParametro'
    Write-Info 'Sysprep ignorado por -SemSysprep.'
    Write-SysprepLog -Message 'Sysprep ignorado por parametro -SemSysprep.'
}
else {
    Write-Section 'Execucao do sysprep.exe'
    if ($env:SESSIONNAME -like 'RDP-Tcp*') {
        Write-Warn 'Sessao RDP detectada: o sysprep.exe nao suporta sessao remota. Execute pelo console da VM (Proxmox/Hyper-V).'
        Write-SysprepLog -Level 'WARN' -Message "Sessao RDP detectada ($env:SESSIONNAME); o sysprep exige console."
    }
    Write-Warn 'O sysprep.exe ira DESLIGAR o sistema apos a generalizacao.'
    Write-Warn 'Salve todos os arquivos abertos antes de confirmar.'
    Write-Host ''

    $executarSysprep = if ($ConfirmarSysprep) {
        Write-SysprepLog -Message 'Sysprep confirmado automaticamente via -ConfirmarSysprep.'
        $true
    } else {
        Read-YesNo `
            -Question 'Executar sysprep.exe /oobe /generalize /shutdown agora?' `
            -DefaultYes:$false
    }

    if ($executarSysprep) {
        $sysprepExe = [System.IO.Path]::Combine(
            [System.Environment]::GetFolderPath([System.Environment+SpecialFolder]::System),
            'Sysprep',
            'sysprep.exe'
        )
        Write-Section 'Removendo pacotes Appx bloqueadores'
        Write-SysprepLog -Message 'Iniciando ciclo de remocao interativa de bloqueadores Appx.'

        $appxRemocaoFalhou = [System.Collections.Generic.HashSet[string]]::new(
            [System.StringComparer]::OrdinalIgnoreCase)
        $appxUltimoScan = $null
        $appxCiclo      = 0

        while ($true) {
            $appxCiclo++
            # Consulta direta dos bloqueadores: falha na consulta nao pode virar "nenhum
            # bloqueador" (BCK-078) e bloqueia o sysprep (spec 03 §6).
            try {
                $appxUltimoScan = @(Get-SysprepAppxProvisioningIssue)
            }
            catch {
                $falhaConsultaAppx = $_.Exception.Message
                Write-Fail "Nao foi possivel validar os pacotes Appx: $falhaConsultaAppx"
                Write-SysprepLog -Level 'ERROR' -Message "Ciclo ${appxCiclo}: consulta Appx falhou: $falhaConsultaAppx"
                $jsonSaida = Save-SysprepPreparationReport `
                    -Session             $script:Session `
                    -Ambiente            $ambiente `
                    -Resultados          $resultados `
                    -SysprepEstado       'BloqueadoAppx' `
                    -SysprepBloqueado    $true `
                    -AppxRemovidos       @($appxRemovidos) `
                    -ErrosAdicionais     @($falhaConsultaAppx) `
                    -MachineSid          $machineSid
                Write-SysprepLog -Message "Relatorio gravado: $jsonSaida"
                Write-Ok "Relatorio JSON: $jsonSaida"
                Write-Title "Sessao encerrada com bloqueio: $($script:Session.Path)"
                exit 1
            }

            # Pacotes em -IgnorarBloqueadoresAppx ficam fora do ciclo interativo;
            # o gate final abaixo e o sysprep.exe sao os arbitros para eles.
            $bloqueadoresAtivos = @($appxUltimoScan | Where-Object {
                -not ($IgnorarBloqueadoresAppx -and $_.Name -in $IgnorarBloqueadoresAppx)
            })

            if ($bloqueadoresAtivos.Count -eq 0) {
                $msg = if ($appxCiclo -eq 1) {
                    'Nenhum pacote Appx bloqueador encontrado.'
                } else {
                    'Todos os bloqueadores Appx foram resolvidos.'
                }
                Write-Ok $msg
                Write-SysprepLog -Message "Ciclo ${appxCiclo}: sem bloqueadores Appx ativos. Prosseguindo."
                break
            }

            Write-SysprepLog -Message "Ciclo ${appxCiclo}: $($bloqueadoresAtivos.Count) bloqueador(es) detectado(s)."

            foreach ($bloqueador in $bloqueadoresAtivos) {
                if ($appxRemocaoFalhou.Contains($bloqueador.PackageFullName)) {
                    Write-Fail "Remocao ja tentada e falhou para '$($bloqueador.Name)'. Sysprep nao pode prosseguir."
                    Write-SysprepLog -Level 'ERROR' -Message "Remocao previa falhou para $($bloqueador.PackageFullName). Sysprep bloqueado."
                    $jsonSaida = Save-SysprepPreparationReport `
                        -Session             $script:Session `
                        -Ambiente            $ambiente `
                        -Resultados          $resultados `
                        -SysprepEstado       'BloqueadoAppx' `
                        -SysprepBloqueado    $true `
                        -SysprepBloqueadores @($appxUltimoScan) `
                        -AppxRemovidos       @($appxRemovidos) `
                        -MachineSid          $machineSid
                    Write-SysprepLog -Message "Relatorio gravado: $jsonSaida"
                    Write-Ok "Relatorio JSON: $jsonSaida"
                    Write-Title "Sessao encerrada com bloqueio: $($script:Session.Path)"
                    exit 1
                }

                $removerAppx = if ($RemoverBloqueadoresAppx) {
                    Write-SysprepLog -Message "Remocao autorizada por -RemoverBloqueadoresAppx: $($bloqueador.PackageFullName)"
                    Write-Info "Removendo por -RemoverBloqueadoresAppx: $($bloqueador.Name)"
                    $true
                } elseif ($Confirmar) {
                    Write-SysprepLog -Message "Remocao automatica por -Confirmar: $($bloqueador.PackageFullName)"
                    Write-Warn "Removendo automaticamente (-Confirmar): $($bloqueador.Name)"
                    $true
                } else {
                    Read-YesNo `
                        -Question "Pacote '$($bloqueador.Name)' e bloqueante para Sysprep. Deseja remover?" `
                        -DefaultYes:$false
                }

                if (-not $removerAppx) {
                    Write-Fail "Operador cancelou a remocao de '$($bloqueador.Name)'. Sysprep nao sera executado."
                    Write-SysprepLog -Level 'ERROR' -Message "Operador recusou remocao de $($bloqueador.PackageFullName). Sysprep cancelado."
                    $jsonSaida = Save-SysprepPreparationReport `
                        -Session             $script:Session `
                        -Ambiente            $ambiente `
                        -Resultados          $resultados `
                        -SysprepEstado       'CanceladoPeloOperador' `
                        -SysprepBloqueado    $true `
                        -SysprepBloqueadores @($appxUltimoScan) `
                        -AppxRemovidos       @($appxRemovidos) `
                        -MachineSid          $machineSid
                    Write-SysprepLog -Message "Relatorio gravado: $jsonSaida"
                    Write-Ok "Relatorio JSON: $jsonSaida"
                    Write-Title "Sessao encerrada: cancelado pelo operador."
                    exit 1
                }

                Write-SysprepLog -Message "Removendo Appx bloqueador: $($bloqueador.PackageFullName)"
                try {
                    Remove-AppxPackage -Package $bloqueador.PackageFullName -AllUsers -ErrorAction Stop
                    Write-Ok "Removido: $($bloqueador.Name)"
                    Write-SysprepLog -Message "Appx removido: $($bloqueador.PackageFullName)"
                    $appxRemovidos += [pscustomobject]@{
                        Name            = $bloqueador.Name
                        PackageFullName = $bloqueador.PackageFullName
                    }
                }
                catch {
                    [void]$appxRemocaoFalhou.Add($bloqueador.PackageFullName)
                    Write-Warn "Falha ao remover '$($bloqueador.Name)': $($_.Exception.Message)"
                    Write-SysprepLog -Level 'WARN' -Message "Falha ao remover $($bloqueador.PackageFullName): $($_.Exception.Message)"
                }
            }
        }

        Write-SysprepLog -Message 'Validando bloqueadores Appx antes de iniciar sysprep.exe.'
        $validacaoSysprep = Test-SysprepEnvironment -AppxPolicy 'Block'

        # Cada bloqueador Appx adiciona exatamente um erro em Test-SysprepEnvironment.
        # Subtrair a contagem de ignorados revela se ha erros remanescentes reais.
        $bloqueadoresIgnoradosCount = if ($IgnorarBloqueadoresAppx -and $validacaoSysprep.SysprepBlockers) {
            @($validacaoSysprep.SysprepBlockers | Where-Object { $_.Name -in $IgnorarBloqueadoresAppx }).Count
        } else { 0 }
        $errosRemanescentes = $validacaoSysprep.Errors.Count - $bloqueadoresIgnoradosCount
        $validoEfetivo = $validacaoSysprep.IsValid -or ($errosRemanescentes -eq 0)

        if (-not $validoEfetivo) {
            foreach ($erro in $validacaoSysprep.Errors) {
                Write-SysprepLog -Level 'ERROR' -Message $erro
                Write-Fail "  - $erro"
            }

            # Mesma regra da pre-verificacao (BCK-073): a origem do erro decide o
            # estado, nao a presenca de SysprepBlockers.
            $errosNaoAppx = @($validacaoSysprep.ErrorDetails | Where-Object { $_.Source -ne 'Appx' }).Count
            $sysprepEstado = if ($errosNaoAppx -eq 0) {
                Write-Fail 'Sysprep bloqueado: existem pacotes Appx instalados para usuario, mas nao provisionados para todos os usuarios.'
                Write-Fail 'Corrija os bloqueadores Appx antes de generalizar a imagem.'
                'BloqueadoAppx'
            }
            else {
                Write-Fail 'Sysprep bloqueado: a pre-verificacao obrigatoria falhou. Corrija os erros acima.'
                'BloqueadoFalhaPreVerificacao'
            }

            $jsonSaida = Save-SysprepPreparationReport `
                -Session              $script:Session `
                -Ambiente             $validacaoSysprep `
                -Resultados           $resultados `
                -SysprepEstado        $sysprepEstado `
                -SysprepBloqueado     $true `
                -SysprepBloqueadores  @($validacaoSysprep.SysprepBlockers) `
                -AppxRemovidos        @($appxRemovidos) `
                -MachineSid           $machineSid
            Write-SysprepLog -Message "Relatorio gravado: $jsonSaida"
            Write-Ok "Relatorio JSON: $jsonSaida"
            Write-Title "Sessao encerrada com bloqueio: $($script:Session.Path)"
            exit 1
        }

        # O /shutdown desliga a maquina logo que o sysprep termina: o relatorio precisa estar
        # gravado (e copiado para fora da imagem, quando pedido) ANTES de iniciar (BCK-072).
        $sysprepEstado    = 'Iniciado'
        $sysprepExecutado = $true
        $jsonSaida = Save-SysprepPreparationReport `
            -Session             $script:Session `
            -Ambiente            $validacaoSysprep `
            -Resultados          $resultados `
            -SysprepEstado       $sysprepEstado `
            -SysprepExecutado    $true `
            -SysprepBloqueadores @($validacaoSysprep.SysprepBlockers) `
            -AppxRemovidos       @($appxRemovidos) `
            -MachineSid          $machineSid
        Write-SysprepLog -Message "Relatorio gravado antes do sysprep: $jsonSaida"

        Write-Section 'Artefatos da sessao'
        try {
            $artefatos = Move-SysprepSessionArtifact `
                -Session      $script:Session `
                -CopyTo       $CopiarRelatorioPara `
                -KeepInImage:$ManterArtefatosNaImagem `
                -Confirm:$false
        }
        catch {
            Write-Fail "Falha ao tirar os artefatos da sessao da imagem: $($_.Exception.Message)"
            Write-Fail 'Sysprep nao executado. Corrija o destino de -CopiarRelatorioPara ou use -ManterArtefatosNaImagem.'
            Write-SysprepLog -Level 'ERROR' -Message "Falha ao mover artefatos da sessao: $($_.Exception.Message). Sysprep cancelado."
            $null = Save-SysprepPreparationReport `
                -Session             $script:Session `
                -Ambiente            $validacaoSysprep `
                -Resultados          $resultados `
                -SysprepEstado       'BloqueadoArtefatos' `
                -SysprepBloqueado    $true `
                -SysprepBloqueadores @($validacaoSysprep.SysprepBlockers) `
                -AppxRemovidos       @($appxRemovidos) `
                -MachineSid          $machineSid
            Write-Title "Sessao encerrada com bloqueio: $($script:Session.Path)"
            exit 1
        }

        $script:Session = $artefatos.Session
        if ($artefatos.CopiedTo) {
            Write-Ok "Sessao copiada para fora da imagem: $($artefatos.CopiedTo)"
            Write-SysprepLog -Message "Sessao copiada para $($artefatos.CopiedTo)."
        }
        foreach ($removido in $artefatos.RemovedPaths) {
            Write-Ok "Removido da imagem: $removido"
            Write-SysprepLog -Message "Removido da imagem antes do sysprep: $removido"
        }
        if ($ManterArtefatosNaImagem) {
            Write-Warn "Artefatos mantidos na imagem por -ManterArtefatosNaImagem: $($script:Session.Path)"
        }
        elseif (-not $artefatos.CopiedTo) {
            Write-Warn "Relatorio e log desta sessao ficam na imagem em $($script:Session.Path). Use -CopiarRelatorioPara para tira-los."
        }
        Write-Info "Outras pastas em $($script:Session.ReportsRoot) tambem vao para a imagem; limpe antes de capturar se necessario."

        # Evidencia de execucao (BCK-076): o sysprep.exe pode retornar 0 mesmo tendo
        # falhado (ex.: 0x800F0975, reserved storage em uso por atualizacao). O
        # setuperr.log do Panther so cresce quando ha erro; ExitCode 0 com o
        # setuperr.log intacto significa que nada foi generalizado.
        $setuperrPath     = Join-Path $env:SystemRoot 'System32\Sysprep\Panther\setuperr.log'
        $setuperrTamAntes = if (Test-Path -LiteralPath $setuperrPath) { (Get-Item -LiteralPath $setuperrPath).Length } else { 0 }

        Write-SysprepLog -Message 'Iniciando sysprep.exe /oobe /generalize /shutdown /quiet.'
        Write-Warn 'Executando sysprep.exe. O sistema sera desligado em instantes...'

        # Processo que nao chegou a iniciar nao tem ExitCode: fica $null, SysprepExecutado
        # volta a $false e a saida e 1 (spec 04 §9, BCK-078).
        try {
            $sysprepExitCode = Invoke-SysprepGeneralize -SysprepPath $sysprepExe -Confirm:$false
            Write-SysprepLog -Message "sysprep.exe encerrado com ExitCode: $sysprepExitCode."
        }
        catch {
            $sysprepExitCode  = $null
            $sysprepExecutado = $false
            Write-Fail "Nao foi possivel iniciar o sysprep.exe: $($_.Exception.Message)"
            Write-SysprepLog -Level 'ERROR' -Message "Falha ao iniciar sysprep.exe: $($_.Exception.Message)"
        }

        $setuperrTamDepois = if (Test-Path -LiteralPath $setuperrPath) { (Get-Item -LiteralPath $setuperrPath).Length } else { 0 }
        if ($null -ne $sysprepExitCode -and $sysprepExitCode -eq 0 -and $setuperrTamDepois -eq $setuperrTamAntes) {
            $sysprepEstado = 'Concluido'
        }
        else {
            $sysprepEstado = 'Falhou'
            if ($null -eq $sysprepExitCode) {
                Write-Fail 'sysprep.exe nao executou: nada foi generalizado.'
            }
            elseif ($sysprepExitCode -ne 0) {
                Write-Fail "sysprep.exe falhou com ExitCode $sysprepExitCode."
            }
            else {
                Write-Fail 'sysprep.exe retornou 0 mas registrou erro no Panther: o generalizar nao foi concluido.'
            }

            # So o que esta execucao gravou no setuperr.log, nunca erro de execucao anterior (BCK-078).
            $linhasNovas = @()
            try {
                $linhasNovas = @(Get-SysprepPantherErrorTail -Path $setuperrPath -Offset $setuperrTamAntes -Tail 12)
            }
            catch {
                Write-SysprepLog -Level 'WARN' -Message "Nao foi possivel ler ${setuperrPath}: $($_.Exception.Message)"
            }
            if ($linhasNovas.Count -gt 0) {
                Write-Fail "Detalhes em $setuperrPath :"
                foreach ($linhaErro in $linhasNovas) {
                    Write-Fail "  $linhaErro"
                    Write-SysprepLog -Level 'ERROR' -Message "setuperr.log: $linhaErro"
                }
            }
            else {
                Write-Fail "Nenhum erro novo em $setuperrPath nesta execucao; veja tambem setupact.log na mesma pasta."
            }
            Write-SysprepLog -Level 'ERROR' -Message "Sysprep falhou (ExitCode $sysprepExitCode). Verifique $setuperrPath."
        }
    }
    else {
        $sysprepEstado = 'IgnoradoPeloOperador'
        Write-Info 'Execucao do sysprep.exe ignorada. Execute manualmente quando pronto.'
        Write-SysprepLog -Message 'Execucao do sysprep.exe ignorada pelo operador.'
    }
}

# ─── relatorio ───────────────────────────────────────────────────────────────

Write-Section 'Relatorio da sessao'

# Usa a validacao pos-remocao de bloqueadores Appx quando ela existir (sysprep foi tentado);
# caso contrario cai no scan inicial ($ambiente) para nao referenciar variavel inexistente.
$ambienteFinal = if ($validacaoSysprep) { $validacaoSysprep } else { $ambiente }

$jsonPath = Save-SysprepPreparationReport `
    -Session             $script:Session `
    -Ambiente            $ambienteFinal `
    -Resultados          $resultados `
    -SysprepEstado       $sysprepEstado `
    -SysprepExecutado    $sysprepExecutado `
    -SysprepExitCode     $sysprepExitCode `
    -SysprepBloqueadores @($ambienteFinal.SysprepBlockers) `
    -AppxRemovidos       @($appxRemovidos) `
    -MachineSid          $machineSid

Write-SysprepLog -Message 'Sessao encerrada.'
Write-Ok "Relatorio JSON: $jsonPath"
Write-Title "Sessao concluida: $($script:Session.Path)"

if ($sysprepEstado -eq 'Falhou') {
    # ExitCode 0 com falha registrada (BCK-076) nao pode sair como sucesso.
    # Sem ExitCode (processo nao iniciou) ou ExitCode 0 com falha: sai com 1.
    if ($null -ne $sysprepExitCode -and $sysprepExitCode -ne 0) { exit $sysprepExitCode }
    exit 1
}
