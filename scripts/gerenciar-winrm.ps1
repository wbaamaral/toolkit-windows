<#
.SYNOPSIS
    Libera, configura, desabilita e diagnostica o WinRM (PowerShell Remoting) no Windows.

.DESCRIPTION
    Gerencia o WinRM de forma parametrizada (BCK-079):

    - Diagnostico (padrao): servico, listeners, autenticacao do servico, regras de
      firewall, perfis de rede, LocalAccountTokenFilterPolicy e TrustedHosts. Roda sem
      Administrador, mostrando so o que e legivel.
    - Habilitar: servico automatico e iniciado, listener HTTPS (padrao) ou HTTP
      explicito, AllowUnencrypted e Basic desligados, regra de firewall propria restrita
      a perfis e redes de origem, e verificacao pos-etapa.
    - Desabilitar: remove o listener do transporte e a regra do toolkit; com HTTP,
      desativa tambem as regras do Windows para a porta 5985; -PararServico para o
      servico e volta o inicio para Manual.
    - TestarConexao: porta TCP e Test-WSMan contra a maquina local ou remota.

    Regras de seguranca (spec/modulos/networking/winrm/01-requisitos-gerenciar-winrm.md):
    HTTP nunca e alternativa silenciosa ao HTTPS; AllowUnencrypted e Basic nunca sao
    ligados; o firewall nunca e desligado; regras sao identificadas pelo Name estavel
    (ADR 0034); LocalAccountTokenFilterPolicy so muda com -AdminLocalRemoto.

.PARAMETER Acao
    Diagnostico (padrao), Habilitar, Desabilitar ou TestarConexao.

.PARAMETER Transporte
    HTTPS (padrao) ou HTTP. HTTP so quando escolhido explicitamente.

.PARAMETER Porta
    Porta TCP do listener. Padrao: 5986 (HTTPS) ou 5985 (HTTP).

.PARAMETER CertificadoThumbprint
    Thumbprint de um certificado ja instalado em LocalMachine\My para o listener HTTPS.

.PARAMETER GerarCertificadoAutoassinado
    Gera um certificado autoassinado 'WBA WinRM HTTPS' (ou reutiliza um ainda valido por
    30 dias ou mais) e exporta a parte publica (.cer) para o relatorio.

.PARAMETER ValidadeCertificadoAnos
    Validade do certificado gerado, em anos (1 a 10). Padrao: 2.

.PARAMETER NomeHost
    Nome usado no listener HTTPS e no certificado gerado. Padrao: nome do computador.

.PARAMETER PerfisFirewall
    Perfis da regra de firewall: Domain, Private, Public. Padrao: Domain, Private.

.PARAMETER EnderecosRemotos
    Redes de origem permitidas: Any, LocalSubnet, LocalSubnet4, LocalSubnet6, IP,
    IP/prefixo ou faixa inicio-fim. Padrao: LocalSubnet.

.PARAMETER AdminLocalRemoto
    Manter (padrao), Permitir (LocalAccountTokenFilterPolicy = 1, contas locais
    administradoras ganham token completo no acesso remoto) ou Revogar (remove o valor).

.PARAMETER PararServico
    Em Desabilitar: para o servico WinRM e volta o inicio para Manual.

.PARAMETER Computador
    Em TestarConexao: computador alvo. Padrao: localhost.

.PARAMETER DryRun
    Mostra o plano sem alterar nada.

.PARAMETER Path
    Diretorio raiz de relatorios.

.PARAMETER Help
    Mostra a ajuda resumida.

.EXAMPLE
    .\gerenciar-winrm.ps1

.EXAMPLE
    .\gerenciar-winrm.ps1 -Acao Habilitar -GerarCertificadoAutoassinado

.EXAMPLE
    .\gerenciar-winrm.ps1 -Acao Habilitar -CertificadoThumbprint 0123ABCD... -EnderecosRemotos 192.168.10.0/24

.EXAMPLE
    .\gerenciar-winrm.ps1 -Acao Habilitar -Transporte HTTP -PerfisFirewall Private -Confirm:$false

.EXAMPLE
    .\gerenciar-winrm.ps1 -Acao TestarConexao -Computador srv01 -Transporte HTTPS

.EXAMPLE
    .\gerenciar-winrm.ps1 -Acao Desabilitar -Transporte HTTP -PararServico

.NOTES
    Projeto: wba-windows-toolkit
    Autor: wbaamaral
    Rastreio: BCK-079
#>
#Requires -Version 5.1

[CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'High')]
param(
    [ValidateSet('Diagnostico', 'Habilitar', 'Desabilitar', 'TestarConexao')]
    [string]$Acao = 'Diagnostico',

    [ValidateSet('HTTPS', 'HTTP')]
    [string]$Transporte = 'HTTPS',

    [ValidateRange(1, 65535)]
    [int]$Porta,

    [ValidatePattern('^[0-9A-Fa-f\s]{40,}$')]
    [string]$CertificadoThumbprint,

    [switch]$GerarCertificadoAutoassinado,

    [ValidateRange(1, 10)]
    [int]$ValidadeCertificadoAnos = 2,

    [ValidateNotNullOrEmpty()]
    [string]$NomeHost = $env:COMPUTERNAME,

    # Sem ValidateSet: 'powershell.exe -File' entrega 'Private,Public' como um texto so. A lista e
    # separada por virgula e validada no proprio script, antes de qualquer alteracao.
    [ValidateNotNullOrEmpty()]
    [string[]]$PerfisFirewall = @('Domain', 'Private'),

    [ValidateNotNullOrEmpty()]
    [string[]]$EnderecosRemotos = @('LocalSubnet'),

    [ValidateSet('Manter', 'Permitir', 'Revogar')]
    [string]$AdminLocalRemoto = 'Manter',

    [switch]$PararServico,

    [ValidateNotNullOrEmpty()]
    [string]$Computador = 'localhost',

    [switch]$DryRun,

    [Alias('DiretorioSaida')]
    [string]$Path,

    [switch]$Help
)

function Show-Help {
    [CmdletBinding()]
    param()
    $scriptName = $MyInvocation.ScriptName | Split-Path -Leaf
    Write-Host ""
    Write-Host "Gerenciamento do WinRM (PowerShell Remoting)" -ForegroundColor Cyan
    Write-Host ""
    Write-Host "Uso:  .\$scriptName [opcoes]"
    Write-Host ""
    Write-Host "  -Acao <valor>                    Diagnostico (padrao), Habilitar, Desabilitar, TestarConexao."
    Write-Host "  -Transporte <HTTPS|HTTP>         Padrao HTTPS. HTTP so quando escolhido explicitamente."
    Write-Host "  -Porta <n>                       Padrao 5986 (HTTPS) ou 5985 (HTTP)."
    Write-Host "  -CertificadoThumbprint <hash>    Certificado ja instalado em LocalMachine\My."
    Write-Host "  -GerarCertificadoAutoassinado    Gera ou reutiliza o certificado 'WBA WinRM HTTPS'."
    Write-Host "  -ValidadeCertificadoAnos <n>     Validade do certificado gerado (1 a 10). Padrao 2."
    Write-Host "  -NomeHost '<nome>'               Nome do listener HTTPS. Padrao: nome do computador."
    Write-Host "  -PerfisFirewall <lista>          Domain, Private, Public. Padrao: Domain, Private."
    Write-Host "  -EnderecosRemotos <lista>        Any, LocalSubnet, IP, IP/prefixo ou inicio-fim. Padrao: LocalSubnet."
    Write-Host "  -AdminLocalRemoto <valor>        Manter (padrao), Permitir ou Revogar LocalAccountTokenFilterPolicy."
    Write-Host "  -PararServico                    Em Desabilitar: para o servico e volta o inicio para Manual."
    Write-Host "  -Computador '<nome>'             Em TestarConexao: alvo. Padrao: localhost."
    Write-Host "  -DryRun                          Mostra o plano sem alterar nada (tambem -WhatIf)."
    Write-Host "  -DiretorioSaida '<dir>'          Diretorio raiz de relatorios."
    Write-Host "  -Help                            Esta ajuda."
    Write-Host ""
    Write-Host "Habilitar sempre deixa AllowUnencrypted e Basic desligados no servico."
    Write-Host "Para automacao sem prompt, acrescente -Confirm:`$false."
    Write-Host ""
    Write-Host "Exemplos:"
    Write-Host "  .\$scriptName"
    Write-Host "  .\$scriptName -Acao Habilitar -GerarCertificadoAutoassinado"
    Write-Host "  .\$scriptName -Acao Habilitar -CertificadoThumbprint <hash> -EnderecosRemotos 192.168.10.0/24"
    Write-Host "  .\$scriptName -Acao Habilitar -Transporte HTTP -PerfisFirewall Private"
    Write-Host "  .\$scriptName -Acao TestarConexao -Computador srv01"
    Write-Host "  .\$scriptName -Acao Desabilitar -Transporte HTTP -PararServico"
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

$ScriptName  = $MyInvocation.MyCommand.Name
$ScriptDir   = $PSScriptRoot
$ToolkitRoot = Split-Path -Parent $ScriptDir

# === Dependencias: dot-source direto (nao depende de Import-Module) ===
$coreModuleRoot = Join-Path $ToolkitRoot 'modules/WbaToolkit.Core'

if (-not (Test-Path -LiteralPath $coreModuleRoot)) {
    Write-Host "[FALHA] Modulo nao encontrado: $coreModuleRoot" -ForegroundColor Red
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
    exit 1
}

# ---------------------------------------------------------------------------
# Funcoes internas
# ---------------------------------------------------------------------------

function Invoke-WinRmOptionalQuery {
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

function Get-WinRmDefaultPort {
    [CmdletBinding()]
    [OutputType([int])]
    param([Parameter(Mandatory = $true)][ValidateSet('HTTPS', 'HTTP')][string]$Transport)

    if ($Transport -eq 'HTTPS') { return 5986 }
    return 5985
}

function ConvertTo-WinRmList {
    <#
    .SYNOPSIS
        Separa itens por virgula, apara espacos, descarta vazios e, se houver valores canonicos,
        devolve a grafia canonica (ex.: 'private' -> 'Private'); itens desconhecidos seguem como vieram.
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param([AllowEmptyCollection()][string[]]$Value, [string[]]$Canonical = @())

    $itens = foreach ($v in @($Value)) {
        foreach ($parte in ([string]$v -split ',')) {
            $t = $parte.Trim()
            if (-not $t) { continue }
            $c = @($Canonical | Where-Object { $_ -ieq $t }) | Select-Object -First 1
            if ($c) { $c } else { $t }
        }
    }
    return [string[]]@($itens | Select-Object -Unique)
}

function Get-WinRmFirewallRuleName {
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory = $true)][ValidateSet('HTTPS', 'HTTP')][string]$Transport)

    # Mesmo Name usado pela etapa remoteaccess.winrm do provisionamento.
    return "WBA-WinRM-$Transport-In"
}

function Test-WinRmRemoteAddress {
    <#
    .SYNOPSIS
        Valida um item de -EnderecosRemotos no formato aceito pelo New-NetFirewallRule.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([AllowEmptyString()][string]$Address)

    $value = ([string]$Address).Trim()
    if ([string]::IsNullOrWhiteSpace($value)) { return $false }
    if ($value -in @('Any', 'LocalSubnet', 'LocalSubnet4', 'LocalSubnet6')) { return $true }

    $ip = $null
    if ($value -match '^([^/]+)/(\d{1,3})$') {
        if (-not [System.Net.IPAddress]::TryParse($Matches[1], [ref]$ip)) { return $false }
        $max = if ($ip.AddressFamily -eq [System.Net.Sockets.AddressFamily]::InterNetworkV6) { 128 } else { 32 }
        return ([int]$Matches[2] -le $max)
    }

    if ($value -match '^([^-]+)-([^-]+)$') {
        $inicio = $null; $fim = $null
        if (-not [System.Net.IPAddress]::TryParse($Matches[1], [ref]$inicio)) { return $false }
        if (-not [System.Net.IPAddress]::TryParse($Matches[2], [ref]$fim)) { return $false }
        return ($inicio.AddressFamily -eq $fim.AddressFamily)
    }

    # TryParse aceita '10' como 0.0.0.10; exigir a forma completa evita regra com alvo inesperado.
    if ($value -notmatch '^[0-9]{1,3}(\.[0-9]{1,3}){3}$' -and $value -notmatch ':') { return $false }
    return [System.Net.IPAddress]::TryParse($value, [ref]$ip)
}

function Get-WinRmCertificateName {
    [CmdletBinding()]
    [OutputType([string[]])]
    param([Parameter(Mandatory = $true)][object]$Certificate)

    $names = [System.Collections.Generic.List[string]]::new()
    if ($Certificate.PSObject.Properties['DnsNameList']) {
        foreach ($entry in @($Certificate.DnsNameList)) {
            if ($null -eq $entry) { continue }
            $text = if ($entry.PSObject.Properties['Unicode']) { [string]$entry.Unicode } else { [string]$entry }
            if ($text) { $names.Add($text) }
        }
    }
    if ([string]$Certificate.Subject -match '(?:^|,\s*)CN=([^,]+)') { $names.Add($Matches[1].Trim()) }
    return [string[]]@($names | Select-Object -Unique)
}

function Test-WinRmCertificateSuitability {
    <#
    .SYNOPSIS
        Diz se um certificado serve para o listener HTTPS do WinRM e, se nao, por que.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory = $true)][object]$Certificate,
        [Parameter(Mandatory = $true)][string]$HostName,
        [datetime]$Now = (Get-Date)
    )

    $motivos = [System.Collections.Generic.List[string]]::new()

    if (-not $Certificate.HasPrivateKey) { $motivos.Add('sem chave privada') }
    if ($Now -lt $Certificate.NotBefore) { $motivos.Add("ainda nao vale (inicio em $($Certificate.NotBefore))") }
    if ($Now -gt $Certificate.NotAfter) { $motivos.Add("expirado em $($Certificate.NotAfter)") }

    $ekus = @()
    if ($Certificate.PSObject.Properties['EnhancedKeyUsageList']) {
        $ekus = @($Certificate.EnhancedKeyUsageList | Where-Object { $_ } | ForEach-Object {
                if ($_.PSObject.Properties['ObjectId']) { [string]$_.ObjectId } else { [string]$_ } })
    }
    if ($ekus.Count -gt 0 -and $ekus -notcontains '1.3.6.1.5.5.7.3.1') {
        $motivos.Add('sem o uso de autenticacao de servidor (EKU 1.3.6.1.5.5.7.3.1)')
    }

    $nomes = @(Get-WinRmCertificateName -Certificate $Certificate)
    $nomeConfere = $false
    foreach ($nome in $nomes) {
        if ($nome -ieq $HostName) { $nomeConfere = $true; break }
        if ($nome -like '`*.*' -and $HostName -like '*.*') {
            # Curinga cobre exatamente um rotulo: *.corp.local vale para srv01.corp.local, nao para a.b.corp.local.
            $sufixo = $nome.Substring(1)
            if ($HostName.Length -gt $sufixo.Length -and $HostName.EndsWith($sufixo, [System.StringComparison]::OrdinalIgnoreCase)) {
                $prefixo = $HostName.Substring(0, $HostName.Length - $sufixo.Length)
                if ($prefixo -notmatch '\.') { $nomeConfere = $true; break }
            }
        }
    }
    if (-not $nomeConfere) { $motivos.Add("o nome '$HostName' nao esta no certificado ($($nomes -join ', '))") }

    [pscustomobject]@{
        Adequado = ($motivos.Count -eq 0)
        Motivos  = [string[]]$motivos.ToArray()
        Nomes    = [string[]]$nomes
    }
}

function Get-WinRmListenerList {
    [CmdletBinding()]
    [OutputType([object[]])]
    param()
    return @(Get-WSManInstance -ResourceURI 'winrm/config/Listener' -Enumerate -ErrorAction Stop)
}

function Get-WinRmState {
    [CmdletBinding()]
    param([bool]$IsAdmin)

    $svc = Invoke-WinRmOptionalQuery -Description 'servico WinRM' -Operation { Get-Service -Name 'WinRM' -ErrorAction Stop }
    $svcRunning = $svc -and $svc.Status.ToString() -eq 'Running'

    $listeners = $null
    $servico = $null
    $trustedHosts = $null
    $indisponivel = [System.Collections.Generic.List[string]]::new()

    if ($IsAdmin -and $svcRunning) {
        $listeners = Invoke-WinRmOptionalQuery -Description 'listeners WinRM' -DefaultValue $null -Operation {
            @(Get-WinRmListenerList | ForEach-Object {
                    [pscustomobject]@{
                        Address               = [string]$_.Address
                        Transport             = [string]$_.Transport
                        Port                  = [string]$_.Port
                        Hostname              = [string]$_.Hostname
                        Enabled               = [string]$_.Enabled
                        CertificateThumbprint = [string]$_.CertificateThumbprint
                    }
                })
        }
        $servico = Invoke-WinRmOptionalQuery -Description 'configuracao do servico WinRM' -Operation {
            $cfg = Get-WSManInstance -ResourceURI 'winrm/config/Service' -ErrorAction Stop
            [pscustomobject]@{
                AllowUnencrypted = [string]$cfg.AllowUnencrypted
                Basic            = [string]$cfg.Auth.Basic
                Kerberos         = [string]$cfg.Auth.Kerberos
                Negotiate        = [string]$cfg.Auth.Negotiate
                Certificate      = [string]$cfg.Auth.Certificate
                CredSSP          = [string]$cfg.Auth.CredSSP
            }
        }
        $trustedHosts = Invoke-WinRmOptionalQuery -Description 'TrustedHosts do cliente WinRM' -Operation {
            [string](Get-Item -LiteralPath 'WSMan:\localhost\Client\TrustedHosts' -ErrorAction Stop).Value
        }
        if ($null -eq $listeners) { $indisponivel.Add('listeners') }
        if ($null -eq $servico) { $indisponivel.Add('configuracao do servico') }
    }
    elseif (-not $IsAdmin) {
        $indisponivel.Add('listeners, autenticacao e TrustedHosts exigem Administrador')
    }
    else {
        $indisponivel.Add('listeners e autenticacao exigem o servico WinRM em execucao')
    }

    $regras = @(Invoke-WinRmOptionalQuery -Description 'regras de firewall WinRM' -DefaultValue @() -Operation {
            # Name estavel (ADR 0034): regras do toolkit e regras de WinRM do proprio Windows.
            Get-NetFirewallRule -Name 'WBA-WinRM-*', 'WINRM-HTTP-*' -ErrorAction Stop
        } | ForEach-Object {
            $regra = $_
            $porta = Invoke-WinRmOptionalQuery -Description "porta da regra $($regra.Name)" -Operation {
                ($regra | Get-NetFirewallPortFilter -ErrorAction Stop).LocalPort -join ','
            }
            $origem = Invoke-WinRmOptionalQuery -Description "origem da regra $($regra.Name)" -Operation {
                ($regra | Get-NetFirewallAddressFilter -ErrorAction Stop).RemoteAddress -join ','
            }
            [pscustomobject]@{
                Name          = [string]$regra.Name
                Enabled       = [string]$regra.Enabled
                Profile       = [string]$regra.Profile
                Direction     = [string]$regra.Direction
                Action        = [string]$regra.Action
                LocalPort     = [string]$porta
                RemoteAddress = [string]$origem
            }
        })

    $perfisRede = @(Invoke-WinRmOptionalQuery -Description 'perfis de rede' -DefaultValue @() -Operation {
            Get-NetConnectionProfile -ErrorAction Stop
        } | ForEach-Object {
            [pscustomobject]@{ Interface = [string]$_.InterfaceAlias; Categoria = [string]$_.NetworkCategory }
        })

    $tokenFilter = Invoke-WinRmOptionalQuery -Description 'LocalAccountTokenFilterPolicy' -Operation {
        (Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System' -Name 'LocalAccountTokenFilterPolicy' -ErrorAction Stop).LocalAccountTokenFilterPolicy
    }

    [pscustomobject]@{
        Servico                       = $(if ($svc) { $svc.Status.ToString() } else { 'Ausente' })
        ServicoInicio                 = $(if ($svc) { $svc.StartType.ToString() } else { 'N/A' })
        Listeners                     = $listeners
        Autenticacao                  = $servico
        RegrasFirewall                = $regras
        PerfisRede                    = $perfisRede
        LocalAccountTokenFilterPolicy = $tokenFilter
        TrustedHosts                  = $trustedHosts
        Indisponivel                  = [string[]]$indisponivel.ToArray()
    }
}

function Find-WinRmToolkitCertificate {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][string]$HostName, [int]$MinimumDays = 30)

    $limite = (Get-Date).AddDays($MinimumDays)
    $candidatos = @(Invoke-WinRmOptionalQuery -Description 'certificados WBA WinRM' -DefaultValue @() -Operation {
            Get-ChildItem -LiteralPath 'Cert:\LocalMachine\My' -ErrorAction Stop | Where-Object { $_.FriendlyName -eq 'WBA WinRM HTTPS' }
        })
    return ($candidatos |
            Where-Object { $_.NotAfter -gt $limite -and (Test-WinRmCertificateSuitability -Certificate $_ -HostName $HostName).Adequado } |
            Sort-Object NotAfter -Descending | Select-Object -First 1)
}

function Test-WinRmTcpPort {
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory = $true)][string]$ComputerName, [Parameter(Mandatory = $true)][int]$Port, [int]$TimeoutMs = 3000)

    $client = [System.Net.Sockets.TcpClient]::new()
    try {
        $tarefa = $client.ConnectAsync($ComputerName, $Port)
        if (-not $tarefa.Wait($TimeoutMs)) { return $false }
        return $client.Connected
    }
    catch {
        Write-Verbose "Porta $Port de $ComputerName sem resposta: $($_.Exception.Message)"
        return $false
    }
    finally { $client.Dispose() }
}

function Invoke-WinRmPlan {
    <#
    .SYNOPSIS
        Executa os passos em ordem; o primeiro passo com falha interrompe os seguintes.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][object[]]$Steps)

    $resultados = [System.Collections.Generic.List[object]]::new()
    $interrompido = $false
    foreach ($passo in $Steps) {
        if ($interrompido) {
            $resultados.Add([pscustomobject]@{ Passo = $passo.Passo; Sucesso = $false; Detalhe = 'NaoExecutado (passo anterior sem sucesso)' })
            continue
        }
        try {
            $detalhe = (@(& $passo.Acao) | ForEach-Object { [string]$_ }) -join ' '
            $resultados.Add([pscustomobject]@{ Passo = $passo.Passo; Sucesso = $true; Detalhe = $detalhe })
        }
        catch {
            $resultados.Add([pscustomobject]@{ Passo = $passo.Passo; Sucesso = $false; Detalhe = $_.Exception.Message })
            $interrompido = $true
        }
    }
    return $resultados.ToArray()
}

function Write-WinRmStep {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][object[]]$Results)

    foreach ($r in $Results) {
        $texto = "{0}: {1}" -f $r.Passo, $r.Detalhe
        if ($r.Sucesso) { Write-Ok $texto }
        elseif ($r.Detalhe -like 'NaoExecutado*') { Write-Warn $texto }
        else { Write-Fail $texto }
    }
}

# ---------------------------------------------------------------------------
# Elevacao e validacoes
# ---------------------------------------------------------------------------

$isAdmin = Test-IsAdministrator
# A elevacao depende de Test-IsAdministrator/New-ToolkitElevationCommand (Core),
# portanto so pode ocorrer depois do dot-source acima (ADR 0025/0032).
if ($Acao -in @('Habilitar', 'Desabilitar') -and -not $isAdmin) {
    Write-Warn "A acao '$Acao' exige privilegios administrativos. Solicitando elevacao..."
    $command = New-ToolkitElevationCommand -ScriptPath $PSCommandPath -BoundParameters $PSBoundParameters
    Start-Process powershell.exe -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-Command', $command) -Verb RunAs
    exit 0
}

if (-not $PSBoundParameters.ContainsKey('Porta')) { $Porta = Get-WinRmDefaultPort -Transport $Transporte }
$PerfisFirewall   = ConvertTo-WinRmList -Value $PerfisFirewall -Canonical @('Domain', 'Private', 'Public')
$EnderecosRemotos = ConvertTo-WinRmList -Value $EnderecosRemotos -Canonical @('Any', 'LocalSubnet', 'LocalSubnet4', 'LocalSubnet6')

# WBA-DOCS: Category=Networking; Manual=Gerenciamento do WinRM (PowerShell Remoting)

$ReportSession = Initialize-ToolkitReportSession -ReportsRoot $Path -ModuleName 'winrm'
$logFile = Join-Path $ReportSession.LogsPath "$($ScriptName -replace '\.ps1$','').log"
$transcriptActive = $false
try {
    Start-Transcript -Path $logFile -ErrorAction Stop | Out-Null
    $transcriptActive = $true
}
catch {
    Write-Warning "Nao foi possivel iniciar o log de transcricao: $($_.Exception.Message)"
}

$script:exitCode = 0
$passos = @()

# ---------------------------------------------------------------------------
# Execucao principal
# ---------------------------------------------------------------------------

try {
    Write-Title "Gerenciamento do WinRM"

    if ($DryRun) {
        Write-Warn "MODO DRYRUN: Nenhuma alteracao sera aplicada."
        Write-Host ""
    }

    switch ($Acao) {
        'Diagnostico' {
            $estado = Get-WinRmState -IsAdmin $isAdmin

            Write-Section "Servico"
            $svcColor = switch ($estado.Servico) { 'Running' { 'Green' } 'Stopped' { 'Yellow' } default { 'Red' } }
            Write-Host "  WinRM:           $($estado.Servico) ($($estado.ServicoInicio))" -ForegroundColor $svcColor

            Write-Section "Listeners"
            if ($null -eq $estado.Listeners) {
                Write-Info "Listeners indisponiveis: $($estado.Indisponivel -join '; ')."
            }
            elseif (@($estado.Listeners).Count -eq 0) {
                Write-Info "Nenhum listener configurado."
            }
            else {
                foreach ($l in $estado.Listeners) {
                    $cor = if ($l.Transport -eq 'HTTPS') { 'Green' } else { 'Yellow' }
                    Write-Host ("  {0,-5} {1}:{2}  host={3} cert={4}" -f $l.Transport, $l.Address, $l.Port, $l.Hostname, $l.CertificateThumbprint) -ForegroundColor $cor
                    if ($l.Transport -eq 'HTTPS' -and $l.CertificateThumbprint) {
                        $certL = Invoke-WinRmOptionalQuery -Description 'certificado do listener' -Operation {
                            Get-Item -LiteralPath "Cert:\LocalMachine\My\$($l.CertificateThumbprint)" -ErrorAction Stop
                        }
                        if (-not $certL) {
                            Write-Warn "Certificado $($l.CertificateThumbprint) do listener ausente em LocalMachine\My."
                        }
                        else {
                            $avaliacao = Test-WinRmCertificateSuitability -Certificate $certL -HostName ([string]$l.Hostname)
                            if ($avaliacao.Adequado) { Write-Info "Certificado valido ate $($certL.NotAfter)." }
                            else { Write-Warn "Certificado do listener inadequado: $($avaliacao.Motivos -join '; ')." }
                        }
                    }
                }
            }

            Write-Section "Autenticacao do servico"
            if ($estado.Autenticacao) {
                $a = $estado.Autenticacao
                Write-Host "  Kerberos=$($a.Kerberos) Negotiate=$($a.Negotiate) Certificate=$($a.Certificate) CredSSP=$($a.CredSSP)"
                if ($a.AllowUnencrypted -eq 'true') { Write-Warn "AllowUnencrypted esta ligado: trafego sem criptografia aceito. Use -Acao Habilitar para desligar." }
                if ($a.Basic -eq 'true') { Write-Warn "Autenticacao Basic esta ligada no servico. Use -Acao Habilitar para desligar." }
                if ($a.AllowUnencrypted -ne 'true' -and $a.Basic -ne 'true') { Write-Ok "AllowUnencrypted e Basic desligados." }
            }
            else {
                Write-Info "Autenticacao indisponivel: $($estado.Indisponivel -join '; ')."
            }

            Write-Section "Firewall"
            if ($estado.RegrasFirewall.Count -eq 0) {
                Write-Info "Nenhuma regra de WinRM (WBA-WinRM-* ou WINRM-HTTP-*)."
            }
            foreach ($r in $estado.RegrasFirewall) {
                $cor = if ($r.Enabled -eq 'True') { 'Green' } else { 'DarkGray' }
                Write-Host ("  {0,-34} ativa={1,-5} perfil={2} porta={3} origem={4}" -f $r.Name, $r.Enabled, $r.Profile, $r.LocalPort, $r.RemoteAddress) -ForegroundColor $cor
            }

            Write-Section "Rede"
            foreach ($p in $estado.PerfisRede) {
                Write-Host "  $($p.Interface): $($p.Categoria)"
                if ($p.Categoria -eq 'Public') { Write-Warn "Interface '$($p.Interface)' em rede Publica: regras so de Domain/Private nao valem nela." }
            }

            Write-Section "Contas locais e cliente"
            if ([string]$estado.LocalAccountTokenFilterPolicy -eq '1') {
                Write-Warn "LocalAccountTokenFilterPolicy = 1: contas locais administradoras recebem token completo no acesso remoto."
            }
            else {
                Write-Info "LocalAccountTokenFilterPolicy: $(if ($null -eq $estado.LocalAccountTokenFilterPolicy) { 'ausente (padrao do Windows)' } else { $estado.LocalAccountTokenFilterPolicy })."
            }
            if ($null -ne $estado.TrustedHosts) {
                Write-Info "TrustedHosts (cliente): $(if ($estado.TrustedHosts) { $estado.TrustedHosts } else { 'vazio' })."
            }

            Write-Host ""
            $httpsAtivo = @($estado.Listeners | Where-Object { $_ -and $_.Transport -eq 'HTTPS' }).Count -gt 0
            if ($estado.Servico -eq 'Running' -and $httpsAtivo) { Write-Ok "WinRM em execucao com listener HTTPS." }
            elseif ($estado.Servico -eq 'Running') { Write-Info "WinRM em execucao. Use -Acao Habilitar para configurar o listener HTTPS." }
            else { Write-Info "WinRM parado. Use -Acao Habilitar para liberar." }
        }

        'Habilitar' {
            Write-Section "Plano: habilitar WinRM $Transporte na porta $Porta"

            $perfisInvalidos = @($PerfisFirewall | Where-Object { $_ -notin @('Domain', 'Private', 'Public') })
            if ($perfisInvalidos.Count -gt 0 -or $PerfisFirewall.Count -eq 0) {
                Write-Fail "Perfil de firewall invalido: '$($perfisInvalidos -join ', ')'. Use Domain, Private e/ou Public."; $script:exitCode = 1
                return
            }
            $enderecosInvalidos = @($EnderecosRemotos | Where-Object { -not (Test-WinRmRemoteAddress -Address $_) })
            if ($enderecosInvalidos.Count -gt 0 -or $EnderecosRemotos.Count -eq 0) {
                Write-Fail "Endereco remoto invalido: '$($enderecosInvalidos -join ', ')'. Use Any, LocalSubnet, IP, IP/prefixo ou inicio-fim."; $script:exitCode = 1
                return
            }

            $thumbprint = $null
            $gerarCertificado = $false
            if ($Transporte -eq 'HTTPS') {
                if ($CertificadoThumbprint -and $GerarCertificadoAutoassinado) {
                    Write-Fail "Use -CertificadoThumbprint ou -GerarCertificadoAutoassinado, nao os dois."; $script:exitCode = 1
                    return
                }
                if ($CertificadoThumbprint) {
                    $thumbprint = ($CertificadoThumbprint -replace '\s', '').ToUpperInvariant()
                    $cert = Invoke-WinRmOptionalQuery -Description 'certificado informado' -Operation {
                        Get-Item -LiteralPath "Cert:\LocalMachine\My\$thumbprint" -ErrorAction Stop
                    }
                    if (-not $cert) {
                        Write-Fail "Certificado $thumbprint ausente em LocalMachine\My."; $script:exitCode = 1
                        return
                    }
                    $avaliacao = Test-WinRmCertificateSuitability -Certificate $cert -HostName $NomeHost
                    if (-not $avaliacao.Adequado) {
                        Write-Fail "Certificado $thumbprint inadequado para '$NomeHost': $($avaliacao.Motivos -join '; ')."; $script:exitCode = 1
                        return
                    }
                    Write-Info "Certificado: $thumbprint (valido ate $($cert.NotAfter))."
                }
                elseif ($GerarCertificadoAutoassinado) {
                    $existente = Find-WinRmToolkitCertificate -HostName $NomeHost
                    if ($existente) {
                        $thumbprint = $existente.Thumbprint
                        Write-Info "Certificado: reutiliza $thumbprint 'WBA WinRM HTTPS' (valido ate $($existente.NotAfter))."
                    }
                    else {
                        $gerarCertificado = $true
                        Write-Info "Certificado: gera autoassinado para '$NomeHost' valido por $ValidadeCertificadoAnos ano(s)."
                    }
                }
                else {
                    $candidatos = @(Invoke-WinRmOptionalQuery -Description 'certificados de LocalMachine\My' -DefaultValue @() -Operation {
                            Get-ChildItem -LiteralPath 'Cert:\LocalMachine\My' -ErrorAction Stop
                        } | Where-Object { (Test-WinRmCertificateSuitability -Certificate $_ -HostName $NomeHost).Adequado })
                    Write-Fail "HTTPS exige -CertificadoThumbprint ou -GerarCertificadoAutoassinado."; $script:exitCode = 1
                    foreach ($c in $candidatos) { Write-Info "Candidato: $($c.Thumbprint) $($c.Subject) (ate $($c.NotAfter))" }
                    return
                }
            }
            else {
                Write-Warn "Transporte HTTP escolhido: as mensagens ficam cifradas so pela autenticacao Kerberos/Negotiate. Em grupo de trabalho, prefira HTTPS."
                if ($CertificadoThumbprint -or $GerarCertificadoAutoassinado) { Write-Warn "Parametros de certificado sao ignorados com -Transporte HTTP." }
            }

            if ($PerfisFirewall -contains 'Public') { Write-Warn "A regra incluira o perfil Public." }
            if ($EnderecosRemotos -contains 'Any') { Write-Warn "Origem 'Any': qualquer rede alcancavel podera tentar autenticar no WinRM." }

            $regraNome = Get-WinRmFirewallRuleName -Transport $Transporte
            Write-Info "Servico WinRM: inicio Automatico e em execucao."
            Write-Info "Listener ${Transporte}: endereco *, porta $Porta$(if ($Transporte -eq 'HTTPS') { ", host $NomeHost" })."
            Write-Info "Servico: AllowUnencrypted = false, Basic = false."
            Write-Info "Firewall: regra $regraNome, TCP $Porta, perfis $($PerfisFirewall -join ','), origem $($EnderecosRemotos -join ',')."
            if ($AdminLocalRemoto -ne 'Manter') { Write-Info "LocalAccountTokenFilterPolicy: $AdminLocalRemoto." }

            if ($DryRun -or -not $PSCmdlet.ShouldProcess("WinRM $Transporte porta $Porta e regra $regraNome", 'Habilitar acesso WinRM')) {
                Write-Info "[SIMULACAO] Plano acima nao aplicado."
                return
            }

            $script:certThumbprint = $thumbprint
            $steps = [System.Collections.Generic.List[object]]::new()
            $steps.Add([pscustomobject]@{ Passo = 'Servico'; Acao = {
                        Set-Service -Name 'WinRM' -StartupType Automatic -ErrorAction Stop
                        Start-Service -Name 'WinRM' -ErrorAction Stop
                        'WinRM automatico e em execucao.'
                    } })
            if ($gerarCertificado) {
                $steps.Add([pscustomobject]@{ Passo = 'Certificado'; Acao = {
                            $dns = @($NomeHost, $env:COMPUTERNAME) | Select-Object -Unique
                            $novo = New-SelfSignedCertificate -DnsName $dns -CertStoreLocation 'Cert:\LocalMachine\My' `
                                -FriendlyName 'WBA WinRM HTTPS' -KeyAlgorithm RSA -KeyLength 2048 -KeyExportPolicy NonExportable `
                                -NotAfter (Get-Date).AddYears($ValidadeCertificadoAnos) -ErrorAction Stop
                            $script:certThumbprint = $novo.Thumbprint
                            $cer = Join-Path $ReportSession.Path "winrm-$($env:COMPUTERNAME).cer"
                            Export-Certificate -Cert $novo -FilePath $cer -Type CERT -ErrorAction Stop | Out-Null
                            "Gerado $($novo.Thumbprint) ate $($novo.NotAfter); parte publica em $cer."
                        } })
            }
            $steps.Add([pscustomobject]@{ Passo = 'Listener'; Acao = {
                        $seletor = @{ Address = '*'; Transport = $Transporte }
                        $atual = @(Get-WinRmListenerList | Where-Object { $_.Transport -eq $Transporte -and $_.Address -eq '*' }) | Select-Object -First 1
                        $conforme = $atual -and [string]$atual.Port -eq [string]$Porta -and (
                            $Transporte -eq 'HTTP' -or ([string]$atual.CertificateThumbprint -ieq $script:certThumbprint -and [string]$atual.Hostname -ieq $NomeHost))
                        if ($conforme) { return "Listener $Transporte ja conforme na porta $Porta." }
                        if ($atual) { Remove-WSManInstance -ResourceURI 'winrm/config/Listener' -SelectorSet $seletor -ErrorAction Stop }
                        $valores = @{ Port = [string]$Porta }
                        if ($Transporte -eq 'HTTPS') {
                            $valores.Hostname = $NomeHost
                            $valores.CertificateThumbprint = $script:certThumbprint
                        }
                        New-WSManInstance -ResourceURI 'winrm/config/Listener' -SelectorSet $seletor -ValueSet $valores -ErrorAction Stop | Out-Null
                        "Listener $Transporte $(if ($atual) { 'recriado' } else { 'criado' }) na porta $Porta."
                    } })
            $steps.Add([pscustomobject]@{ Passo = 'Endurecimento'; Acao = {
                        # Le antes e so grava o que estiver ligado: com rede Publica ativa, o provedor de
                        # configuracao recusa qualquer escrita em winrm/config/Service (falha 2150859113),
                        # mesmo regravando o valor atual.
                        $cfg = Get-WSManInstance -ResourceURI 'winrm/config/Service' -ErrorAction Stop
                        $feito = [System.Collections.Generic.List[string]]::new()
                        if ([string]$cfg.Auth.Basic -ne 'false') {
                            Set-WSManInstance -ResourceURI 'winrm/config/Service/Auth' -ValueSet @{ Basic = 'false' } -ErrorAction Stop | Out-Null
                            $feito.Add('Basic desligado.')
                        }
                        if ([string]$cfg.AllowUnencrypted -ne 'false') {
                            try {
                                Set-WSManInstance -ResourceURI 'winrm/config/Service' -ValueSet @{ AllowUnencrypted = 'false' } -ErrorAction Stop | Out-Null
                            }
                            catch {
                                if ($_.Exception.Message -match '2150859113') {
                                    throw 'AllowUnencrypted esta ligado e o WinRM recusa alterar a configuracao do servico com rede Publica ativa. Mude a rede para Privada ou Dominio (Set-NetConnectionProfile) e rode de novo.'
                                }
                                throw
                            }
                            $feito.Add('AllowUnencrypted desligado.')
                        }
                        if ($feito.Count -eq 0) { return 'AllowUnencrypted e Basic ja desligados.' }
                        $feito -join ' '
                    } })
            $steps.Add([pscustomobject]@{ Passo = 'Firewall'; Acao = {
                        $existente = Invoke-WinRmOptionalQuery -Description "regra $regraNome" -Operation { Get-NetFirewallRule -Name $regraNome -ErrorAction Stop }
                        if ($existente) { Remove-NetFirewallRule -Name $regraNome -ErrorAction Stop }
                        New-NetFirewallRule -Name $regraNome -DisplayName "WBA WinRM $Transporte ($Porta)" `
                            -Description 'Regra do WBA Windows Toolkit (gerenciar-winrm.ps1, BCK-079)' `
                            -Direction Inbound -Protocol TCP -LocalPort $Porta -RemoteAddress $EnderecosRemotos `
                            -Profile $PerfisFirewall -Action Allow -Enabled True -ErrorAction Stop | Out-Null
                        "Regra $regraNome $(if ($existente) { 'recriada' } else { 'criada' })."
                    } })
            if ($AdminLocalRemoto -ne 'Manter') {
                $steps.Add([pscustomobject]@{ Passo = 'AdminLocalRemoto'; Acao = {
                            $chave = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System'
                            if ($AdminLocalRemoto -eq 'Permitir') {
                                New-ItemProperty -LiteralPath $chave -Name 'LocalAccountTokenFilterPolicy' -PropertyType DWord -Value 1 -Force -ErrorAction Stop | Out-Null
                                return 'LocalAccountTokenFilterPolicy = 1.'
                            }
                            $atualValor = Invoke-WinRmOptionalQuery -Description 'LocalAccountTokenFilterPolicy' -Operation {
                                Get-ItemProperty -LiteralPath $chave -Name 'LocalAccountTokenFilterPolicy' -ErrorAction Stop
                            }
                            if ($atualValor) { Remove-ItemProperty -LiteralPath $chave -Name 'LocalAccountTokenFilterPolicy' -ErrorAction Stop }
                            'LocalAccountTokenFilterPolicy removido (padrao do Windows).'
                        } })
            }
            $steps.Add([pscustomobject]@{ Passo = 'Verificacao'; Acao = {
                        $pendencias = [System.Collections.Generic.List[string]]::new()
                        if ((Get-Service -Name 'WinRM' -ErrorAction Stop).Status.ToString() -ne 'Running') { $pendencias.Add('servico parado') }
                        $l = @(Get-WinRmListenerList | Where-Object { $_.Transport -eq $Transporte -and $_.Address -eq '*' }) | Select-Object -First 1
                        if (-not $l) { $pendencias.Add('listener ausente') }
                        elseif ([string]$l.Port -ne [string]$Porta) { $pendencias.Add("listener na porta $($l.Port)") }
                        elseif ($Transporte -eq 'HTTPS' -and [string]$l.CertificateThumbprint -ine $script:certThumbprint) { $pendencias.Add('listener com outro certificado') }
                        $regra = Invoke-WinRmOptionalQuery -Description "regra $regraNome" -Operation { Get-NetFirewallRule -Name $regraNome -ErrorAction Stop }
                        if (-not $regra -or [string]$regra.Enabled -ne 'True') { $pendencias.Add("regra $regraNome inativa") }
                        if (-not (Test-WinRmTcpPort -ComputerName 'localhost' -Port $Porta)) { $pendencias.Add("porta $Porta sem resposta local") }
                        if ($pendencias.Count -gt 0) { throw "Verificacao pos-etapa: $($pendencias -join '; ')." }
                        "Servico, listener, regra e porta $Porta conferidos."
                    } })

            $passos = Invoke-WinRmPlan -Steps $steps.ToArray()
            Write-Section "Resultado por passo"
            Write-WinRmStep -Results $passos
            Write-Host ""
            if (@($passos | Where-Object { -not $_.Sucesso }).Count -gt 0) {
                Write-Fail "WinRM $Transporte nao ficou habilitado: veja o passo sem sucesso acima."; $script:exitCode = 1
            }
            else {
                Write-Ok "WinRM $Transporte habilitado na porta $Porta."
                if ($Transporte -eq 'HTTPS') {
                    Write-Info "No cliente: Enter-PSSession -ComputerName $NomeHost -UseSSL -Port $Porta -Credential (Get-Credential)"
                    if ($gerarCertificado) { Write-Info "Certificado autoassinado: importe o .cer do relatorio em 'Autoridades de Certificacao Raiz Confiaveis' do cliente." }
                }
            }
        }

        'Desabilitar' {
            $regraNome = Get-WinRmFirewallRuleName -Transport $Transporte
            Write-Section "Plano: desabilitar WinRM $Transporte"
            Write-Info "Listener ${Transporte} no endereco *: removido, se existir."
            Write-Info "Firewall: regra $regraNome removida$(if ($Transporte -eq 'HTTP') { '; regras WINRM-HTTP-In-TCP* do Windows desativadas' })."
            if ($PararServico) { Write-Info "Servico WinRM: parado e inicio Manual." }
            if ($AdminLocalRemoto -ne 'Manter') { Write-Info "LocalAccountTokenFilterPolicy: $AdminLocalRemoto." }

            if ($DryRun -or -not $PSCmdlet.ShouldProcess("WinRM $Transporte e regra $regraNome", 'Desabilitar acesso WinRM')) {
                Write-Info "[SIMULACAO] Plano acima nao aplicado."
                return
            }

            $steps = [System.Collections.Generic.List[object]]::new()
            $steps.Add([pscustomobject]@{ Passo = 'Listener'; Acao = {
                        $svc = Get-Service -Name 'WinRM' -ErrorAction Stop
                        if ($svc.Status.ToString() -ne 'Running') { return 'Servico parado: nenhum listener ativo.' }
                        $atual = @(Get-WinRmListenerList | Where-Object { $_.Transport -eq $Transporte -and $_.Address -eq '*' })
                        if ($atual.Count -eq 0) { return "Nenhum listener $Transporte no endereco *." }
                        Remove-WSManInstance -ResourceURI 'winrm/config/Listener' -SelectorSet @{ Address = '*'; Transport = $Transporte } -ErrorAction Stop
                        "Listener $Transporte removido."
                    } })
            $steps.Add([pscustomobject]@{ Passo = 'Firewall'; Acao = {
                        $msgs = [System.Collections.Generic.List[string]]::new()
                        $existente = Invoke-WinRmOptionalQuery -Description "regra $regraNome" -Operation { Get-NetFirewallRule -Name $regraNome -ErrorAction Stop }
                        if ($existente) { Remove-NetFirewallRule -Name $regraNome -ErrorAction Stop; $msgs.Add("Regra $regraNome removida.") }
                        else { $msgs.Add("Regra $regraNome ausente.") }
                        if ($Transporte -eq 'HTTP') {
                            $nativas = @(Invoke-WinRmOptionalQuery -Description 'regras WINRM-HTTP do Windows' -DefaultValue @() -Operation {
                                    Get-NetFirewallRule -Name 'WINRM-HTTP-In-TCP*' -ErrorAction Stop
                                } | Where-Object { [string]$_.Enabled -eq 'True' })
                            foreach ($n in $nativas) { Disable-NetFirewallRule -Name $n.Name -ErrorAction Stop; $msgs.Add("Regra $($n.Name) desativada.") }
                        }
                        $msgs -join ' '
                    } })
            if ($AdminLocalRemoto -ne 'Manter') {
                $steps.Add([pscustomobject]@{ Passo = 'AdminLocalRemoto'; Acao = {
                            $chave = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System'
                            if ($AdminLocalRemoto -eq 'Permitir') {
                                New-ItemProperty -LiteralPath $chave -Name 'LocalAccountTokenFilterPolicy' -PropertyType DWord -Value 1 -Force -ErrorAction Stop | Out-Null
                                return 'LocalAccountTokenFilterPolicy = 1.'
                            }
                            $atualValor = Invoke-WinRmOptionalQuery -Description 'LocalAccountTokenFilterPolicy' -Operation {
                                Get-ItemProperty -LiteralPath $chave -Name 'LocalAccountTokenFilterPolicy' -ErrorAction Stop
                            }
                            if ($atualValor) { Remove-ItemProperty -LiteralPath $chave -Name 'LocalAccountTokenFilterPolicy' -ErrorAction Stop }
                            'LocalAccountTokenFilterPolicy removido (padrao do Windows).'
                        } })
            }
            if ($PararServico) {
                $steps.Add([pscustomobject]@{ Passo = 'Servico'; Acao = {
                            Stop-Service -Name 'WinRM' -Force -ErrorAction Stop
                            Set-Service -Name 'WinRM' -StartupType Manual -ErrorAction Stop
                            'WinRM parado, inicio Manual.'
                        } })
            }

            $passos = Invoke-WinRmPlan -Steps $steps.ToArray()
            Write-Section "Resultado por passo"
            Write-WinRmStep -Results $passos
            Write-Host ""
            if (@($passos | Where-Object { -not $_.Sucesso }).Count -gt 0) {
                Write-Fail "WinRM $Transporte nao ficou desabilitado: veja o passo sem sucesso acima."; $script:exitCode = 1
            }
            else {
                Write-Ok "WinRM $Transporte desabilitado."
            }
        }

        'TestarConexao' {
            Write-Section "Teste de conexao WinRM $Transporte com $Computador na porta $Porta"
            $portaAberta = Test-WinRmTcpPort -ComputerName $Computador -Port $Porta
            if (-not $portaAberta) {
                Write-Fail "Porta $Porta de $Computador sem resposta (servico, listener ou firewall)."; $script:exitCode = 1
                return
            }
            Write-Ok "Porta $Porta aberta em $Computador."
            try {
                $parametros = @{ ComputerName = $Computador; Port = $Porta; ErrorAction = 'Stop' }
                if ($Transporte -eq 'HTTPS') { $parametros.UseSSL = $true }
                $id = Test-WSMan @parametros
                Write-Ok "WS-Management respondeu: $($id.ProductVendor) $($id.ProductVersion)."
            }
            catch {
                Write-Fail "Test-WSMan sem resposta valida: $($_.Exception.Message)"; $script:exitCode = 1
                if ($Transporte -eq 'HTTPS') { Write-Info "Com certificado autoassinado, importe o .cer como raiz confiavel no cliente e use o nome que esta no certificado." }
            }
        }
    }
}
catch {
    Write-Fail "Erro: $($_.Exception.Message)"; $script:exitCode = 1
}
finally {
    $relatorio = Invoke-WinRmOptionalQuery -Description 'relatorio JSON' -Operation {
        $jsonPath = Join-Path $ReportSession.Path 'winrm-status.json'
        [pscustomobject]@{
            GeneratedAt  = (Get-Date).ToString('o')
            ComputerName = $env:COMPUTERNAME
            Action       = $Acao
            Transport    = $Transporte
            Port         = $Porta
            DryRun       = [bool]$DryRun
            Steps        = @($passos)
            Status       = (Get-WinRmState -IsAdmin $isAdmin)
            ExitCode     = $script:exitCode
        } | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $jsonPath -Encoding UTF8
        $jsonPath
    }
    if ($relatorio) { Write-Info "Relatorio: $relatorio" }
    if ($transcriptActive) { Stop-Transcript | Out-Null }
    exit $script:exitCode
}
