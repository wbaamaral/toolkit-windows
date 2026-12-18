#requires -version 5.1

if ($env:OS -ne 'Windows_NT') {
    Describe 'WbaToolkit.Maintenance - sysprep em VM - requisito de plataforma' {
        It 'Ignorado fora do Windows: requer Registro, CIM e AppX' -Skip { }
    }
    return
}

Describe 'WbaToolkit.Maintenance - sysprep para generalizar VM (BCK-072)' {

    BeforeAll {
        $toolkitRoot = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
        Import-Module (Join-Path $toolkitRoot 'modules/WbaToolkit.Core/WbaToolkit.Core.psd1')               -Force -ErrorAction Stop
        Import-Module (Join-Path $toolkitRoot 'modules/WbaToolkit.Maintenance/WbaToolkit.Maintenance.psd1') -Force -ErrorAction Stop
        $script:scriptPath = Join-Path $toolkitRoot 'scripts/preparar-imagem-windows.ps1'
    }

    Context 'Get-SysprepSystemStateIssue' {
        BeforeEach {
            # Estado limpo: nada de chave de upgrade/reinicio, sem BitLocker e SysprepStatus normal.
            Mock -CommandName 'Test-Path' -ModuleName 'WbaToolkit.Maintenance' -MockWith { $false }
            Mock -CommandName 'Get-CimInstance' -ModuleName 'WbaToolkit.Maintenance' -MockWith {
                [pscustomobject]@{ DriveLetter = 'C:'; ConversionStatus = 0; ProtectionStatus = 0 }
            }
            Mock -CommandName 'Get-ItemProperty' -ModuleName 'WbaToolkit.Maintenance' -MockWith {
                [pscustomobject]@{ GeneralizationState = 7 }
            } -ParameterFilter { $LiteralPath -like '*SysprepStatus' }
            Mock -CommandName 'Get-ItemProperty' -ModuleName 'WbaToolkit.Maintenance' -MockWith {
                [pscustomobject]@{ BootExecute = 'autocheck autochk *' }
            } -ParameterFilter { $LiteralPath -like '*Session Manager' }
        }

        It 'Sistema limpo nao gera condicao' {
            InModuleScope WbaToolkit.Maintenance {
                @(Get-SysprepSystemStateIssue).Count | Should -Be 0
            }
        }

        It 'BitLocker ligado no volume do sistema e erro' {
            Mock -CommandName 'Get-CimInstance' -ModuleName 'WbaToolkit.Maintenance' -MockWith {
                [pscustomobject]@{ DriveLetter = 'C:'; ConversionStatus = 1; ProtectionStatus = 1 }
            }
            InModuleScope WbaToolkit.Maintenance {
                $r = @(Get-SysprepSystemStateIssue)
                $r.Count       | Should -Be 1
                $r[0].Check    | Should -Be 'BitLocker'
                $r[0].Severity | Should -Be 'Error'
                $r[0].Message  | Should -Match 'manage-bde -off'
            }
        }

        It 'Criptografia de dispositivo aguardando ativacao (criptografado, protecao desligada) tambem e erro' {
            Mock -CommandName 'Get-CimInstance' -ModuleName 'WbaToolkit.Maintenance' -MockWith {
                [pscustomobject]@{ DriveLetter = 'C:'; ConversionStatus = 1; ProtectionStatus = 0 }
            }
            InModuleScope WbaToolkit.Maintenance {
                $r = @(Get-SysprepSystemStateIssue)
                $r[0].Check    | Should -Be 'BitLocker'
                $r[0].Severity | Should -Be 'Error'
            }
        }

        It 'Consulta o volume do SystemDrive no namespace do BitLocker' {
            InModuleScope WbaToolkit.Maintenance {
                $null = Get-SysprepSystemStateIssue
                Should -Invoke -CommandName 'Get-CimInstance' -Times 1 -Exactly -ParameterFilter {
                    $Namespace -eq 'root/cimv2/Security/MicrosoftVolumeEncryption' -and
                    $ClassName -eq 'Win32_EncryptableVolume' -and
                    $Filter -eq "DriveLetter='$env:SystemDrive'"
                }
            }
        }

        It 'Falha ao consultar o BitLocker vira aviso, nao erro' {
            Mock -CommandName 'Get-CimInstance' -ModuleName 'WbaToolkit.Maintenance' -MockWith { throw 'Acesso negado' }
            InModuleScope WbaToolkit.Maintenance {
                $r = @(Get-SysprepSystemStateIssue)
                $r[0].Check    | Should -Be 'BitLocker'
                $r[0].Severity | Should -Be 'Warning'
                $r[0].Message  | Should -Match 'manage-bde -status'
            }
        }

        It 'Instalacao atualizada (chave Setup\Upgrade) e erro' {
            Mock -CommandName 'Test-Path' -ModuleName 'WbaToolkit.Maintenance' -MockWith { $true } `
                -ParameterFilter { $LiteralPath -eq 'HKLM:\SYSTEM\Setup\Upgrade' }
            InModuleScope WbaToolkit.Maintenance {
                $r = @(Get-SysprepSystemStateIssue)
                $r.Count       | Should -Be 1
                $r[0].Check    | Should -Be 'Upgrade'
                $r[0].Severity | Should -Be 'Error'
            }
        }

        It 'Reinicio pendente do servicing (CBS) e erro' {
            Mock -CommandName 'Test-Path' -ModuleName 'WbaToolkit.Maintenance' -MockWith { $true } `
                -ParameterFilter { $LiteralPath -like '*Component Based Servicing\RebootPending' }
            InModuleScope WbaToolkit.Maintenance {
                $r = @(Get-SysprepSystemStateIssue)
                $r.Count       | Should -Be 1
                $r[0].Check    | Should -Be 'RebootPending'
                $r[0].Severity | Should -Be 'Error'
                $r[0].Message  | Should -Match 'CBS'
            }
        }

        It 'Reinicio exigido pelo Windows Update e erro' {
            Mock -CommandName 'Test-Path' -ModuleName 'WbaToolkit.Maintenance' -MockWith { $true } `
                -ParameterFilter { $LiteralPath -like '*WindowsUpdate\Auto Update\RebootRequired' }
            InModuleScope WbaToolkit.Maintenance {
                $r = @(Get-SysprepSystemStateIssue)
                $r[0].Check    | Should -Be 'RebootPending'
                $r[0].Severity | Should -Be 'Error'
                $r[0].Message  | Should -Match 'Windows Update'
            }
        }

        It 'Renomeacoes de arquivo pendentes sao apenas aviso' {
            Mock -CommandName 'Get-ItemProperty' -ModuleName 'WbaToolkit.Maintenance' -MockWith {
                [pscustomobject]@{ PendingFileRenameOperations = @('\??\C:\temp\a.dll', '') }
            } -ParameterFilter { $LiteralPath -like '*Session Manager' }
            InModuleScope WbaToolkit.Maintenance {
                $r = @(Get-SysprepSystemStateIssue)
                $r.Count       | Should -Be 1
                $r[0].Severity | Should -Be 'Warning'
                $r[0].Message  | Should -Match 'PendingFileRenameOperations'
            }
        }

        It 'GeneralizationState diferente de 7 e aviso de estado incompleto' {
            Mock -CommandName 'Get-ItemProperty' -ModuleName 'WbaToolkit.Maintenance' -MockWith {
                [pscustomobject]@{ GeneralizationState = 4 }
            } -ParameterFilter { $LiteralPath -like '*SysprepStatus' }
            InModuleScope WbaToolkit.Maintenance {
                $r = @(Get-SysprepSystemStateIssue)
                $r.Count       | Should -Be 1
                $r[0].Check    | Should -Be 'SysprepStatus'
                $r[0].Severity | Should -Be 'Warning'
            }
        }
    }

    Context 'Test-SysprepEnvironment com estado do sistema' {
        BeforeEach {
            Mock -CommandName 'Get-SysprepAppxProvisioningIssue' -ModuleName 'WbaToolkit.Maintenance' -MockWith { @() }
            Mock -CommandName 'Get-SysprepGroupPolicyEvidence' -ModuleName 'WbaToolkit.Maintenance' -MockWith { }
        }

        It 'Erro de estado do sistema invalida no modo Block (padrao)' {
            Mock -CommandName 'Get-SysprepSystemStateIssue' -ModuleName 'WbaToolkit.Maintenance' -MockWith {
                [pscustomobject]@{ Check = 'BitLocker'; Severity = 'Error'; Message = 'BitLocker ativo no volume C:' }
            }
            $r = Test-SysprepEnvironment
            $r.IsValid                  | Should -BeFalse
            $r.Errors                   | Should -Contain 'BitLocker ativo no volume C:'
            $r.SystemStateIssues.Count  | Should -Be 1
        }

        It 'Com SystemStatePolicy Warn o erro vira aviso' {
            Mock -CommandName 'Get-SysprepSystemStateIssue' -ModuleName 'WbaToolkit.Maintenance' -MockWith {
                [pscustomobject]@{ Check = 'BitLocker'; Severity = 'Error'; Message = 'BitLocker ativo no volume C:' }
            }
            $r = Test-SysprepEnvironment -SystemStatePolicy Warn
            $r.Errors   | Should -Not -Contain 'BitLocker ativo no volume C:'
            $r.Warnings | Should -Contain 'BitLocker ativo no volume C:'
        }

        It 'Aviso de estado do sistema nunca invalida' {
            Mock -CommandName 'Get-SysprepSystemStateIssue' -ModuleName 'WbaToolkit.Maintenance' -MockWith {
                [pscustomobject]@{ Check = 'SysprepStatus'; Severity = 'Warning'; Message = 'Estado incompleto' }
            }
            $r = Test-SysprepEnvironment
            $r.Errors   | Should -Not -Contain 'Estado incompleto'
            $r.Warnings | Should -Contain 'Estado incompleto'
        }

        It 'Generalizacao anterior nao bloqueia mais (clone de template pode ser generalizado de novo)' {
            Mock -CommandName 'Get-SysprepSystemStateIssue' -ModuleName 'WbaToolkit.Maintenance' -MockWith { }
            $r = Test-SysprepEnvironment
            ($r.Errors -join ' ') | Should -Not -Match 'ja passou por sysprep'
            $r.SystemStateIssues.Count | Should -Be 0
        }
    }

    Context 'Get-SysprepAppxProvisioningIssue - app da imagem atualizado pela Store' {
        BeforeEach {
            Mock -CommandName 'Get-Service' -ModuleName 'WbaToolkit.Maintenance' -MockWith {
                [pscustomobject]@{ Status = 'Running'; StartType = 'Manual' }
            } -ParameterFilter { $Name -eq 'AppXSvc' }
            Mock -CommandName 'Get-AppxProvisionedPackage' -ModuleName 'WbaToolkit.Maintenance' -MockWith {
                [pscustomobject]@{ DisplayName = 'Microsoft.WindowsCalculator'; Version = '10.1906.55.0' }
            }
        }

        It 'Versao mais nova que a provisionada, instalada para usuario real, e bloqueador' {
            Mock -CommandName 'Get-AppxPackage' -ModuleName 'WbaToolkit.Maintenance' -MockWith {
                [pscustomobject]@{
                    Name                   = 'Microsoft.WindowsCalculator'
                    PackageFullName        = 'Microsoft.WindowsCalculator_11.2405.2.0_x64__8wekyb3d8bbwe'
                    Version                = '11.2405.2.0'
                    Architecture           = 'X64'
                    Publisher              = 'CN=Microsoft'
                    PackageUserInformation = @([pscustomobject]@{ UserSecurityId = 'S-1-5-21-1-2-3-1001'; PackageUserInstallState = 'Installed' })
                }
            }
            InModuleScope WbaToolkit.Maintenance {
                $r = @(Get-SysprepAppxProvisioningIssue)
                $r.Count              | Should -Be 1
                $r[0].Severity        | Should -Be 'Blocker'
                $r[0].Reason          | Should -Be 'UpdatedForUserButProvisionedOlder'
                $r[0].PackageFullName | Should -Be 'Microsoft.WindowsCalculator_11.2405.2.0_x64__8wekyb3d8bbwe'
            }
        }

        It 'Mesma versao da provisionada nao e bloqueador' {
            Mock -CommandName 'Get-AppxPackage' -ModuleName 'WbaToolkit.Maintenance' -MockWith {
                [pscustomobject]@{
                    Name                   = 'Microsoft.WindowsCalculator'
                    PackageFullName        = 'Microsoft.WindowsCalculator_10.1906.55.0_x64__8wekyb3d8bbwe'
                    Version                = '10.1906.55.0'
                    Architecture           = 'X64'
                    Publisher              = 'CN=Microsoft'
                    PackageUserInformation = @([pscustomobject]@{ UserSecurityId = 'S-1-5-21-1-2-3-1001'; PackageUserInstallState = 'Installed' })
                }
            }
            InModuleScope WbaToolkit.Maintenance {
                @(Get-SysprepAppxProvisioningIssue -IncludeWarnings).Count | Should -Be 0
            }
        }

        It 'Com versao antiga e nova instaladas, so a nova e apontada' {
            Mock -CommandName 'Get-AppxPackage' -ModuleName 'WbaToolkit.Maintenance' -MockWith {
                [pscustomobject]@{
                    Name                   = 'Microsoft.WindowsCalculator'
                    PackageFullName        = 'Microsoft.WindowsCalculator_10.1906.55.0_x64__8wekyb3d8bbwe'
                    Version                = '10.1906.55.0'
                    Architecture           = 'X64'
                    Publisher              = 'CN=Microsoft'
                    PackageUserInformation = @([pscustomobject]@{ UserSecurityId = 'S-1-5-21-1-2-3-1002'; PackageUserInstallState = 'Installed' })
                }
                [pscustomobject]@{
                    Name                   = 'Microsoft.WindowsCalculator'
                    PackageFullName        = 'Microsoft.WindowsCalculator_11.2405.2.0_x64__8wekyb3d8bbwe'
                    Version                = '11.2405.2.0'
                    Architecture           = 'X64'
                    Publisher              = 'CN=Microsoft'
                    PackageUserInformation = @([pscustomobject]@{ UserSecurityId = 'S-1-5-21-1-2-3-1001'; PackageUserInstallState = 'Installed' })
                }
            }
            InModuleScope WbaToolkit.Maintenance {
                $r = @(Get-SysprepAppxProvisioningIssue)
                $r.Count              | Should -Be 1
                $r[0].PackageFullName | Should -Match '11\.2405'
                $r[0].Users           | Should -Be @('S-1-5-21-1-2-3-1001')
            }
        }

        It 'Framework atualizado continua so como aviso' {
            Mock -CommandName 'Get-AppxProvisionedPackage' -ModuleName 'WbaToolkit.Maintenance' -MockWith {
                [pscustomobject]@{ DisplayName = 'Microsoft.VCLibs.140.00'; Version = '14.0.30035.0' }
            }
            Mock -CommandName 'Get-AppxPackage' -ModuleName 'WbaToolkit.Maintenance' -MockWith {
                [pscustomobject]@{
                    Name                   = 'Microsoft.VCLibs.140.00'
                    PackageFullName        = 'Microsoft.VCLibs.140.00_14.0.33519.0_x64__8wekyb3d8bbwe'
                    Version                = '14.0.33519.0'
                    Architecture           = 'X64'
                    Publisher              = 'CN=Microsoft'
                    IsFramework            = $true
                    PackageUserInformation = @([pscustomobject]@{ UserSecurityId = 'S-1-5-21-1-2-3-1001'; PackageUserInstallState = 'Installed' })
                }
            }
            InModuleScope WbaToolkit.Maintenance {
                @(Get-SysprepAppxProvisioningIssue).Count | Should -Be 0
                $r = @(Get-SysprepAppxProvisioningIssue -IncludeWarnings)
                $r[0].Severity | Should -Be 'Warning'
            }
        }

        It 'Versao provisionada ilegivel nao gera bloqueador falso' {
            Mock -CommandName 'Get-AppxProvisionedPackage' -ModuleName 'WbaToolkit.Maintenance' -MockWith {
                [pscustomobject]@{ DisplayName = 'Microsoft.WindowsCalculator' }
            }
            Mock -CommandName 'Get-AppxPackage' -ModuleName 'WbaToolkit.Maintenance' -MockWith {
                [pscustomobject]@{
                    Name                   = 'Microsoft.WindowsCalculator'
                    PackageFullName        = 'Microsoft.WindowsCalculator_11.2405.2.0_x64__8wekyb3d8bbwe'
                    Version                = '11.2405.2.0'
                    Architecture           = 'X64'
                    Publisher              = 'CN=Microsoft'
                    PackageUserInformation = @([pscustomobject]@{ UserSecurityId = 'S-1-5-21-1-2-3-1001'; PackageUserInstallState = 'Installed' })
                }
            }
            InModuleScope WbaToolkit.Maintenance {
                @(Get-SysprepAppxProvisioningIssue -IncludeWarnings).Count | Should -Be 0
            }
        }
    }

    Context 'Invoke-SysprepGeneralize' {
        It 'Executa com /quiet, aguarda e devolve o codigo de saida' {
            Mock -CommandName 'Start-Process' -ModuleName 'WbaToolkit.Maintenance' -MockWith {
                [pscustomobject]@{ ExitCode = 31 }
            }
            InModuleScope WbaToolkit.Maintenance {
                Invoke-SysprepGeneralize -SysprepPath 'C:\fake\sysprep.exe' -Confirm:$false | Should -Be 31
                Should -Invoke -CommandName 'Start-Process' -Times 1 -Exactly -ParameterFilter {
                    $FilePath -eq 'C:\fake\sysprep.exe' -and
                    $ArgumentList -eq '/oobe /generalize /shutdown /quiet' -and
                    $Wait -and $PassThru
                }
            }
        }

        It 'Com -WhatIf nao executa o sysprep' {
            Mock -CommandName 'Start-Process' -ModuleName 'WbaToolkit.Maintenance' -MockWith { throw 'nao deveria executar' }
            InModuleScope WbaToolkit.Maintenance {
                Invoke-SysprepGeneralize -SysprepPath 'C:\fake\sysprep.exe' -WhatIf | Should -Be 0
                Should -Invoke -CommandName 'Start-Process' -Times 0 -Exactly
            }
        }
    }

    Context 'Move-SysprepSessionArtifact' {
        BeforeEach {
            $raiz = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
            $sessaoPath = Join-Path $raiz 'Relatorios\preparar-imagem\20261128_100000'
            $logs    = Join-Path $sessaoPath 'logs'
            $backups = Join-Path $sessaoPath 'backups'
            New-Item -ItemType Directory -Path $logs, $backups -Force | Out-Null
            Set-Content -LiteralPath (Join-Path $logs 'preparar-imagem.log') -Value 'log'
            Set-Content -LiteralPath (Join-Path $sessaoPath 'relatorio-preparacao-imagem.json') -Value '{}'
            Set-Content -LiteralPath (Join-Path $backups 'NTUSER.DAT.bak') -Value 'hive'
            Set-Content -LiteralPath (Join-Path $backups 'politicas-microsoft.reg') -Value 'reg'
            $script:sessao = [pscustomobject]@{
                StartedAt   = Get-Date
                Mode        = 'Preparacao'
                ReportsRoot = Join-Path $raiz 'Relatorios'
                Path        = $sessaoPath
                LogsPath    = $logs
                BackupsPath = $backups
            }
            $script:destinoRaiz = Join-Path $raiz 'compartilhamento'
        }

        It 'Sem copia: remove so os backups e mantem relatorio e log' {
            $sessao = $script:sessao
            $r = InModuleScope WbaToolkit.Maintenance -Parameters @{ S = $sessao } {
                param($S) Move-SysprepSessionArtifact -Session $S -Confirm:$false
            }
            Test-Path -LiteralPath $sessao.BackupsPath | Should -BeFalse
            Test-Path -LiteralPath (Join-Path $sessao.LogsPath 'preparar-imagem.log') | Should -BeTrue
            Test-Path -LiteralPath (Join-Path $sessao.Path 'relatorio-preparacao-imagem.json') | Should -BeTrue
            $r.CopiedTo        | Should -BeNullOrEmpty
            $r.RemovedPaths    | Should -Be @($sessao.BackupsPath)
            $r.Session.Path    | Should -Be $sessao.Path
        }

        It 'Com -KeepInImage nao remove nada' {
            $sessao = $script:sessao
            $r = InModuleScope WbaToolkit.Maintenance -Parameters @{ S = $sessao } {
                param($S) Move-SysprepSessionArtifact -Session $S -KeepInImage -Confirm:$false
            }
            Test-Path -LiteralPath (Join-Path $sessao.BackupsPath 'NTUSER.DAT.bak') | Should -BeTrue
            @($r.RemovedPaths).Count | Should -Be 0
        }

        It 'Com copia: copia tudo para fora, remove a sessao local e redireciona os caminhos' {
            $sessao = $script:sessao
            $destinoRaiz = $script:destinoRaiz
            $r = InModuleScope WbaToolkit.Maintenance -Parameters @{ S = $sessao; D = $destinoRaiz } {
                param($S, $D) Move-SysprepSessionArtifact -Session $S -CopyTo $D -Confirm:$false
            }
            $esperado = Join-Path $destinoRaiz "$($env:COMPUTERNAME)_20261128_100000"
            $r.CopiedTo | Should -Be $esperado
            Test-Path -LiteralPath (Join-Path $esperado 'backups\NTUSER.DAT.bak')    | Should -BeTrue
            Test-Path -LiteralPath (Join-Path $esperado 'logs\preparar-imagem.log')  | Should -BeTrue
            Test-Path -LiteralPath (Join-Path $esperado 'relatorio-preparacao-imagem.json') | Should -BeTrue
            Test-Path -LiteralPath $sessao.Path | Should -BeFalse
            $r.Session.Path        | Should -Be $esperado
            $r.Session.LogsPath    | Should -Be (Join-Path $esperado 'logs')
            $r.Session.BackupsPath | Should -Be (Join-Path $esperado 'backups')
            $r.Session.ReportsRoot | Should -Be $sessao.ReportsRoot
        }

        It 'Com copia e -KeepInImage: copia e mantem a sessao local' {
            $sessao = $script:sessao
            $destinoRaiz = $script:destinoRaiz
            $r = InModuleScope WbaToolkit.Maintenance -Parameters @{ S = $sessao; D = $destinoRaiz } {
                param($S, $D) Move-SysprepSessionArtifact -Session $S -CopyTo $D -KeepInImage -Confirm:$false
            }
            $r.CopiedTo | Should -Not -BeNullOrEmpty
            Test-Path -LiteralPath (Join-Path $sessao.BackupsPath 'NTUSER.DAT.bak') | Should -BeTrue
            $r.Session.Path | Should -Be $sessao.Path
        }

        It 'Falha na copia lanca excecao antes de remover qualquer coisa' {
            $sessao = $script:sessao
            $destinoRaiz = $script:destinoRaiz
            Mock -CommandName 'Copy-Item' -ModuleName 'WbaToolkit.Maintenance' -MockWith { throw 'destino inacessivel' }
            {
                InModuleScope WbaToolkit.Maintenance -Parameters @{ S = $sessao; D = $destinoRaiz } {
                    param($S, $D) Move-SysprepSessionArtifact -Session $S -CopyTo $D -Confirm:$false
                }
            } | Should -Throw '*destino inacessivel*'
            Test-Path -LiteralPath (Join-Path $sessao.BackupsPath 'NTUSER.DAT.bak') | Should -BeTrue
            Test-Path -LiteralPath $sessao.Path | Should -BeTrue
        }
    }

    Context 'Remove-SysprepUpgradeMarker (BCK-075, BCK-078)' {
        BeforeEach {
            $script:backupDir = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
            Mock -CommandName 'Test-Path' -ModuleName 'WbaToolkit.Maintenance' -MockWith { $true } `
                -ParameterFilter { $LiteralPath -eq 'HKLM:\SYSTEM\Setup\Upgrade' }
            Mock -CommandName 'Remove-Item' -ModuleName 'WbaToolkit.Maintenance' -MockWith { } `
                -ParameterFilter { $LiteralPath -eq 'HKLM:\SYSTEM\Setup\Upgrade' }
            # reg export grava o arquivo de verdade no TestDrive (o teste confere o backup).
            Mock -CommandName 'Invoke-ExternalCommand' -ModuleName 'WbaToolkit.Maintenance' -MockWith {
                Set-Content -LiteralPath $ArgumentList[2] -Value 'Windows Registry Editor Version 5.00'
                [pscustomobject]@{ ExitCode = 0; Output = 'A operacao foi concluida com exito.' }
            }
        }

        It 'Chave ausente: nada a fazer, sem backup' {
            Mock -CommandName 'Test-Path' -ModuleName 'WbaToolkit.Maintenance' -MockWith { $false } `
                -ParameterFilter { $LiteralPath -eq 'HKLM:\SYSTEM\Setup\Upgrade' }
            $dir = $script:backupDir
            $r = InModuleScope WbaToolkit.Maintenance -Parameters @{ Dir = $dir } {
                param($Dir) Remove-SysprepUpgradeMarker -BackupDirectory $Dir -Confirm:$false
            }
            $r.Status | Should -Be 'Ausente'
            Should -Invoke -CommandName 'Invoke-ExternalCommand' -ModuleName 'WbaToolkit.Maintenance' -Times 0 -Exactly
        }

        It 'Exporta antes e remove a chave' {
            $dir = $script:backupDir
            $r = InModuleScope WbaToolkit.Maintenance -Parameters @{ Dir = $dir } {
                param($Dir) Remove-SysprepUpgradeMarker -BackupDirectory $Dir -Confirm:$false
            }
            $r.Status | Should -Be 'Removido'
            $r.BackupPath | Should -Be (Join-Path $dir 'setup-upgrade.reg')
            Test-Path -LiteralPath $r.BackupPath -PathType Leaf | Should -BeTrue
            Should -Invoke -CommandName 'Remove-Item' -ModuleName 'WbaToolkit.Maintenance' -Times 1 -Exactly `
                -ParameterFilter { $LiteralPath -eq 'HKLM:\SYSTEM\Setup\Upgrade' }
        }

        It 'Sem backup nao remove' {
            Mock -CommandName 'Invoke-ExternalCommand' -ModuleName 'WbaToolkit.Maintenance' -MockWith {
                [pscustomobject]@{ ExitCode = 1; Output = 'Acesso negado.' }
            }
            $dir = $script:backupDir
            $r = InModuleScope WbaToolkit.Maintenance -Parameters @{ Dir = $dir } {
                param($Dir) Remove-SysprepUpgradeMarker -BackupDirectory $Dir -Confirm:$false
            }
            $r.Status | Should -Be 'FalhaBackup'
            $r.Error | Should -Match 'codigo 1'
            Should -Invoke -CommandName 'Remove-Item' -ModuleName 'WbaToolkit.Maintenance' -Times 0 -Exactly
        }

        It 'Falha na remocao vira resultado, nao excecao' {
            Mock -CommandName 'Remove-Item' -ModuleName 'WbaToolkit.Maintenance' -MockWith { throw 'Acesso ao registro negado' } `
                -ParameterFilter { $LiteralPath -eq 'HKLM:\SYSTEM\Setup\Upgrade' }
            $dir = $script:backupDir
            $r = InModuleScope WbaToolkit.Maintenance -Parameters @{ Dir = $dir } {
                param($Dir) Remove-SysprepUpgradeMarker -BackupDirectory $Dir -Confirm:$false
            }
            $r.Status | Should -Be 'FalhaRemocao'
            $r.Error | Should -Match 'Acesso ao registro negado'
        }

        It 'Com -WhatIf nao exporta nem remove' {
            $dir = $script:backupDir
            $r = InModuleScope WbaToolkit.Maintenance -Parameters @{ Dir = $dir } {
                param($Dir) Remove-SysprepUpgradeMarker -BackupDirectory $Dir -WhatIf
            }
            $r.Status | Should -Be 'Simulado'
            Should -Invoke -CommandName 'Invoke-ExternalCommand' -ModuleName 'WbaToolkit.Maintenance' -Times 0 -Exactly
            Should -Invoke -CommandName 'Remove-Item' -ModuleName 'WbaToolkit.Maintenance' -Times 0 -Exactly
        }
    }

    Context 'Invoke-SysprepReservedStorageRelease (BCK-077, BCK-078)' {
        BeforeEach {
            $script:systemRootAnterior = $env:SystemRoot
            $env:SystemRoot = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
            $script:cache = Join-Path $env:SystemRoot 'SoftwareDistribution\Download'
            New-Item -ItemType Directory -Path (Join-Path $script:cache 'pasta') -Force | Out-Null
            Set-Content -LiteralPath (Join-Path $script:cache 'a.cab') -Value 'x'
            Set-Content -LiteralPath (Join-Path $script:cache 'pasta\b.esd') -Value 'y'
            $script:backupDir = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))

            $chave = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\ReserveManager'
            Mock -CommandName 'Test-Path' -ModuleName 'WbaToolkit.Maintenance' -MockWith { $false } `
                -ParameterFilter { $LiteralPath -eq 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\ReserveManager' }
            Mock -CommandName 'New-Item' -ModuleName 'WbaToolkit.Maintenance' -MockWith { } `
                -ParameterFilter { $Path -eq 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\ReserveManager' }
            Mock -CommandName 'Set-ItemProperty' -ModuleName 'WbaToolkit.Maintenance' -MockWith { }
            Mock -CommandName 'Invoke-ComponentStoreCleanup' -ModuleName 'WbaToolkit.Maintenance' -MockWith {
                [pscustomobject]@{ Level = 'Standard'; ExitCode = 0; Success = $true }
            }
            Mock -CommandName 'Stop-Service' -ModuleName 'WbaToolkit.Maintenance' -MockWith { }
            Mock -CommandName 'Start-Service' -ModuleName 'WbaToolkit.Maintenance' -MockWith { }
        }

        AfterEach {
            $env:SystemRoot = $script:systemRootAnterior
        }

        It 'Todos os passos certos: sucesso, chave gravada e cache vazio' {
            $dir = $script:backupDir
            $r = InModuleScope WbaToolkit.Maintenance -Parameters @{ Dir = $dir } {
                param($Dir) Invoke-SysprepReservedStorageRelease -BackupDirectory $Dir -Confirm:$false
            }
            $r.Success | Should -BeTrue
            @(Get-ChildItem -LiteralPath $script:cache -Force).Count | Should -Be 0
            Should -Invoke -CommandName 'Set-ItemProperty' -ModuleName 'WbaToolkit.Maintenance' -Times 1 -Exactly -ParameterFilter {
                $Name -eq 'ShippedWithReserves' -and $Value -eq 0
            }
            Should -Invoke -CommandName 'Start-Service' -ModuleName 'WbaToolkit.Maintenance' -Times 2 -Exactly
        }

        It 'Falha ao gravar a chave nao e informada como sucesso' {
            Mock -CommandName 'Set-ItemProperty' -ModuleName 'WbaToolkit.Maintenance' -MockWith { throw 'Acesso negado' }
            $dir = $script:backupDir
            $r = InModuleScope WbaToolkit.Maintenance -Parameters @{ Dir = $dir } {
                param($Dir) Invoke-SysprepReservedStorageRelease -BackupDirectory $Dir -Confirm:$false
            }
            $r.Success | Should -BeFalse
            ($r.Steps | Where-Object Passo -eq 'Chave').Sucesso | Should -BeFalse
            ($r.Steps | Where-Object Passo -eq 'Chave').Detalhe | Should -Match 'Acesso negado'
            Should -Invoke -CommandName 'Invoke-ComponentStoreCleanup' -ModuleName 'WbaToolkit.Maintenance' -Times 1 -Exactly
        }

        It 'Falha do DISM torna o resultado falho' {
            Mock -CommandName 'Invoke-ComponentStoreCleanup' -ModuleName 'WbaToolkit.Maintenance' -MockWith {
                [pscustomobject]@{ Level = 'Standard'; ExitCode = 1726; Success = $false }
            }
            $dir = $script:backupDir
            $r = InModuleScope WbaToolkit.Maintenance -Parameters @{ Dir = $dir } {
                param($Dir) Invoke-SysprepReservedStorageRelease -BackupDirectory $Dir -Confirm:$false
            }
            $r.Success | Should -BeFalse
            ($r.Steps | Where-Object Passo -eq 'Dism').Detalhe | Should -Match '1726'
        }

        It 'Servico que nao para: cache nao e mexido e o passo falha' {
            Mock -CommandName 'Stop-Service' -ModuleName 'WbaToolkit.Maintenance' -MockWith { throw 'servico ocupado' } `
                -ParameterFilter { $Name -eq 'wuauserv' }
            $dir = $script:backupDir
            $r = InModuleScope WbaToolkit.Maintenance -Parameters @{ Dir = $dir } {
                param($Dir) Invoke-SysprepReservedStorageRelease -BackupDirectory $Dir -Confirm:$false
            }
            $r.Success | Should -BeFalse
            ($r.Steps | Where-Object Passo -eq 'Cache').Sucesso | Should -BeFalse
            Test-Path -LiteralPath (Join-Path $script:cache 'a.cab') | Should -BeTrue
        }

        It 'Item preso no cache aparece como falha, os demais sao removidos' {
            Mock -CommandName 'Remove-Item' -ModuleName 'WbaToolkit.Maintenance' -MockWith { throw 'arquivo em uso' } `
                -ParameterFilter { $LiteralPath -like '*a.cab' }
            $dir = $script:backupDir
            $r = InModuleScope WbaToolkit.Maintenance -Parameters @{ Dir = $dir } {
                param($Dir) Invoke-SysprepReservedStorageRelease -BackupDirectory $Dir -Confirm:$false
            }
            $r.Success | Should -BeFalse
            ($r.Steps | Where-Object Passo -eq 'Cache').Detalhe | Should -Match 'a\.cab: arquivo em uso'
            Test-Path -LiteralPath (Join-Path $script:cache 'pasta') | Should -BeFalse
        }
    }

    Context 'Get-SysprepPantherErrorTail (BCK-078)' {
        BeforeEach {
            $script:log = Join-Path $TestDrive ("setuperr-{0}.log" -f [guid]::NewGuid().ToString('N'))
            $utf8Bom = New-Object System.Text.UTF8Encoding($true)
            $script:escrever = {
                param([string]$Caminho, [string[]]$Linhas, [switch]$Anexar)
                $texto = ($Linhas -join "`r`n") + "`r`n"
                if ($Anexar) { [System.IO.File]::AppendAllText($Caminho, $texto, (New-Object System.Text.UTF8Encoding($false))) }
                else { [System.IO.File]::WriteAllText($Caminho, $texto, $utf8Bom) }
            }
        }

        It 'Arquivo ausente: nenhuma linha' {
            InModuleScope WbaToolkit.Maintenance -Parameters @{ Log = $script:log } {
                param($Log) @(Get-SysprepPantherErrorTail -Path $Log -Offset 0).Count | Should -Be 0
            }
        }

        It 'Arquivo sem mudanca: nao repete erro de execucao anterior' {
            & $script:escrever $script:log @('2026-11-29 Error [0x0f0082] erro antigo')
            $tamanho = (Get-Item -LiteralPath $script:log).Length
            InModuleScope WbaToolkit.Maintenance -Parameters @{ Log = $script:log; Tam = $tamanho } {
                param($Log, $Tam) @(Get-SysprepPantherErrorTail -Path $Log -Offset $Tam).Count | Should -Be 0
            }
        }

        It 'Arquivo que cresceu: so as linhas novas' {
            & $script:escrever $script:log @('erro antigo')
            $tamanho = (Get-Item -LiteralPath $script:log).Length
            & $script:escrever $script:log @('Error SYSPRP 0x800F0975 novo', 'linha 2 nova') -Anexar
            $r = InModuleScope WbaToolkit.Maintenance -Parameters @{ Log = $script:log; Tam = $tamanho } {
                param($Log, $Tam) Get-SysprepPantherErrorTail -Path $Log -Offset $Tam
            }
            @($r) | Should -Be @('Error SYSPRP 0x800F0975 novo', 'linha 2 nova')
        }

        It 'Arquivo recriado (menor que antes): considera o arquivo inteiro' {
            & $script:escrever $script:log @('erro recriado')
            $r = InModuleScope WbaToolkit.Maintenance -Parameters @{ Log = $script:log } {
                param($Log) Get-SysprepPantherErrorTail -Path $Log -Offset 100000
            }
            @($r) | Should -Be @('erro recriado')
        }

        It 'Limita as linhas devolvidas as ultimas -Tail' {
            & $script:escrever $script:log @(1..20 | ForEach-Object { "linha $_" })
            $r = InModuleScope WbaToolkit.Maintenance -Parameters @{ Log = $script:log } {
                param($Log) Get-SysprepPantherErrorTail -Path $Log -Offset 0 -Tail 3
            }
            @($r) | Should -Be @('linha 18', 'linha 19', 'linha 20')
        }
    }

    Context 'preparar-imagem-windows.ps1 - ordem antes do sysprep' {
        BeforeAll {
            $script:conteudo = [System.IO.File]::ReadAllText($script:scriptPath)
            $tokens = $null; $erros = $null
            $script:ast = [System.Management.Automation.Language.Parser]::ParseFile($script:scriptPath, [ref]$tokens, [ref]$erros)
            $script:errosParse = $erros
        }

        It 'Script sem erro de sintaxe' {
            @($script:errosParse).Count | Should -Be 0
        }

        It 'Expoe -CopiarRelatorioPara e -ManterArtefatosNaImagem' {
            $nomes = @($script:ast.ParamBlock.Parameters | ForEach-Object { $_.Name.VariablePath.UserPath })
            $nomes | Should -Contain 'CopiarRelatorioPara'
            $nomes | Should -Contain 'ManterArtefatosNaImagem'
        }

        It 'Grava o relatorio e tira os artefatos da imagem antes de chamar o sysprep' {
            $iRelatorio = $script:conteudo.IndexOf('Relatorio gravado antes do sysprep')
            $iArtefatos = $script:conteudo.IndexOf('Move-SysprepSessionArtifact')
            $iSysprep   = $script:conteudo.IndexOf('Invoke-SysprepGeneralize -SysprepPath')
            $iRelatorio | Should -BeGreaterThan 0
            $iArtefatos | Should -BeGreaterThan $iRelatorio
            $iSysprep   | Should -BeGreaterThan $iArtefatos
        }

        It 'Nao chama mais o sysprep.exe direto sem /quiet' {
            $script:conteudo | Should -Not -Match "-ArgumentList '/oobe /generalize /shutdown'"
        }

        It 'Com -SemSysprep o estado do sistema vira aviso' {
            $script:conteudo | Should -Match "if \(\`$SemSysprep\) \{ 'Warn' \} else \{ 'Block' \}"
            $script:conteudo | Should -Match '-SystemStatePolicy \$politicaEstadoSistema'
        }
    }

    Context 'preparar-imagem-windows.ps1 - classificacao do bloqueio (BCK-073)' {
        BeforeAll {
            $script:conteudo = [System.IO.File]::ReadAllText($script:scriptPath)
        }

        It 'Classifica pelo erro nao-Appx, nao pela presenca de SysprepBlockers' {
            # Regra do BCK-073: BloqueadoAppx so quando todos os erros vem da checagem
            # Appx; qualquer outra origem (ex.: instalacao atualizada) e
            # BloqueadoFalhaPreVerificacao.
            @([regex]::Matches($script:conteudo, [regex]::Escape("Where-Object { `$_.Source -ne 'Appx' }"))).Count |
                Should -BeGreaterOrEqual 2
            $script:conteudo | Should -Not -Match 'estadoFalha = if \(\$ambiente\.SysprepBlockers -and'
            $script:conteudo | Should -Not -Match 'sysprepEstado = if \(\$validacaoSysprep\.SysprepBlockers -and'
        }

        It 'Mostra os erros reais da pre-verificacao no console' {
            $script:conteudo | Should -Match 'Write-Fail "  - \$erro"'
        }

        It 'Avisa dos bloqueadores Appx como bloqueio adicional quando a falha e de outra origem' {
            $script:conteudo | Should -Match 'Alem disso, \$\(\$appxRestantes\.Count\) pacote\(s\) Appx precisarao ser resolvidos'
        }

        It 'Relatorio JSON grava Erros e Avisos da validacao' {
            $script:conteudo | Should -Match 'Erros\s+= @\(@\(\$Ambiente\.Errors\) \+ @\(\$ErrosAdicionais\)'
            $script:conteudo | Should -Match 'Avisos\s+= @\(\$Ambiente\.Warnings\)'
        }
    }

    Context 'preparar-imagem-windows.ps1 - remocao explicita de Appx (BCK-074)' {
        BeforeAll {
            $script:conteudo = [System.IO.File]::ReadAllText($script:scriptPath)
            $tokens = $null; $erros = $null
            $script:ast = [System.Management.Automation.Language.Parser]::ParseFile($script:scriptPath, [ref]$tokens, [ref]$erros)
        }

        It 'Expoe -RemoverBloqueadoresAppx no bloco param e na ajuda' {
            $nomes = @($script:ast.ParamBlock.Parameters | ForEach-Object { $_.Name.VariablePath.UserPath })
            $nomes | Should -Contain 'RemoverBloqueadoresAppx'
            $script:conteudo | Should -Match 'RemoverBloqueadoresAppx Remove os bloqueadores Appx detectados'
        }

        It 'Com o switch, a remocao vem antes de -Confirmar e do prompt por pacote' {
            $iSwitch   = $script:conteudo.IndexOf('Remocao autorizada por -RemoverBloqueadoresAppx')
            $iConfirmar = $script:conteudo.IndexOf('Remocao automatica por -Confirmar')
            $iPrompt   = $script:conteudo.IndexOf('Deseja remover?')
            $iSwitch    | Should -BeGreaterThan 0
            $iConfirmar | Should -BeGreaterThan $iSwitch
            $iPrompt    | Should -BeGreaterThan $iConfirmar
        }

        It 'A remocao acontece logo apos a deteccao, antes do bloqueio por pre-verificacao' {
            $iRemocao = $script:conteudo.IndexOf('Remocao autorizada por -RemoverBloqueadoresAppx')
            $iSaida   = $script:conteudo.IndexOf('Pre-verificacao falhou')
            $iSysprep = $script:conteudo.IndexOf('Execucao do sysprep.exe')
            $iRemocao | Should -BeGreaterThan 0
            $iSaida   | Should -BeGreaterThan $iRemocao
            $iSysprep | Should -BeGreaterThan $iRemocao
        }

        It 'Com -ApenasDryRun apenas lista o que seria removido, sem remover' {
            $script:conteudo | Should -Match 'seria removido: \$\(\$bloqueadorRemocao\.PackageFullName\)'
            $script:conteudo | Should -Match 'seria removido \(ApenasDryRun\)'
        }

        It 'Registra cada remocao: log, acumulador e AppxRemovidos no JSON' {
            $script:conteudo | Should -Match '\$appxRemovidos \+= \[pscustomobject\]'
            $script:conteudo | Should -Match 'AppxRemovidos\s+= @\(\$AppxRemovidos\)'
            @([regex]::Matches($script:conteudo, '-AppxRemovidos\s+@\(\$appxRemovidos\)')).Count |
                Should -BeGreaterOrEqual 6
        }

        It 'Sem o switch o prompt por pacote continua sendo o padrao' {
            $script:conteudo | Should -Match 'Read-YesNo'
        }
    }

    Context 'preparar-imagem-windows.ps1 - remocao do marcador de upgrade (BCK-075)' {
        BeforeAll {
            $script:conteudo = [System.IO.File]::ReadAllText($script:scriptPath)
            $tokens = $null; $erros = $null
            $script:ast = [System.Management.Automation.Language.Parser]::ParseFile($script:scriptPath, [ref]$tokens, [ref]$erros)
        }

        It 'Expoe -RemoverMarcadorUpgrade no bloco param e na ajuda' {
            $nomes = @($script:ast.ParamBlock.Parameters | ForEach-Object { $_.Name.VariablePath.UserPath })
            $nomes | Should -Contain 'RemoverMarcadorUpgrade'
            $script:conteudo | Should -Match 'RemoverMarcadorUpgrade Remove a chave HKLM\\SYSTEM\\Setup\\Upgrade'
        }

        It 'Exige Administrador e remove o marcador antes da pre-verificacao (BCK-078)' {
            $iAdmin = $script:conteudo.IndexOf('exigem execucao como Administrador')
            $iPasso = $script:conteudo.IndexOf('Removendo marcador de instalacao atualizada')
            $iFunc  = $script:conteudo.IndexOf('Remove-SysprepUpgradeMarker -BackupDirectory')
            $iPrev  = $script:conteudo.IndexOf('Verificacao de pre-requisitos')
            $iAdmin | Should -BeGreaterThan 0
            $iPasso | Should -BeGreaterThan $iAdmin
            $iFunc  | Should -BeGreaterThan $iPasso
            $iPrev  | Should -BeGreaterThan $iFunc
        }

        It 'Sem backup nao remove e -ApenasDryRun apenas lista' {
            $script:conteudo | Should -Match 'chave mantida para nao remover sem backup'
            $script:conteudo | Should -Match 'seria removido \(ApenasDryRun\): HKLM\\SYSTEM\\Setup\\Upgrade'
        }

        It 'Falha na remocao grava relatorio e encerra com 1 (BCK-078)' {
            $script:conteudo | Should -Match 'Exit-SysprepPreStep "Falha ao remover HKLM\\SYSTEM\\Setup\\Upgrade'
            $script:conteudo | Should -Match "-SysprepEstado\s+'BloqueadoFalhaPreVerificacao'"
        }

        It 'Avisa que o backup sai da imagem sem -CopiarRelatorioPara (BCK-078)' {
            $script:conteudo | Should -Match 'sera apagado com os demais backups da sessao antes do sysprep'
        }
    }

    Context 'preparar-imagem-windows.ps1 - verificacao pos-sysprep (BCK-076, BCK-078)' {
        BeforeAll {
            $script:conteudo = [System.IO.File]::ReadAllText($script:scriptPath)
        }

        It 'Concluido exige evidencia: ExitCode 0 e setuperr.log inalterado' {
            $script:conteudo | Should -Match '\$null -ne \$sysprepExitCode -and \$sysprepExitCode -eq 0 -and \$setuperrTamDepois -eq \$setuperrTamAntes'
        }

        It 'Na falha mostra so as linhas novas do setuperr.log' {
            $script:conteudo | Should -Match 'Detalhes em \$setuperrPath'
            $script:conteudo | Should -Match 'Get-SysprepPantherErrorTail -Path \$setuperrPath -Offset \$setuperrTamAntes'
            $script:conteudo | Should -Not -Match 'Get-Content -LiteralPath \$setuperrPath -Tail'
        }

        It 'Falso sucesso e sysprep que nao iniciou saem com codigo diferente de zero' {
            $script:conteudo | Should -Match 'if \(\$null -ne \$sysprepExitCode -and \$sysprepExitCode -ne 0\) \{ exit \$sysprepExitCode \}'
            $script:conteudo | Should -Match 'registrou erro no Panther'
            $script:conteudo | Should -Not -Match '\$sysprepExitCode = -1'
        }

        It 'appxRemovidos e inicializado uma unica vez (sem reset pos-remocao)' {
            @([regex]::Matches($script:conteudo, [regex]::Escape('$appxRemovidos = @()'))).Count | Should -Be 1
        }

        It 'Avisa quando a sessao e RDP' {
            $script:conteudo | Should -Match 'Sessao RDP detectada'
        }
    }

    Context 'preparar-imagem-windows.ps1 - liberacao do armazenamento reservado (BCK-077, BCK-078)' {
        BeforeAll {
            $script:conteudo = [System.IO.File]::ReadAllText($script:scriptPath)
            $tokens = $null; $erros = $null
            $script:ast = [System.Management.Automation.Language.Parser]::ParseFile($script:scriptPath, [ref]$tokens, [ref]$erros)
        }

        It 'Expoe -LiberarArmazenamentoReservado no bloco param e na ajuda' {
            $nomes = @($script:ast.ParamBlock.Parameters | ForEach-Object { $_.Name.VariablePath.UserPath })
            $nomes | Should -Contain 'LiberarArmazenamentoReservado'
            $script:conteudo | Should -Match 'LiberarArmazenamentoReservado Ajusta o armazenamento reservado'
        }

        It 'Roda depois da checagem de Administrador, antes da pre-verificacao, e encerra pedindo reinicio' {
            $iAdmin = $script:conteudo.IndexOf('exigem execucao como Administrador')
            $iPasso = $script:conteudo.IndexOf('Liberando armazenamento reservado')
            $iPrev  = $script:conteudo.IndexOf('Verificacao de pre-requisitos')
            $iFim   = $script:conteudo.IndexOf('REINICIE a VM e execute o script novamente')
            $iPasso | Should -BeGreaterThan $iAdmin
            $iPrev  | Should -BeGreaterThan $iPasso
            $iFim   | Should -BeGreaterThan $iPasso
        }

        It 'Usa a funcao do modulo e sai com 1 quando algum passo falha' {
            $script:conteudo | Should -Match 'Invoke-SysprepReservedStorageRelease -BackupDirectory'
            $script:conteudo | Should -Match 'Liberacao do armazenamento reservado incompleta[\s\S]{0,400}exit 1'
        }

        It 'Avisa os parametros ignorados quando nao e usado sozinho' {
            $script:conteudo | Should -Match 'use -LiberarArmazenamentoReservado sozinho'
        }

        It 'Com -ApenasDryRun apenas lista os passos' {
            $script:conteudo | Should -Match '\[RESERVADO\] seria definido'
            $script:conteudo | Should -Match '\[RESERVADO\] seria executado'
            $script:conteudo | Should -Match '\[RESERVADO\] seria limpo'
        }
    }

    Context 'preparar-imagem-windows.ps1 - correcoes do code review de 2026-12-17 (BCK-078)' {
        BeforeAll {
            $script:conteudo = [System.IO.File]::ReadAllText($script:scriptPath)
        }

        It 'Sem supressao de erro no script' {
            @([regex]::Matches($script:conteudo, '-ErrorAction\s+SilentlyContinue')).Count | Should -Be 0
        }

        It 'O ciclo de remocao consulta os bloqueadores direto e bloqueia se a consulta falhar' {
            $script:conteudo | Should -Match '\$appxUltimoScan = @\(Get-SysprepAppxProvisioningIssue\)'
            $script:conteudo | Should -Match 'Nao foi possivel validar os pacotes Appx'
            @([regex]::Matches($script:conteudo, [regex]::Escape("Test-SysprepEnvironment -AppxPolicy 'Warn'"))).Count | Should -Be 1
        }

        It 'Relatorio aceita erros que nao vem da pre-verificacao' {
            $script:conteudo | Should -Match '\[string\[\]\]\$ErrosAdicionais'
        }
    }
}
