#requires -version 5.1

# Guarda da ADR 0034 (BCK-071): recursos do Windows sao identificados por identificador estavel
# (SID, Name interno, EditionID, ID de evento), nunca por nome traduzido nem por texto de saida
# de comando localizado. Comentarios sao ignorados; excecoes justificadas ficam em
# quality/adr-0034-exceptions.json com contagem exata, no mesmo formato do BCK-056.

BeforeDiscovery {
    $script:regras = @(
        @{ Id = 'R1-ntaccount-literal';   Descricao = 'NTAccount construido de nome literal';                Regex = 'NTAccount\s*\(\s*[''"]|New-Object\s+(System\.Security\.Principal\.)?NTAccount\s*(\(\s*)?(-ArgumentList\s*)?[''"]' }
        @{ Id = 'R1-accessrule-literal';  Descricao = 'regra de ACL com identidade literal';                 Regex = '(FileSystemAccessRule|RegistryAccessRule)\s*\(\s*[''"]' }
        @{ Id = 'R1-group-literal';       Descricao = 'grupo local por nome literal';                        Regex = '(Get-LocalGroup\s+(-Name\s+)?[''"])|((Add|Remove|Get)-LocalGroupMember\b[^\r\n|;]*-Group\s+[''"])' }
        @{ Id = 'R1-localized-name';      Descricao = 'nome traduzido de grupo ou conta embutida';           Regex = '[''"](Administradores|AUTORIDADE NT\\[^''"]*)[''"]|trabalho remota' }
        @{ Id = 'R2-displaygroup';        Descricao = 'regra de firewall por DisplayGroup';                  Regex = '-DisplayGroup\b' }
        @{ Id = 'R2-firewall-displayname'; Descricao = 'regra de firewall localizada por DisplayName';       Regex = '(Get|Remove|Set|Enable|Disable)-NetFirewallRule\s+-DisplayName\b' }
        @{ Id = 'R5-localized-output';    Descricao = 'comparacao com texto de saida/nome traduzido';        Regex = '(?i)(-i?(match|notmatch|like|notlike)|Select-String\b[^\r\n]*-Pattern)\s+[''"][^''"\r\n]*(Local CMOS|Free-running|Last Successful Sync|Direct access|acesso direto|Resource Protection|Recursos do Windows|Basic Display|Video Basico|V.deo B.sico|dias[^''"\r\n]*restante|Domain Hierarchy|stopped responding|parou de responder|hardware error|erro de hardware|Remote Desktop)' }
    )
}

Describe 'ADR 0034 - identificadores estaveis (BCK-071)' {

    BeforeAll {
        $script:raiz = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
        $script:manifesto = Get-Content -LiteralPath (Join-Path $script:raiz 'quality/adr-0034-exceptions.json') -Raw | ConvertFrom-Json

        # Texto do arquivo sem os comentarios (substituidos por espaco para manter posicoes).
        function script:Get-CodeWithoutComments([string]$Path) {
            $tokens = $null; $erros = $null
            $null = [System.Management.Automation.Language.Parser]::ParseFile($Path, [ref]$tokens, [ref]$erros)
            $texto = [System.IO.File]::ReadAllText($Path)
            $sb = New-Object System.Text.StringBuilder($texto)
            foreach ($t in $tokens) {
                if ($t.Kind -eq [System.Management.Automation.Language.TokenKind]::Comment) {
                    for ($i = $t.Extent.StartOffset; $i -lt $t.Extent.EndOffset; $i++) {
                        if ($sb[$i] -ne "`n" -and $sb[$i] -ne "`r") { $sb[$i] = ' ' }
                    }
                }
            }
            $sb.ToString()
        }

        $script:arquivos = @(
            Get-ChildItem -LiteralPath (Join-Path $script:raiz 'modules'), (Join-Path $script:raiz 'scripts') -Recurse -File -Include '*.ps1', '*.psm1'
        )
        $script:codigo = @{}
        foreach ($a in $script:arquivos) {
            $rel = $a.FullName.Substring($script:raiz.Length + 1).Replace('\', '/')
            $script:codigo[$rel] = Get-CodeWithoutComments -Path $a.FullName
        }
    }

    It 'Manifesto de excecoes e do BCK-071 e toda excecao tem justificativa' {
        $script:manifesto.Task | Should -Be 'BCK-071'
        foreach ($e in $script:manifesto.Exceptions) {
            $e.Reason | Should -Not -BeNullOrEmpty
            $e.Rule   | Should -Not -BeNullOrEmpty
        }
    }

    It 'Regra <Id> detecta o exemplo proibido da ADR' -ForEach $script:regras {
        $exemplos = @{
            'R1-ntaccount-literal'    = "New-Object System.Security.Principal.NTAccount('Administrators')"
            'R1-accessrule-literal'   = "New-Object System.Security.AccessControl.FileSystemAccessRule('Administrators', 'FullControl', 'Allow')"
            'R1-group-literal'        = "Add-LocalGroupMember -Group 'Administrators' -Member `$u"
            'R1-localized-name'       = "`$grupo = 'Administradores'"
            'R2-displaygroup'         = "Get-NetFirewallRule -DisplayGroup 'Remote Desktop'"
            'R2-firewall-displayname' = "Get-NetFirewallRule -DisplayName 'Remote Desktop - User Mode (TCP-In)'"
            'R5-localized-output'     = "if (`$saida -match 'Local CMOS Clock|Free-running System Clock') { }"
        }
        $exemplos[$Id] | Should -Not -BeNullOrEmpty
        $exemplos[$Id] | Should -Match $Regex
    }

    It 'Regra <Id>: <Descricao> so aparece nas excecoes documentadas' -ForEach $script:regras {
        $id = $Id
        $encontrado = @{}
        foreach ($rel in $script:codigo.Keys) {
            $n = [regex]::Matches($script:codigo[$rel], $Regex).Count
            if ($n -gt 0) { $encontrado[$rel] = $n }
        }

        $esperado = @{}
        foreach ($e in @($script:manifesto.Exceptions | Where-Object { $_.Rule -eq $id })) {
            $esperado[$e.Path] = [int]$e.Count
        }

        $detalhe = ($encontrado.Keys | Sort-Object | ForEach-Object { "$_=$($encontrado[$_])" }) -join '; '
        ($encontrado.Keys | Sort-Object) | Should -Be ($esperado.Keys | Sort-Object) -Because "ocorrencias encontradas: $detalhe"
        foreach ($p in $esperado.Keys) {
            $encontrado[$p] | Should -Be $esperado[$p] -Because "contagem de '$id' em $p"
        }
    }
}

Describe 'ADR 0034 - helpers sem dependencia de idioma (BCK-071)' {

    BeforeAll {
        $raiz = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
        Import-Module (Join-Path $raiz 'modules/WbaToolkit.Core/WbaToolkit.Core.psd1')               -Force -ErrorAction Stop
        Import-Module (Join-Path $raiz 'modules/WbaToolkit.Maintenance/WbaToolkit.Maintenance.psd1') -Force -ErrorAction Stop

        # Carrega uma funcao definida dentro de um script, sem executar o script.
        function script:Import-ScriptFunction([string]$ScriptPath, [string[]]$Name) {
            $tokens = $null; $erros = $null
            $ast = [System.Management.Automation.Language.Parser]::ParseFile($ScriptPath, [ref]$tokens, [ref]$erros)
            foreach ($n in $Name) {
                $fn = $ast.Find({ param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq $n }, $true)
                if (-not $fn) { throw "Funcao $n nao encontrada em $ScriptPath" }
                . ([scriptblock]::Create(($fn.Extent.Text -replace '^function\s+', 'function script:')))
            }
        }
        $script:raizToolkit = $raiz
    }

    Context 'Test-TimeSourceIsNetworkPeer' {
        It 'Reconhece <Fonte> como par de rede: <Esperado>' -ForEach @(
            @{ Fonte = 'time.windows.com,0x8';                 Esperado = $true }
            @{ Fonte = 'dc01.corp.local';                      Esperado = $true }
            @{ Fonte = 'DC01';                                 Esperado = $true }
            @{ Fonte = '172.20.0.10';                          Esperado = $true }
            @{ Fonte = 'fe80::1%12';                           Esperado = $true }
            @{ Fonte = "pool.ntp.br,0x9`r`n";                  Esperado = $true }
            @{ Fonte = 'Local CMOS Clock';                     Esperado = $false }
            @{ Fonte = 'Free-running System Clock';            Esperado = $false }
            @{ Fonte = 'Relogio CMOS Local';                   Esperado = $false }
            @{ Fonte = 'VM IC Time Synchronization Provider';  Esperado = $false }
            @{ Fonte = '';                                     Esperado = $false }
        ) {
            InModuleScope WbaToolkit.Maintenance -Parameters @{ F = $Fonte; E = $Esperado } {
                param($F, $E)
                Test-TimeSourceIsNetworkPeer -Source $F | Should -Be $E
            }
        }
    }

    Context 'ConvertFrom-WinHttpSetting (proxy WinHTTP pelo registro)' {
        It 'Acesso direto (valor padrao do Windows)' {
            InModuleScope WbaToolkit.Maintenance {
                $bytes = [byte[]](0x18,0,0,0, 0,0,0,0, 1,0,0,0, 0,0,0,0, 0,0,0,0)
                $r = ConvertFrom-WinHttpSetting -Bytes $bytes
                $r.Direct | Should -BeTrue
            }
        }

        It 'Proxy configurado com lista de excecoes' {
            InModuleScope WbaToolkit.Maintenance {
                $proxy  = [System.Text.Encoding]::ASCII.GetBytes('10.0.0.1:8080')
                $bypass = [System.Text.Encoding]::ASCII.GetBytes('<local>')
                $bytes = [byte[]](@(0x28,0,0,0, 0,0,0,0, 3,0,0,0) + [BitConverter]::GetBytes([int]$proxy.Length) + $proxy +
                    [BitConverter]::GetBytes([int]$bypass.Length) + $bypass)
                $r = ConvertFrom-WinHttpSetting -Bytes $bytes
                $r.Direct      | Should -BeFalse
                $r.ProxyServer | Should -Be '10.0.0.1:8080'
                $r.Bypass      | Should -Be '<local>'
            }
        }

        It 'Valor truncado vira indeterminado, sem excecao' {
            InModuleScope WbaToolkit.Maintenance {
                $r = ConvertFrom-WinHttpSetting -Bytes ([byte[]](1, 2, 3))
                $r.Direct | Should -BeNullOrEmpty
                $r.Error  | Should -Not -BeNullOrEmpty
            }
        }

        It 'Test-DropboxProxy decide pelo campo Direct, nao por texto' {
            Mock Get-DropboxProxyConfiguration -ModuleName WbaToolkit.Maintenance {
                [pscustomobject]@{ Direct = $false; ProxyServer = 'proxy:3128'; Bypass = ''; Error = $null }
            }
            InModuleScope WbaToolkit.Maintenance {
                $r = Test-DropboxProxy
                $r.Status  | Should -Be 'AVISO'
                $r.Detalhe | Should -Match 'proxy:3128'
            }
        }
    }

    Context 'Classificacao do sfc pelo CBS.log (diagnosticar-disco-100.ps1)' {
        BeforeAll {
            Import-ScriptFunction -ScriptPath (Join-Path $script:raizToolkit 'scripts/diagnosticar-disco-100.ps1') -Name 'Get-HD100SfcClassification'
            $script:agora = Get-Date
            function script:New-CbsLine([datetime]$Data, [string]$Texto) {
                '{0}, Info                  CSI    00000001 {1}' -f $Data.ToString('yyyy-MM-dd HH:mm:ss', [System.Globalization.CultureInfo]::InvariantCulture), $Texto
            }
        }

        It '<Caso>' -ForEach @(
            @{ Caso = 'Sem violacao';         Linhas = @('[SR] Verifying 100 components', '[SR] Verify complete');                                     Esperado = 'Sem violacao de integridade.' }
            @{ Caso = 'Reparado';             Linhas = @('[SR] Repairing corrupted file \??\C:\Windows\a.dll', '[SR] Repair complete');                Esperado = 'Arquivos corrompidos reparados.' }
            @{ Caso = 'Nao reparado';         Linhas = @('[SR] Repairing corrupted file x', '[SR] Cannot repair member file [l:10]"a.dll"');           Esperado = 'Arquivos corrompidos nao reparados.' }
            @{ Caso = 'Sem linhas [SR]';      Linhas = @('TI: --- Initializing Trusted Installer ---');                                                Esperado = 'SFC nao conseguiu executar.' }
        ) {
            $log = Join-Path $TestDrive ("cbs_{0}.log" -f [guid]::NewGuid().ToString('N'))
            $conteudo = @((New-CbsLine -Data $script:agora.AddDays(-2) -Texto '[SR] Cannot repair member file antigo')) +
                @($Linhas | ForEach-Object { New-CbsLine -Data $script:agora -Texto $_ })
            [System.IO.File]::WriteAllLines($log, [string[]]$conteudo)
            Get-HD100SfcClassification -CbsLogPath $log -Since $script:agora | Should -Be $Esperado
        }

        It 'CBS.log ausente: nao conseguiu executar' {
            Get-HD100SfcClassification -CbsLogPath (Join-Path $TestDrive 'nao-existe.log') -Since (Get-Date) |
                Should -Be 'SFC nao conseguiu executar.'
        }
    }

    Context 'Acesso remoto: grupo de RDP e edicao Home (configurar-acesso-remoto.ps1)' {
        BeforeAll {
            Import-ScriptFunction -ScriptPath (Join-Path $script:raizToolkit 'scripts/configurar-acesso-remoto.ps1') -Name 'Invoke-RdpOptionalQuery', 'Get-RdpGroup', 'Test-RdpSupport'
        }

        It 'Grupo de RDP so pelo SID S-1-5-32-555, qualquer que seja o nome' {
            Mock Get-LocalGroup {
                [pscustomobject]@{ Name = 'Usuarios da area de trabalho remota'; SID = 'S-1-5-32-555' }
                [pscustomobject]@{ Name = 'Remote Desktop Fake'; SID = 'S-1-5-21-1-2-3-1010' }
            }
            (Get-RdpGroup).SID | Should -Be 'S-1-5-32-555'
        }

        It 'Sem o SID, nao cai para busca por nome' {
            Mock Get-LocalGroup { [pscustomobject]@{ Name = 'Remote Desktop Users'; SID = 'S-1-5-21-1-2-3-1010' } }
            Get-RdpGroup | Should -BeNullOrEmpty
        }

        It 'EditionID <Edicao>: suporta RDP = <Esperado>' -ForEach @(
            @{ Edicao = 'Core';             Esperado = $false }
            @{ Edicao = 'CoreSingleLanguage'; Esperado = $false }
            @{ Edicao = 'Professional';     Esperado = $true }
            @{ Edicao = 'Enterprise';       Esperado = $true }
        ) {
            $ed = $Edicao
            Mock Get-ItemProperty { [pscustomobject]@{ EditionID = $ed } } -ParameterFilter { $Name -eq 'EditionID' }
            Test-RdpSupport | Should -Be $Esperado
        }
    }

    Context 'Vídeo genérico pelo INF (diagnosticar-grafico.ps1)' {
        It 'O script compara InfFilename com display.inf e coleta InfFilename' {
            $texto = [System.IO.File]::ReadAllText((Join-Path $script:raizToolkit 'scripts/diagnosticar-grafico.ps1'))
            $texto | Should -Match "\[string\]\`$infProp\.Value -eq 'display\.inf'"
            $texto | Should -Match 'InfFilename = \[string\]\$gpu\.InfFilename'
        }
    }
}
