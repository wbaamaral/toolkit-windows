<#
.SYNOPSIS
    Launcher principal do WBA Windows Toolkit.

.DESCRIPTION
    Exibe o catalogo operacional do MVP, oferece atalhos rapidos e encaminha a
    execução para os scripts padronizados da pasta scripts/.

.EXAMPLE
    .\xtudo.ps1

.EXAMPLE
    .\xtudo.ps1 limpar

.EXAMPLE
    .\xtudo.ps1 diagnosticar memoria
#>
#!/usr/bin/env pwsh
#requires -version 5.1

[CmdletBinding()]
param(
    [Parameter(ValueFromRemainingArguments = $true)]
    [string[]]$Query
)

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
[Console]::InputEncoding  = [System.Text.Encoding]::UTF8
$OutputEncoding           = [System.Text.Encoding]::UTF8

$PSDefaultParameterValues['Out-File:Encoding']    = 'utf8'
$PSDefaultParameterValues['Set-Content:Encoding'] = 'utf8'
$PSDefaultParameterValues['Add-Content:Encoding'] = 'utf8'

try { chcp 65001 | Out-Null } catch { }

$ScriptName = if ($MyInvocation.MyCommand.Name) {
    $MyInvocation.MyCommand.Name
}
else {
    Split-Path -Leaf $PSCommandPath
}

$ScriptPath = $PSCommandPath
$ScriptDir  = $PSScriptRoot
$ToolkitRoot = $ScriptDir

function New-XtudoCatalog {
    @(
        [pscustomobject]@{
            Id       = 'limpar-windows'
            Label    = 'Limpar Windows'
            Category = 'Limpeza'
            Path     = 'scripts/limpar-windows.ps1'
            Keywords = @('limpar', 'limpeza', 'cleanup', 'temp', 'cache', 'windows')
            Quick    = $true
        }
        [pscustomobject]@{
            Id       = 'diagnosticar-disco-100'
            Label    = 'Diagnosticar disco 100%'
            Category = 'Diagnóstico'
            Path     = 'scripts/diagnosticar-disco-100.ps1'
            Keywords = @('disco', '100', 'hd100', 'io', 'lentidao')
            Quick    = $true
            Args     = @('-Modo', 'Diagnostico')
        }
        [pscustomobject]@{
            Id       = 'diagnosticar-memoria'
            Label    = 'Diagnosticar memória'
            Category = 'Diagnóstico'
            Path     = 'scripts/diagnosticar-memoria.ps1'
            Keywords = @('memoria', 'ram', 'processos')
            Quick    = $true
        }
        [pscustomobject]@{
            Id       = 'diagnosticar-grafico'
            Label    = 'Diagnosticar gráfico'
            Category = 'Diagnóstico'
            Path     = 'scripts/diagnosticar-grafico.ps1'
            Keywords = @('grafico', 'video', 'gpu', 'tela preta', 'dwm')
            Quick    = $true
            Args     = @('-Modo', 'Diagnostico')
        }
        [pscustomobject]@{
            Id       = 'diagnosticar-ad-cliente'
            Label    = 'Diagnosticar AD cliente'
            Category = 'Diagnóstico'
            Path     = 'scripts/diagnosticar-ad-cliente.ps1'
            Keywords = @('ad', 'active directory', 'gpo', 'secure channel', 'netlogon', 'sysvol', 'ldap', 'dominio')
            Quick    = $false
        }
        [pscustomobject]@{
            Id       = 'diagnosticar-dropbox'
            Label    = 'Diagnosticar Dropbox'
            Category = 'Diagnóstico'
            Path     = 'scripts/diagnosticar-dropbox.ps1'
            Keywords = @('dropbox', 'sincronizacao', 'sync', 'nuvem', 'cloud')
            Quick    = $false
        }
        [pscustomobject]@{
            Id       = 'inventario-hardware-software'
            Label    = 'Inventário hardware e software'
            Category = 'Inventário'
            Path     = 'scripts/inventario-hardware-software.ps1'
            Keywords = @('inventario', 'hardware', 'software', 'drivers', 'ativo', 'asset', 'monitores', 'bios')
            Quick    = $false
        }
        [pscustomobject]@{
            Id       = 'auditar-arquivos-dropbox'
            Label    = 'Auditoria de arquivos do Dropbox'
            Category = 'Inventário'
            Path     = 'scripts/auditar-arquivos-dropbox.ps1'
            Keywords = @('dropbox', 'auditoria', 'arquivos', 'nuvem', 'cloud', 'placeholder')
            Quick    = $false
        }
        [pscustomobject]@{
            Id       = 'preparar-imagem-windows'
            Label    = 'Preparar imagem'
            Category = 'Imagem'
            Path     = 'scripts/preparar-imagem-windows.ps1'
            Keywords = @('imagem', 'preparar', 'sysprep', 'golden image', 'default profile')
            Quick    = $true
        }
        [pscustomobject]@{
            Id       = 'atualizar-windows'
            Label    = 'Atualizar Windows'
            Category = 'Atualização'
            Path     = 'scripts/atualizar-windows.ps1'
            Keywords = @('atualizar', 'update', 'windows update', 'winget', 'chocolatey')
            Quick    = $false
        }
        [pscustomobject]@{
            Id       = 'configurar-idioma-regional'
            Label    = 'Configurar idioma e região'
            Category = 'Configuração'
            Path     = 'scripts/configurar-idioma-regional.ps1'
            Keywords = @('idioma', 'regional', 'locale', 'pt-br', 'fuso', 'timezone', 'teclado', 'abnt')
            Quick    = $false
        }
        [pscustomobject]@{
            Id       = 'sincronizar-relogio'
            Label    = 'Sincronizar relógio'
            Category = 'Configuração'
            Path     = 'scripts/sincronizar-relogio.ps1'
            Keywords = @('relogio', 'hora', 'ntp', 'w32time', 'fuso', 'timezone', 'active directory', 'dominio')
            Quick    = $false
        }
        [pscustomobject]@{
            Id       = 'gerenciar-drivers'
            Label    = 'Gerenciar drivers (backup/restauração)'
            Category = 'Manutenção'
            Path     = 'scripts/gerenciar-drivers.ps1'
            Keywords = @('driver', 'drivers', 'backup', 'restaurar', 'restore', 'pnputil', 'oem')
            Quick    = $false
        }
        [pscustomobject]@{
            Id       = 'gerenciar-inicializacao'
            Label    = 'Gerenciar inicialização'
            Category = 'Inicialização'
            Path     = 'scripts/gerenciar-inicializacao.ps1'
            Keywords = @('inicializacao', 'startup', 'boot', 'autorun', 'run', 'servicos', 'tarefas')
            Quick    = $true
            Args     = @('-Modo', 'Diagnostico')
        }
        [pscustomobject]@{
            Id       = 'analisar-espaco-disco'
            Label    = 'Analisar espaço em disco'
            Category = 'Utilitários'
            Path     = 'scripts/analisar-espaco-disco.ps1'
            Keywords = @('espaco', 'disco', 'tamanho', 'pastas', 'baobab', 'storage', 'uso')
            Quick    = $false
        }
        [pscustomobject]@{
            Id       = 'remover-perfis-inativos'
            Label    = 'Remover perfis inativos'
            Category = 'Utilitários'
            Path     = 'scripts/remover-perfis-inativos.ps1'
            Keywords = @('perfil', 'perfis', 'inativos', 'usuarios', 'profile', 'limpeza')
            Quick    = $false
        }
        [pscustomobject]@{
            Id       = 'gerenciar-login-automatico'
            Label    = 'Gerenciar login automático'
            Category = 'Identidade'
            Path     = 'scripts/gerenciar-login-automatico.ps1'
            Keywords = @('login', 'autologon', 'automatico', 'winlogon', 'autoadminlogon', 'logon')
            Quick    = $false
            Args     = @('-Modo', 'Diagnostico')
        }
        [pscustomobject]@{
            Id       = 'detectar-ip-duplicado'
            Label    = 'Detectar IP duplicado'
            Category = 'Rede'
            Path     = 'scripts/detectar-ip-duplicado.ps1'
            Keywords = @('ip', 'duplicado', 'mac', 'arp', 'rede', 'conflito')
            Quick    = $false
        }
        [pscustomobject]@{
            Id       = 'testar-conectividade-internet'
            Label    = 'Testar conectividade internet'
            Category = 'Rede'
            Path     = 'scripts/testar-conectividade-internet.ps1'
            Keywords = @('internet', 'conectividade', 'dns', 'ping', 'rede', 'http')
            Quick    = $true
        }
        [pscustomobject]@{
            Id       = 'limpar-winsxs'
            Label    = 'Limpar WinSxS (Component Store)'
            Category = 'Limpeza'
            Path     = 'scripts/limpar-winsxs.ps1'
            Keywords = @('winsxs', 'component store', 'dism', 'limpeza', 'espaco')
            Quick    = $false
        }
        [pscustomobject]@{
            Id       = 'verificar-atualizacoes-hardware'
            Label    = 'Verificar atualizacoes de hardware'
            Category = 'Manutencao'
            Path     = 'scripts/verificar-atualizacoes-hardware.ps1'
            Keywords = @('bios', 'driver', 'atualizacao', 'hardware', 'windows update', 'firmware')
            Quick    = $false
        }
        [pscustomobject]@{
            Id       = 'gerenciar-licenciamento'
            Label    = 'Gerenciar licenciamento'
            Category = 'Configuracao'
            Path     = 'scripts/gerenciar-licenciamento.ps1'
            Keywords = @('licenca', 'licenciamento', 'ativacao', 'slmgr', 'kms', 'rearm', 'product key', 'genuino')
            Quick    = $true
            Args     = @('-Acao', 'Diagnostico')
        }
        [pscustomobject]@{
            Id       = 'gerenciar-ssh'
            Label    = 'Gerenciar SSH Server'
            Category = 'Rede'
            Path     = 'scripts/gerenciar-ssh.ps1'
            Keywords = @('ssh', 'sshd', 'openssh', 'chave', 'authorized_keys', 'remoto', 'conexao remota')
            Quick    = $true
            Args     = @('-Acao', 'Diagnostico')
        }
        [pscustomobject]@{
            Id       = 'gerenciar-winrm'
            Label    = 'Gerenciar WinRM (PowerShell Remoting)'
            Category = 'Rede'
            Path     = 'scripts/gerenciar-winrm.ps1'
            Keywords = @('winrm', 'wsman', 'psremoting', 'remoting', 'enter-pssession', 'remoto', '5985', '5986', 'https')
            Quick    = $true
            Args     = @('-Acao', 'Diagnostico')
        }
        [pscustomobject]@{
            Id       = 'gerenciar-copia-sombra'
            Label    = 'Gerenciar copia de sombra (VSS)'
            Category = 'Backup'
            Path     = 'scripts/gerenciar-copia-sombra.ps1'
            Keywords = @('vss', 'shadow', 'copia sombra', 'snapshot', 'volume shadow', 'protecao sistema')
            Quick    = $true
            Args     = @('-Acao', 'Diagnostico')
        }
        [pscustomobject]@{
            Id       = 'gerenciar-agendamentos'
            Label    = 'Gerenciar agendamentos'
            Category = 'Manutencao'
            Path     = 'scripts/gerenciar-agendamentos.ps1'
            Keywords = @('agendamento', 'tarefa', 'scheduled task', 'task scheduler', 'automacao')
            Quick    = $false
            Args     = @('-Acao', 'Diagnostico')
        }
        [pscustomobject]@{
            Id       = 'gerenciar-copias'
            Label    = 'Gerenciar copias e pontos de restauracao'
            Category = 'Backup'
            Path     = 'scripts/gerenciar-copias.ps1'
            Keywords = @('restore point', 'ponto restauracao', 'backup', 'usuario', 'rsync', 'restaurar', 'ciclo copia')
            Quick    = $true
            Args     = @('-Acao', 'Diagnostico')
        }
        [pscustomobject]@{
            Id       = 'configurar-acesso-remoto'
            Label    = 'Configurar acesso remoto (RDP)'
            Category = 'Configuracao'
            Path     = 'scripts/configurar-acesso-remoto.ps1'
            Keywords = @('rdp', 'remoto', 'remote', 'desktop', 'area de trabalho', 'terminal', 'porta', 'firewall')
            Quick    = $false
        }
        [pscustomobject]@{
            Id       = 'gerenciar-servicos'
            Label    = 'Gerenciar servicos'
            Category = 'Manutencao'
            Path     = 'scripts/gerenciar-servicos.ps1'
            Keywords = @('servico', 'services', 'start', 'stop', 'restart', 'iniciar', 'parar', 'reiniciar', 'w32time', 'spooler', 'bits')
            Quick    = $true
            Args     = @('-Acao', 'Diagnostico')
        }
        [pscustomobject]@{
            Id       = 'normalizar-dropbox'
            Label    = 'Normalizar arquivos do Dropbox'
            Category = 'Manutencao'
            Path     = 'scripts/normalizar-dropbox.ps1'
            Keywords = @('dropbox', 'normalizar', 'renomear', 'caminho longo', 'caracteres invalidos', 'tui')
            Quick    = $false
        }
        [pscustomobject]@{
            Id       = 'corrigir-arquivos-dropbox'
            Label    = 'Corrigir arquivos do Dropbox em lote'
            Category = 'Manutencao'
            Path     = 'scripts/corrigir-arquivos-dropbox.ps1'
            Keywords = @('dropbox', 'corrigir', 'renomeacao', 'mudanca localizacao', 'batch')
            Quick    = $false
        }
        [pscustomobject]@{
            Id       = 'gerar-configuracao-provisionamento'
            Label    = 'Gerar configuracao de provisionamento'
            Category = 'Provisioning'
            Path     = 'scripts/gerar-configuracao-provisionamento.ps1'
            Keywords = @('provisioning', 'configuracao', 'json', 'implantacao', 'setup', 'assistente')
            Quick    = $false
        }
    )
}

function Get-XtudoEntry {
    param(
        [string[]]$Tokens
    )

    $catalog = New-XtudoCatalog

    if (-not $Tokens -or $Tokens.Count -eq 0) {
        return $catalog
    }

    $needle = ($Tokens -join ' ').Trim().ToLowerInvariant()
    if ([string]::IsNullOrWhiteSpace($needle)) {
        return $catalog
    }

    $scored = foreach ($item in $catalog) {
        $score = 0
        $fields = @(
            $item.Id,
            $item.Label,
            $item.Category,
            $item.Path
        ) + @($item.Keywords)

        foreach ($field in $fields) {
            if ([string]::IsNullOrWhiteSpace($field)) { continue }
            $value = $field.ToString().ToLowerInvariant()
            if ($value -eq $needle) { $score += 100 }
            elseif ($value.Contains($needle)) { $score += 50 }
            else {
                foreach ($token in $Tokens) {
                    $t = $token.ToLowerInvariant()
                    if ($value -eq $t) { $score += 25 }
                    elseif ($value.Contains($t)) { $score += 10 }
                }
            }
        }

        [pscustomobject]@{
            Item  = $item
            Score = $score
        }
    }

    $scored |
        Where-Object { $_.Score -gt 0 } |
        Sort-Object Score -Descending |
        ForEach-Object { $_.Item }
}

function Show-XtudoBanner {
    Write-Host ''
    Write-Host 'Xtudo - WBA Windows Toolkit' -ForegroundColor Cyan
    Write-Host '1-5 executa, 0/q/sair cancela, Enter lista.' -ForegroundColor DarkGray
    Write-Host ''
}

function Show-XtudoQuickActions {
    param([object[]]$Entries)

    $quick = @($Entries | Where-Object { $_.Quick })

    Write-Host 'Atalhos:' -ForegroundColor Cyan
    for ($i = 0; $i -lt $quick.Count; $i++) {
        $n = $i + 1
        Write-Host ("  {0}. {1}" -f $n, $quick[$i].Label)
    }
    Write-Host ''

    return $quick
}

function Show-XtudoCatalog {
    param([object[]]$Entries)

    Write-Host 'Catalogo completo:' -ForegroundColor Cyan
    $groups = $Entries | Group-Object Category | Sort-Object Name

    foreach ($group in $groups) {
        Write-Host ("[{0}]" -f $group.Name) -ForegroundColor Yellow
        foreach ($item in $group.Group) {
            Write-Host ("  - {0} ({1})" -f $item.Label, $item.Id)
        }
    }
    Write-Host ''
}

function Invoke-XtudoScript {
    param([Parameter(Mandatory = $true)]$Entry)

    $target = Join-Path $ToolkitRoot $Entry.Path
    if (-not (Test-Path -LiteralPath $target)) {
        throw "Script nao encontrado: $target"
    }

    Write-Host ''
    Write-Host ("Executando: {0}" -f $Entry.Label) -ForegroundColor Green
    Write-Host ("Caminho:    {0}" -f $Entry.Path) -ForegroundColor DarkGray
    Write-Host ''

    $invokeArgs = @()
    if ($null -ne $Entry.PSObject.Properties['Args']) {
        foreach ($arg in @($Entry.Args)) {
            if ($null -eq $arg -or $arg -eq '') {
                continue
            }

            $text = [string]$arg
            if ($text -match '^\-\S+\s+\S+$' -and $text -notmatch '["'']') {
                $invokeArgs += @($text -split '\s+', 2)
                continue
            }

            $invokeArgs += $text
        }
    }

    # Converter lista flat (-Nome Valor) para splatting correto: hashtable para parametros nomeados,
    # array para posicionais. Array splatting direto com '-Nome' falha em ValidateSet (tratado como valor posicional).
    $htArgs = @{}
    $posArgs = @()
    for ($i = 0; $i -lt $invokeArgs.Count; $i++) {
        $tok = $invokeArgs[$i]
        if ($tok -match '^-([A-Za-z0-9_]+)$') {
            $pName = $Matches[1]
            if (($i + 1) -lt $invokeArgs.Count -and $invokeArgs[$i + 1] -notmatch '^-') {
                $htArgs[$pName] = $invokeArgs[$i + 1]
                $i++
            } else {
                $htArgs[$pName] = $true
            }
        } elseif ($tok -match '^-([A-Za-z0-9_]+):(.+)$') {
            $htArgs[$Matches[1]] = $Matches[2]
        } else {
            $posArgs += $tok
        }
    }

    if ($htArgs.Count -gt 0 -and $posArgs.Count -gt 0) {
        & $target @htArgs @posArgs
    } elseif ($htArgs.Count -gt 0) {
        & $target @htArgs
    } elseif ($posArgs.Count -gt 0) {
        & $target @posArgs
    } else {
        & $target
    }
}

function Select-XtudoEntry {
    param(
        [object[]]$Entries,
        [string[]]$Tokens
    )

    if ($Tokens -and $Tokens.Count -gt 0) {
        $joined = ($Tokens -join ' ').Trim()

        if ($joined -match '^[1-9][0-9]*$') {
            $idx = [int]$joined - 1
            $quick = @($Entries | Where-Object { $_.Quick })
            if ($idx -ge 0 -and $idx -lt $quick.Count) {
                return $quick[$idx]
            }
        }

        $foundEntries = @(Get-XtudoEntry -Tokens $Tokens)
        if ($foundEntries.Count -eq 1) {
            return $foundEntries[0]
        }
        elseif ($foundEntries.Count -gt 1) {
            Write-Host ''
            Write-Host 'Resultados encontrados:' -ForegroundColor Cyan
            for ($i = 0; $i -lt $foundEntries.Count; $i++) {
                Write-Host ("  {0}. {1} [{2}] -> {3}" -f ($i + 1), $foundEntries[$i].Label, $foundEntries[$i].Category, $foundEntries[$i].Path)
            }
            Write-Host ''
            $choice = Read-Host 'Escolha um numero, 0 para cancelar ou q/sair'
            if ($choice -match '^(0|q|quit|sair)$') {
                return $null
            }
            if ($choice -match '^[1-9][0-9]*$') {
                $picked = [int]$choice - 1
                if ($picked -ge 0 -and $picked -lt $foundEntries.Count) {
                    return $foundEntries[$picked]
                }
            }
            return $null
        }
    }

    return $null
}

$catalog = New-XtudoCatalog

if ($Query.Count -gt 0) {
    $entry = Select-XtudoEntry -Entries $catalog -Tokens $Query
    if ($null -eq $entry) {
        Write-Host 'Nenhum resultado exato.' -ForegroundColor Yellow
        Show-XtudoCatalog -Entries $catalog
        exit 1
    }

    Invoke-XtudoScript -Entry $entry
    exit $LASTEXITCODE
}

while ($true) {
    Show-XtudoBanner
    $quick = Show-XtudoQuickActions -Entries $catalog

    $input = Read-Host 'Opcao, palavra-chave ou Enter'

    if ([string]::IsNullOrWhiteSpace($input)) {
        Show-XtudoCatalog -Entries $catalog
        continue
    }

    if ($input -match '^(0|q|quit|sair)$') {
        break
    }

    if ($input -match '^[1-9][0-9]*$') {
            $idx = [int]$input - 1
            if ($idx -ge 0 -and $idx -lt $quick.Count) {
                Invoke-XtudoScript -Entry $quick[$idx]
                break
            }
    }

    $entry = Select-XtudoEntry -Entries $catalog -Tokens @($input)
    if ($null -ne $entry) {
        Invoke-XtudoScript -Entry $entry
        break
    }

    Write-Host 'Nao encontrei correspondencia.' -ForegroundColor Yellow
}
