<#
.SYNOPSIS
    Configura acesso remoto (RDP) no Windows.

.DESCRIPTION
    Habilita, desabilita e configura o Area de Trabalho Remota (RDP) no Windows 10/11 Pro+.
    Suporta: diagnostico completo, habilitacao/desabilitacao, mudanca de porta,
    autenticacao NLA, gerenciamento de usuarios e regras de firewall.

    Verificacao de suporte: Windows Home nao suporta hospedagem RDP.
    O script detecta e exibe mensagem orientando para Pro/Enterprise/Education.

    Modo Diagnostico (padrao): Exibe estado atual do RDP.

.PARAMETER Acao
    Acao a executar: Diagnostico (padrao), Habilitar, Desabilitar, ConfigurarPorta,
    AdicionarUsuario, RemoverUsuario, AbrirFirewall, FecharFirewall.

.PARAMETER Porta
    Porta TCP do RDP. Padrao: 3389.

.PARAMETER NivelAutenticacao
    Nivel de autenticacao NLA: Required (padrao, recomendado) ou None.

.PARAMETER Usuario
    Nome do usuario para adicionar/remover do grupo Remote Desktop Users.

.PARAMETER DryRun
    Simula a acao sem executar.

.PARAMETER GerarHtml
    Gera relatorio HTML adicional.

.PARAMETER AbrirRelatorio
    Abre o relatorio ao final.

.PARAMETER Path
    Diretorio raiz de relatorios.

.EXAMPLE
    .\configurar-acesso-remoto.ps1

.EXAMPLE
    .\configurar-acesso-remoto.ps1 -Acao Habilitar

.EXAMPLE
    .\configurar-acesso-remoto.ps1 -Acao ConfigurarPorta -Porta 3390

.EXAMPLE
    .\configurar-acesso-remoto.ps1 -Acao AdicionarUsuario -Usuario "joao"

.EXAMPLE
    .\configurar-acesso-remoto.ps1 -Acao AbrirFirewall -Porta 3390

.NOTES
    Projeto: wba-windows-toolkit
    Autor: wbaamaral
    Requer Windows Pro, Enterprise ou Education (Home nao suporta hospedagem RDP).
#>
#Requires -Version 5.1

[CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'High')]
param(
    [ValidateSet('Diagnostico', 'Habilitar', 'Desabilitar', 'ConfigurarPorta',
                 'AdicionarUsuario', 'RemoverUsuario', 'AbrirFirewall', 'FecharFirewall')]
    [string]$Acao = 'Diagnostico',

    [ValidateRange(1, 65535)]
    [int]$Porta = 3389,

    [ValidateSet('Required', 'None')]
    [string]$NivelAutenticacao = 'Required',

    [string]$Usuario,

    [switch]$DryRun,

    [switch]$GerarHtml,

    [switch]$AbrirRelatorio,

    [Alias('DiretorioSaida')]
    [string]$Path,

    [switch]$Help
)

function Show-Help {
    [CmdletBinding()]
    param()
    $scriptName = $MyInvocation.ScriptName | Split-Path -Leaf
    Write-Host ""
    Write-Host "Configuracao de Acesso Remoto (RDP)" -ForegroundColor Cyan
    Write-Host ""
    Write-Host "Uso:  .\$scriptName [opcoes]"
    Write-Host ""
    Write-Host "  -Acao <valor>              Diagnostico (padrao), Habilitar, Desabilitar, ConfigurarPorta,"
    Write-Host "                             AdicionarUsuario, RemoverUsuario, AbrirFirewall, FecharFirewall."
    Write-Host "  -Porta <n>                 Porta TCP do RDP. Padrao: 3389."
    Write-Host "  -NivelAutenticacao <valor> Nivel de autenticacao NLA: Required (padrao) ou None."
    Write-Host "  -Usuario '<nome>'          Usuario para adicionar/remover do grupo Remote Desktop Users."
    Write-Host "  -DryRun                    Simula a acao sem executar."
    Write-Host "  -GerarHtml                 Gera relatorio HTML adicional."
    Write-Host "  -AbrirRelatorio            Abre o relatorio ao final."
    Write-Host "  -DiretorioSaida '<dir>'    Diretorio raiz de relatorios."
    Write-Host "  -Help                      Esta ajuda."
    Write-Host ""
    Write-Host "Windows Home nao suporta hospedagem RDP (requer Pro, Enterprise ou Education)."
    Write-Host ""
    Write-Host "Exemplos:"
    Write-Host "  .\$scriptName"
    Write-Host "  .\$scriptName -Acao Habilitar"
    Write-Host "  .\$scriptName -Acao ConfigurarPorta -Porta 3390"
    Write-Host "  .\$scriptName -Acao AdicionarUsuario -Usuario 'joao'"
    Write-Host "  .\$scriptName -Acao AbrirFirewall -Porta 3390"
    Write-Host ""
}

if ($Help) {
    Show-Help
    exit 0
}

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
[Console]::InputEncoding  = [System.Text.Encoding]::UTF8
$OutputEncoding           = [System.Text.Encoding]::UTF8
$PSDefaultParameterValues['Out-File:Encoding']    = 'utf8'
$PSDefaultParameterValues['Set-Content:Encoding'] = 'utf8'
$PSDefaultParameterValues['Add-Content:Encoding'] = 'utf8'
try { chcp 65001 | Out-Null }
catch { Write-Verbose "Nao foi possivel ajustar a pagina de codigo do console para UTF-8: $($_.Exception.Message)" }

$ScriptName = $MyInvocation.MyCommand.Name
$ScriptPath = $PSCommandPath
$ScriptDir  = $PSScriptRoot
$ToolkitRoot = Split-Path -Parent $ScriptDir

# === Dependencias: dot-source direto (nao depende de Import-Module) ===
$coreModuleRoot = Join-Path $ToolkitRoot 'modules/WbaToolkit.Core'

if (-not (Test-Path -LiteralPath $coreModuleRoot)) {
    Write-Host "[FALHA] Modulo nao encontrado: $coreModuleRoot" -ForegroundColor Red
    Write-Host "        Solucao: verifique o clone do repositorio em $ToolkitRoot" -ForegroundColor Yellow
    exit 1
}

try {
    foreach ($sub in @('Private', 'Public')) {
        $dir = Join-Path $coreModuleRoot $sub
        if (Test-Path -LiteralPath $dir) {
            Get-ChildItem -LiteralPath $dir -Filter '*.ps1' -File | ForEach-Object { . $_.FullName }
        }
    }
}
catch {
    Write-Host "[FALHA] Nao foi possivel carregar os modulos do toolkit." -ForegroundColor Red
    Write-Host "        Erro: $($_.Exception.Message)" -ForegroundColor Yellow
    Write-Host "        Solucao: Set-ExecutionPolicy -Scope CurrentUser RemoteSigned -Force" -ForegroundColor Yellow
    exit 1
}

if (-not (Test-IsAdministrator)) {
    Write-Warn 'Operacao requer privilegios de Administrador. Reabrindo elevado...'
    $relaunch = New-ToolkitElevationCommand -ScriptPath $PSCommandPath -BoundParameters $PSBoundParameters
    Start-Process powershell.exe -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-Command', $relaunch) -Verb RunAs
    exit
}

$ReportSession = Initialize-ToolkitReportSession -ReportsRoot $Path -ModuleName 'acesso-remoto'
$logFile = Join-Path $ReportSession.LogsPath "$($ScriptName -replace '\.ps1$','').log"
$transcriptActive = $false
try {
    Start-Transcript -Path $logFile -ErrorAction Stop | Out-Null
    $transcriptActive = $true
} catch {
    Write-Warning "Nao foi possivel iniciar o log de transcricao: $($_.Exception.Message)"
}

# ---------------------------------------------------------------------------
# Funcoes internas
# ---------------------------------------------------------------------------

function Invoke-RdpOptionalQuery {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][scriptblock]$Operation,
        [Parameter(Mandatory = $true)][string]$Description,
        [object]$DefaultValue = $null
    )

    try { return & $Operation }
    catch {
        Write-Verbose "Consulta opcional indisponivel ($Description): $($_.Exception.Message)"
        return $DefaultValue
    }
}

function Test-RdpSupport {
    # EditionID nao depende do idioma; o Caption e traduzido (ADR 0034). Home = 'Core*'.
    $edition = Invoke-RdpOptionalQuery -Description 'edicao do Windows' -Operation {
        (Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' -Name 'EditionID' -ErrorAction Stop).EditionID
    }
    if ([string]::IsNullOrWhiteSpace([string]$edition)) { return $true }
    return -not ([string]$edition -like 'Core*')
}

function Get-RdpStatus {
    $tsKey = 'HKLM:\SYSTEM\CurrentControlSet\Control\Terminal Server'
    $tcpKey = 'HKLM:\SYSTEM\CurrentControlSet\Control\Terminal Server\WinStations\RDP-Tcp'

    $denyConnections = (Invoke-RdpOptionalQuery -Description 'estado RDP no registro' -Operation { Get-ItemProperty -Path $tsKey -Name 'fDenyTSConnections' -ErrorAction Stop }).fDenyTSConnections
    $rdpEnabled = ($denyConnections -ne 1)

    $portNumber = (Invoke-RdpOptionalQuery -Description 'porta RDP no registro' -Operation { Get-ItemProperty -Path $tcpKey -Name 'PortNumber' -ErrorAction Stop }).PortNumber
    if (-not $portNumber) { $portNumber = 3389 }

    $nla = (Invoke-RdpOptionalQuery -Description 'NLA no registro' -Operation { Get-ItemProperty -Path $tcpKey -Name 'UserAuthentication' -ErrorAction Stop }).UserAuthentication
    $nlaEnabled = ($nla -eq 1)

    $svc = Invoke-RdpOptionalQuery -Description 'servico TermService' -Operation { Get-Service -Name TermService -ErrorAction Stop }
    $svcStatus = if ($svc) { $svc.Status.ToString() } else { 'Nao encontrado' }
    $svcStartType = if ($svc) { $svc.StartType.ToString() } else { 'N/A' }

    $rdpUsers = Get-RdpGroupMembers

    $fwRule = Invoke-RdpOptionalQuery -Description 'regras de firewall RDP' -DefaultValue @() -Operation { Get-NetFirewallRule -ErrorAction Stop } |
        Where-Object { $_.Direction -eq 'Inbound' -and $_.Enabled -eq 'True' -and
            ($_.DisplayGroup -in @('Remote Desktop', 'Área de Trabalho Remota') -or
             $_.Group -eq '@FirewallAPI.dll,-28752' -or
             $_.DisplayName -match 'WBA RDP Custom') } |
        Select-Object -First 1

    $fwCustomPort = Invoke-RdpOptionalQuery -Description 'regra de firewall RDP personalizada' -DefaultValue @() -Operation { Get-NetFirewallRule -ErrorAction Stop } |
        Where-Object { $_.Direction -eq 'Inbound' -and $_.Enabled -eq 'True' -and $_.DisplayName -match "WBA RDP Custom.*$portNumber" } |
        Select-Object -First 1

    [pscustomobject]@{
        RdpEnabled       = $rdpEnabled
        Porta            = $portNumber
        NlaEnabled       = $nlaEnabled
        ServicoStatus    = $svcStatus
        ServicoStartType = $svcStartType
        UsuariosRDP      = @($rdpUsers)
        FirewallRDP      = [bool]$fwRule
        FirewallPorta    = [bool]$fwCustomPort
        SuportaRDP       = (Test-RdpSupport)
    }
}

function Set-RdpEnabled {
    param([bool]$Enabled)
    $tsKey = 'HKLM:\SYSTEM\CurrentControlSet\Control\Terminal Server'
    $value = if ($Enabled) { 0 } else { 1 }
    Set-ItemProperty -Path $tsKey -Name 'fDenyTSConnections' -Value $value -Type DWord -Force
}

function Set-RdpPortInternal {
    param([int]$NewPort)
    $tcpKey = 'HKLM:\SYSTEM\CurrentControlSet\Control\Terminal Server\WinStations\RDP-Tcp'
    Set-ItemProperty -Path $tcpKey -Name 'PortNumber' -Value $NewPort -Type DWord -Force
}

function Set-RdpNlaInternal {
    param([bool]$Required)
    $tcpKey = 'HKLM:\SYSTEM\CurrentControlSet\Control\Terminal Server\WinStations\RDP-Tcp'
    $value = if ($Required) { 1 } else { 0 }
    Set-ItemProperty -Path $tcpKey -Name 'UserAuthentication' -Value $value -Type DWord -Force
}

function Set-RdpServiceState {
    param([string]$State)
    $svc = Invoke-RdpOptionalQuery -Description 'servico TermService' -Operation { Get-Service -Name TermService -ErrorAction Stop }
    if (-not $svc) { return }
    switch ($State) {
        'Running'  { Start-Service -Name TermService -ErrorAction Stop }
        'Stopped'  { Stop-Service -Name TermService -Force -ErrorAction Stop }
        'Automatic' { Set-Service -Name TermService -StartupType Automatic -ErrorAction Stop }
        'Disabled'  { Set-Service -Name TermService -StartupType Disabled -ErrorAction Stop }
    }
}

function Add-RdpFirewallRule {
    param([int]$RulePort)
    $existing = Invoke-RdpOptionalQuery -Description "regra de firewall RDP $RulePort" -Operation { Get-NetFirewallRule -DisplayName "WBA RDP Custom ($RulePort)" -ErrorAction Stop }
    if ($existing) {
        Enable-NetFirewallRule -DisplayName "WBA RDP Custom ($RulePort)" -ErrorAction Stop
        return
    }
    New-NetFirewallRule -DisplayName "WBA RDP Custom ($RulePort)" `
        -Direction Inbound -Protocol TCP -LocalPort $RulePort `
        -Action Allow -Profile Any -Description "Regra WBA Toolkit para RDP na porta $RulePort" | Out-Null
}

function Remove-RdpFirewallRule {
    param([int]$RulePort)
    $existing = Invoke-RdpOptionalQuery -Description "regra de firewall RDP $RulePort" -Operation { Get-NetFirewallRule -DisplayName "WBA RDP Custom ($RulePort)" -ErrorAction Stop }
    if ($existing) {
        Remove-NetFirewallRule -DisplayName "WBA RDP Custom ($RulePort)" -ErrorAction Stop
    }
}

function Get-RdpGroup {
    $groups = Invoke-RdpOptionalQuery -Description 'grupos locais' -DefaultValue @() -Operation { Get-LocalGroup -ErrorAction Stop }
    # Somente pelo SID bem-conhecido (ADR 0034): o nome do grupo e traduzido.
    return ($groups | Where-Object { $_.SID -eq 'S-1-5-32-555' } | Select-Object -First 1)
}

function Get-RdpGroupMembers {
    $group = Get-RdpGroup
    if (-not $group) { return @() }
    $members = Invoke-RdpOptionalQuery -Description "membros do grupo $($group.Name)" -DefaultValue @() -Operation { Get-LocalGroupMember -Group $group -ErrorAction Stop }
    return @($members | ForEach-Object { $_.Name })
}

# ---------------------------------------------------------------------------
# Execucao principal
# ---------------------------------------------------------------------------

try {
    Write-Title "Configuracao de Acesso Remoto (RDP)"

    if (-not (Test-RdpSupport)) {
        $os = Invoke-RdpOptionalQuery -Description 'edicao do Windows' -Operation { Get-CimInstance Win32_OperatingSystem -ErrorAction Stop }
        $caption = if ($os) { $os.Caption } else { 'desconhecida' }
        Write-Fail "Esta versao do Windows ($caption) nao suporta hospedagem de Area de Trabalho Remota (RDP)."
        Write-Warn "RDP requer Windows Pro, Enterprise ou Education. Windows Home permite somente conexao remota."
        Write-Fail "Operacao encerrada. Versao incompativel: $caption"
        return
    }

    Write-Host ""

    if ($DryRun) {
        Write-Warn "MODO DRYRUN: Nenhuma alteracao sera aplicada."
        Write-Host ""
    }

    $status = Get-RdpStatus

    switch ($Acao) {
        'Diagnostico' {
            Write-Section "Status do RDP"
            $rdpColor = if ($status.RdpEnabled) { 'Green' } else { 'Red' }
            $rdpIcon  = if ($status.RdpEnabled) { '[ATIVO]' } else { '[INATIVO]' }
            Write-Host "  $rdpIcon RDP" -ForegroundColor $rdpColor

            Write-Host "  Porta:           $($status.Porta)" -ForegroundColor Gray

            $nlaColor = if ($status.NlaEnabled) { 'Green' } else { 'Yellow' }
            $nlaText  = if ($status.NlaEnabled) { 'Ativada (Required)' } else { 'Desativada (None)' }
            Write-Host "  NLA:             $nlaText" -ForegroundColor $nlaColor

            $svcColor = switch ($status.ServicoStatus) {
                'Running' { 'Green' }
                'Stopped' { 'Yellow' }
                default   { 'Red' }
            }
            Write-Host "  Servico:         $($status.ServicoStatus) ($($status.ServicoStartType))" -ForegroundColor $svcColor

            $fwColor = if ($status.FirewallRDP) { 'Green' } else { 'Red' }
            $fwText  = if ($status.FirewallRDP) { 'Ativo' } else { 'Sem regra' }
            Write-Host "  Firewall:        $fwText" -ForegroundColor $fwColor

            Write-Host ""
            Write-Section "Usuarios habilitados"
            if ($status.UsuariosRDP.Count -gt 0) {
                foreach ($u in $status.UsuariosRDP) {
                    Write-Host "  - $u" -ForegroundColor Cyan
                }
            } else {
                Write-Info "Nenhum usuario no grupo de acesso remoto."
            }

            Write-Host ""
            if ($status.RdpEnabled -and $status.ServicoStatus -eq 'Running') {
                Write-Ok "RDP operacional na porta $($status.Porta)."
            }
            elseif ($status.RdpEnabled) {
                Write-Warn "RDP habilitado mas servico $($status.ServicoStatus)."
            }
            else {
                Write-Info "RDP desabilitado. Use -Acao Habilitar para ativar."
            }
        }

        'Habilitar' {
            Write-Section "Habilitando RDP"
            if ($DryRun -or -not $PSCmdlet.ShouldProcess('RDP, TermService e NLA', 'Habilitar acesso remoto')) {
                Write-Info "[SIMULACAO] RDP seria habilitado na porta $($status.Porta)."
                Write-Info "[SIMULACAO] Servico TermService seria iniciado."
            } else {
                Set-RdpEnabled -Enabled $true
                Write-Ok "RDP habilitado no registro."

                Set-RdpServiceState -State 'Automatic'
                Set-RdpServiceState -State 'Running'
                Write-Ok "Servico TermService em automatico e iniciado."

                if ($NivelAutenticacao -eq 'Required') {
                    Set-RdpNlaInternal -Required $true
                    Write-Ok "NLA (autenticacao de rede) ativada."
                }

                Add-RdpFirewallRule -RulePort $status.Porta
                Write-Ok "Regra de firewall liberada para porta $($status.Porta)."

                Write-Ok "RDP habilitado e operacional."
            }
        }

        'Desabilitar' {
            Write-Section "Desabilitando RDP"
            if ($DryRun -or -not $PSCmdlet.ShouldProcess('RDP', 'Desabilitar acesso remoto')) {
                Write-Info "[SIMULACAO] RDP seria desabilitado."
            } else {
                Set-RdpEnabled -Enabled $false
                Write-Ok "RDP desabilitado no registro."
                Write-Warn "Servico TermService mantido. Para parar: -Acao ConfigurarServico"
            }
        }

        'ConfigurarPorta' {
            Write-Section "Configurando porta RDP"
            if ($DryRun -or -not $PSCmdlet.ShouldProcess("Porta RDP $Porta e regra de firewall", 'Configurar porta de acesso remoto')) {
                Write-Info "[SIMULACAO] Porta seria alterada: $($status.Porta) -> $Porta"
            } else {
                Set-RdpPortInternal -NewPort $Porta
                Write-Ok "Porta alterada para $Porta."

                Add-RdpFirewallRule -RulePort $Porta
                Write-Ok "Regra de firewall criada para porta $Porta."

                Write-Warn "Reinicie o servico TermService ou o sistema para aplicar a nova porta."
            }
        }

        'AdicionarUsuario' {
            if (-not $Usuario) {
                Write-Fail "Parametro -Usuario obrigatorio para acao AdicionarUsuario."
                return
            }
            $rdpGroup = Get-RdpGroup
            if (-not $rdpGroup) {
                Write-Fail "Grupo Remote Desktop Users nao encontrado."
                return
            }
            Write-Section "Adicionando usuario ao grupo $($rdpGroup.Name)"
            if ($DryRun -or -not $PSCmdlet.ShouldProcess("$Usuario no grupo $($rdpGroup.Name)", 'Adicionar usuario de acesso remoto')) {
                Write-Info "[SIMULACAO] Usuario '$Usuario' seria adicionado ao grupo."
            } else {
                try {
                    Add-LocalGroupMember -Group $rdpGroup -Member $Usuario -ErrorAction Stop
                    Write-Ok "Usuario '$Usuario' adicionado ao grupo $($rdpGroup.Name)."
                } catch {
                    Write-Fail "Falha ao adicionar usuario: $($_.Exception.Message)"
                }
            }
        }

        'RemoverUsuario' {
            if (-not $Usuario) {
                Write-Fail "Parametro -Usuario obrigatorio para acao RemoverUsuario."
                return
            }
            $rdpGroup = Get-RdpGroup
            if (-not $rdpGroup) {
                Write-Fail "Grupo Remote Desktop Users nao encontrado."
                return
            }
            Write-Section "Removendo usuario do grupo $($rdpGroup.Name)"
            if ($DryRun -or -not $PSCmdlet.ShouldProcess("$Usuario do grupo $($rdpGroup.Name)", 'Remover usuario de acesso remoto')) {
                Write-Info "[SIMULACAO] Usuario '$Usuario' seria removido do grupo."
            } else {
                try {
                    Remove-LocalGroupMember -Group $rdpGroup -Member $Usuario -ErrorAction Stop
                    Write-Ok "Usuario '$Usuario' removido do grupo $($rdpGroup.Name)."
                } catch {
                    Write-Fail "Falha ao remover usuario: $($_.Exception.Message)"
                }
            }
        }

        'AbrirFirewall' {
            Write-Section "Abrindo porta $Porta no firewall"
            if ($DryRun -or -not $PSCmdlet.ShouldProcess("Regra de firewall para porta $Porta", 'Abrir acesso RDP')) {
                Write-Info "[SIMULACAO] Regra de firewall seria criada para porta $Porta."
            } else {
                Add-RdpFirewallRule -RulePort $Porta
                Write-Ok "Regra de firewall criada: WBA RDP Custom ($Porta)"
            }
        }

        'FecharFirewall' {
            Write-Section "Fechando porta $Porta no firewall"
            if ($DryRun -or -not $PSCmdlet.ShouldProcess("Regra de firewall para porta $Porta", 'Fechar acesso RDP')) {
                Write-Info "[SIMULACAO] Regra de firewall seria removida para porta $Porta."
            } else {
                Remove-RdpFirewallRule -RulePort $Porta
                Write-Ok "Regra de firewall removida: WBA RDP Custom ($Porta)"
            }
        }
    }

    Write-Host ""

    $jsonReport = Join-Path $ReportSession.Path 'acesso-remoto-status.json'
    $status | ConvertTo-Json -Depth 8 | Set-Content -Path $jsonReport -Encoding UTF8
    Write-Ok "Relatorio: $jsonReport"

    if ($GerarHtml) {
        $htmlPath = Join-Path $ReportSession.Path 'acesso-remoto.html'
        $rdpStatus = if ($status.RdpEnabled) { 'ATIVO' } else { 'INATIVO' }
        $rdpColor  = if ($status.RdpEnabled) { '#d4edda' } else { '#f8d7da' }
        $nlaStatus = if ($status.NlaEnabled) { 'Ativada' } else { 'Desativada' }
        $bodyHtml = @"
<h2>Status do RDP</h2>
<table border="1" cellpadding="6" cellspacing="0" style="border-collapse:collapse">
<tr><th>RDP</th><th>Porta</th><th>NLA</th><th>Servico</th><th>Firewall</th></tr>
<tr style='background-color:$rdpColor'><td>$rdpStatus</td><td>$($status.Porta)</td><td>$nlaStatus</td><td>$($status.ServicoStatus)</td><td>$(if ($status.FirewallRDP) { 'Ativo' } else { 'Sem regra' })</td></tr>
</table>

<h2>Usuarios RDP ($($status.UsuariosRDP.Count))</h2>
<ul>
$($status.UsuariosRDP | ForEach-Object { "<li>$_</li>" } | Out-String)
</ul>
"@
        $html = New-ToolkitHtmlReport -Title "Acesso Remoto (RDP)" `
            -Subtitle "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')" `
            -Icon "&#128421;" -Body $bodyHtml -FooterText "Gerado por WBA Windows Toolkit"
        [System.IO.File]::WriteAllText($htmlPath, $html, [System.Text.UTF8Encoding]::new($true))
        Write-Ok "HTML: $htmlPath"

        if ($AbrirRelatorio) { Start-Process $htmlPath }
    }

    Write-Host ""
    Write-Ok "Configuracao de acesso remoto concluida."

} catch {
    Write-Fail "Erro: $($_.Exception.Message)"
} finally {
    if ($transcriptActive) { Stop-Transcript }
}
