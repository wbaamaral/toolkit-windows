#requires -version 5.1

# BCK-079: scripts/gerenciar-winrm.ps1 - liberacao e configuracao parametrizada do WinRM.
# Requisitos: spec/modulos/networking/winrm/01-requisitos-gerenciar-winrm.md

BeforeAll {
    $script:repoRoot = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
    $script:scriptPath = Join-Path $script:repoRoot 'scripts/gerenciar-winrm.ps1'
    $script:conteudo = Get-Content -LiteralPath $script:scriptPath -Raw

    # Carrega funcoes definidas dentro do script, sem executar o script.
    function script:Import-ScriptFunction([string]$ScriptPath, [string[]]$Name) {
        $tokens = $null; $erros = $null
        $ast = [System.Management.Automation.Language.Parser]::ParseFile($ScriptPath, [ref]$tokens, [ref]$erros)
        foreach ($n in $Name) {
            $fn = $ast.Find({ param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq $n }, $true)
            if (-not $fn) { throw "Funcao $n nao encontrada em $ScriptPath" }
            . ([scriptblock]::Create(($fn.Extent.Text -replace '^function\s+', 'function script:')))
        }
    }

    Import-ScriptFunction -ScriptPath $script:scriptPath -Name @(
        'Get-WinRmDefaultPort', 'Get-WinRmFirewallRuleName', 'Test-WinRmRemoteAddress',
        'Get-WinRmCertificateName', 'Test-WinRmCertificateSuitability', 'Invoke-WinRmPlan', 'ConvertTo-WinRmList'
    )

    function script:New-FakeCertificate {
        param(
            [string[]]$DnsName = @('srv01'),
            [string]$Subject = 'CN=srv01',
            [bool]$HasPrivateKey = $true,
            [datetime]$NotBefore = (Get-Date).AddDays(-1),
            [datetime]$NotAfter = (Get-Date).AddYears(1),
            [string[]]$Eku = @('1.3.6.1.5.5.7.3.1')
        )
        [pscustomobject]@{
            HasPrivateKey        = $HasPrivateKey
            NotBefore            = $NotBefore
            NotAfter             = $NotAfter
            Subject              = $Subject
            DnsNameList          = @($DnsName | ForEach-Object { [pscustomobject]@{ Unicode = $_; Punycode = $_ } })
            EnhancedKeyUsageList = @($Eku | ForEach-Object { [pscustomobject]@{ ObjectId = $_; FriendlyName = $_ } })
        }
    }
}

Describe 'gerenciar-winrm.ps1 - portas e nomes estaveis (BCK-079)' {
    It 'Porta padrao <Esperado> para <Transporte>' -ForEach @(
        @{ Transporte = 'HTTPS'; Esperado = 5986 }
        @{ Transporte = 'HTTP'; Esperado = 5985 }
    ) {
        Get-WinRmDefaultPort -Transport $Transporte | Should -Be $Esperado
    }

    It 'Regra de firewall usa o mesmo Name do provisionamento' {
        Get-WinRmFirewallRuleName -Transport 'HTTPS' | Should -Be 'WBA-WinRM-HTTPS-In'
        Get-WinRmFirewallRuleName -Transport 'HTTP' | Should -Be 'WBA-WinRM-HTTP-In'
        $provisionamento = Get-Content -LiteralPath (Join-Path $script:repoRoot 'modules/WbaToolkit.Provisioning/Steps/Security/Set-ToolkitWinRmDesiredState.ps1') -Raw
        $provisionamento | Should -Match "'WBA-WinRM-HTTPS-In'"
    }
}

Describe 'gerenciar-winrm.ps1 - listas vindas de -File (BCK-079)' {
    It 'Separa por virgula, apara e usa a grafia canonica' {
        ConvertTo-WinRmList -Value @('private, PUBLIC') -Canonical @('Domain', 'Private', 'Public') | Should -Be @('Private', 'Public')
    }

    It 'Mantem itens desconhecidos como vieram, para a validacao recusar' {
        ConvertTo-WinRmList -Value @('Private', 'Rede') -Canonical @('Domain', 'Private', 'Public') | Should -Be @('Private', 'Rede')
    }

    It 'Junta itens repetidos e descarta vazios' {
        ConvertTo-WinRmList -Value @('10.0.0.0/8,', ' 10.0.0.0/8', 'localsubnet') -Canonical @('Any', 'LocalSubnet') | Should -Be @('10.0.0.0/8', 'LocalSubnet')
        @(ConvertTo-WinRmList -Value @(' , ')).Count | Should -Be 0
    }
}

Describe 'gerenciar-winrm.ps1 - validacao de -EnderecosRemotos (BCK-079)' {
    It 'Aceita <Endereco>' -ForEach @(
        @{ Endereco = 'Any' }
        @{ Endereco = 'LocalSubnet' }
        @{ Endereco = 'LocalSubnet6' }
        @{ Endereco = '192.168.10.5' }
        @{ Endereco = '192.168.10.0/24' }
        @{ Endereco = '10.0.0.1-10.0.0.50' }
        @{ Endereco = 'fe80::1' }
        @{ Endereco = '2001:db8::/32' }
        @{ Endereco = ' 172.16.0.0/12 ' }
    ) {
        Test-WinRmRemoteAddress -Address $Endereco | Should -BeTrue
    }

    It 'Recusa <Endereco>' -ForEach @(
        @{ Endereco = '' }
        @{ Endereco = 'qualquer' }
        @{ Endereco = '10' }
        @{ Endereco = '300.1.1.1' }
        @{ Endereco = '192.168.10.0/33' }
        @{ Endereco = '2001:db8::/129' }
        @{ Endereco = '10.0.0.1-fe80::1' }
        @{ Endereco = '10.0.0.1-' }
        @{ Endereco = 'servidor.corp.local' }
    ) {
        Test-WinRmRemoteAddress -Address $Endereco | Should -BeFalse
    }
}

Describe 'gerenciar-winrm.ps1 - adequacao do certificado HTTPS (BCK-079)' {
    It 'Aceita certificado valido com o nome no SAN e EKU de servidor' {
        $r = Test-WinRmCertificateSuitability -Certificate (New-FakeCertificate) -HostName 'SRV01'
        $r.Adequado | Should -BeTrue
        @($r.Motivos).Count | Should -Be 0
    }

    It 'Aceita certificado sem EKU (uso irrestrito)' {
        (Test-WinRmCertificateSuitability -Certificate (New-FakeCertificate -Eku @()) -HostName 'srv01').Adequado | Should -BeTrue
    }

    It 'Usa o CN do Subject quando o SAN nao traz o nome' {
        $cert = New-FakeCertificate -DnsName @() -Subject 'CN=srv02.corp.local, O=WBA'
        (Test-WinRmCertificateSuitability -Certificate $cert -HostName 'srv02.corp.local').Adequado | Should -BeTrue
    }

    It 'Curinga cobre um rotulo: <NomeAlvo> -> <Esperado>' -ForEach @(
        @{ NomeAlvo = 'srv01.corp.local'; Esperado = $true }
        @{ NomeAlvo = 'a.b.corp.local'; Esperado = $false }
        @{ NomeAlvo = 'corp.local'; Esperado = $false }
    ) {
        $cert = New-FakeCertificate -DnsName @('*.corp.local') -Subject 'CN=*.corp.local'
        (Test-WinRmCertificateSuitability -Certificate $cert -HostName $NomeAlvo).Adequado | Should -Be $Esperado
    }

    It 'Recusa e explica: <Caso>' -ForEach @(
        @{ Caso = 'sem chave privada'; Params = @{ HasPrivateKey = $false }; Motivo = 'chave privada' }
        @{ Caso = 'expirado'; Params = @{ NotBefore = (Get-Date).AddYears(-2); NotAfter = (Get-Date).AddDays(-1) }; Motivo = 'expirado' }
        @{ Caso = 'ainda nao vale'; Params = @{ NotBefore = (Get-Date).AddDays(5) }; Motivo = 'ainda nao vale' }
        @{ Caso = 'so autenticacao de cliente'; Params = @{ Eku = @('1.3.6.1.5.5.7.3.2') }; Motivo = '1\.3\.6\.1\.5\.5\.7\.3\.1' }
        @{ Caso = 'outro nome'; Params = @{ DnsName = @('srv99'); Subject = 'CN=srv99' }; Motivo = "srv01' nao esta" }
    ) {
        $cert = New-FakeCertificate @Params
        $r = Test-WinRmCertificateSuitability -Certificate $cert -HostName 'srv01'
        $r.Adequado | Should -BeFalse
        ($r.Motivos -join ' | ') | Should -Match $Motivo
    }
}

Describe 'gerenciar-winrm.ps1 - resultado por passo, sem falso sucesso (BCK-079)' {
    It 'Executa todos os passos quando nenhum falha' {
        $r = @(Invoke-WinRmPlan -Steps @(
                [pscustomobject]@{ Passo = 'A'; Acao = { 'ok A' } }
                [pscustomobject]@{ Passo = 'B'; Acao = { 'ok B' } }
            ))
        $r.Count | Should -Be 2
        @($r | Where-Object { -not $_.Sucesso }).Count | Should -Be 0
        $r[1].Detalhe | Should -Be 'ok B'
    }

    It 'Interrompe no primeiro passo com falha e marca os seguintes como NaoExecutado' {
        $script:executouC = $false
        $r = @(Invoke-WinRmPlan -Steps @(
                [pscustomobject]@{ Passo = 'A'; Acao = { 'ok A' } }
                [pscustomobject]@{ Passo = 'B'; Acao = { throw 'listener recusado' } }
                [pscustomobject]@{ Passo = 'C'; Acao = { $script:executouC = $true; 'ok C' } }
            ))
        $r.Count | Should -Be 3
        $r[0].Sucesso | Should -BeTrue
        $r[1].Sucesso | Should -BeFalse
        $r[1].Detalhe | Should -Be 'listener recusado'
        $r[2].Sucesso | Should -BeFalse
        $r[2].Detalhe | Should -Match '^NaoExecutado'
        $script:executouC | Should -BeFalse
    }
}

Describe 'gerenciar-winrm.ps1 - guardas de seguranca no codigo (BCK-079)' {
    It 'Nunca liga AllowUnencrypted nem Basic e sempre os desliga ao habilitar' {
        $script:conteudo | Should -Not -Match "(AllowUnencrypted|Basic)\s*=\s*'true'"
        $script:conteudo | Should -Match "-ResourceURI 'winrm/config/Service' -ValueSet @\{ AllowUnencrypted = 'false' \}"
        $script:conteudo | Should -Match "-ResourceURI 'winrm/config/Service/Auth' -ValueSet @\{ Basic = 'false' \}"
    }

    It 'Nao grava a configuracao do servico pelo provedor WSMan: (rede Publica, validacao real)' {
        # Em 2026-12-18, com rede Publica, Set-Item WSMan:\localhost\Service\... falhou (2150859113)
        # e o passo Endurecimento foi interrompido. O script le antes e so grava o que esta ligado.
        $script:conteudo | Should -Not -Match 'Set-Item\s+-LiteralPath\s+''WSMan:'
        $script:conteudo | Should -Match "Get-WSManInstance -ResourceURI 'winrm/config/Service'"
        $script:conteudo | Should -Match '2150859113'
    }

    It 'HTTPS e o padrao e HTTPS sem certificado encerra, sem cair para HTTP' {
        $script:conteudo | Should -Match "\[string\]\`$Transporte = 'HTTPS'"
        $script:conteudo | Should -Match 'HTTPS exige -CertificadoThumbprint ou -GerarCertificadoAutoassinado\."; \$script:exitCode = 1'
    }

    It 'Nao desliga o firewall nem usa Enable-PSRemoting/Set-WSManQuickConfig' {
        $script:conteudo | Should -Not -Match 'Set-NetFirewallProfile'
        $script:conteudo | Should -Not -Match 'Enable-PSRemoting\s'
        $script:conteudo | Should -Not -Match 'Set-WSManQuickConfig'
    }

    It 'Consulta regras de firewall so pelo Name estavel (ADR 0034)' {
        $script:conteudo | Should -Not -Match 'Get-NetFirewallRule\s+-Display'
        $script:conteudo | Should -Match 'Get-NetFirewallRule -Name \$regraNome'
    }

    It 'Confirma o plano com ShouldProcess antes de alterar' {
        $script:conteudo | Should -Match 'CmdletBinding\(SupportsShouldProcess = \$true, ConfirmImpact = ''High''\)'
        $script:conteudo | Should -Match "ShouldProcess\([^)]*'Habilitar acesso WinRM'\)"
        $script:conteudo | Should -Match "ShouldProcess\([^)]*'Desabilitar acesso WinRM'\)"
    }

    It 'So mexe em LocalAccountTokenFilterPolicy com -AdminLocalRemoto explicito' {
        $script:conteudo | Should -Match "\[string\]\`$AdminLocalRemoto = 'Manter'"
        $ast = [System.Management.Automation.Language.Parser]::ParseInput($script:conteudo, [ref]$null, [ref]$null)
        $escritas = @($ast.FindAll({
                    param($n)
                    $n -is [System.Management.Automation.Language.CommandAst] -and
                    $n.GetCommandName() -in @('New-ItemProperty', 'Remove-ItemProperty', 'Set-ItemProperty') -and
                    $n.Extent.Text -match 'LocalAccountTokenFilterPolicy'
                }, $true))
        $escritas.Count | Should -BeGreaterThan 0
        foreach ($e in $escritas) {
            $pai = $e.Parent
            $guardado = $false
            while ($pai) {
                if ($pai -is [System.Management.Automation.Language.IfStatementAst] -and $pai.Clauses[0].Item1.Extent.Text -match 'AdminLocalRemoto') { $guardado = $true; break }
                $pai = $pai.Parent
            }
            $guardado | Should -BeTrue -Because "a escrita na linha $($e.Extent.StartLineNumber) precisa estar sob -AdminLocalRemoto"
        }
    }

    It 'Valida -EnderecosRemotos antes do ShouldProcess' {
        $iValidacao = $script:conteudo.IndexOf('Test-WinRmRemoteAddress -Address $_')
        $iConfirmacao = $script:conteudo.IndexOf("'Habilitar acesso WinRM'")
        $iValidacao | Should -BeGreaterThan 0
        $iValidacao | Should -BeLessThan $iConfirmacao
    }
}
