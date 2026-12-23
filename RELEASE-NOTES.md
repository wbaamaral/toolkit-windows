# WBA Windows Toolkit — v2.1.0

> **v2.1.0** · PowerShell 5.1 · Windows 10 / Server 2016+

---

## O que está nesta versão

| Módulo | Versão | Funções | Descrição |
|---|---|---|---|
| `WbaToolkit.Core` | 2.1.0 | 32 | Funções base: saída padronizada, logging, sessão, relatórios, utilitários e documentação HTML |
| `WbaToolkit.Networking` | 2.1.0 | 18 | Diagnóstico de conectividade TCP/UDP/ICMP/DNS, WinRM, wizard e exportação de relatórios |
| `WbaToolkit.Maintenance` | 2.1.0 | 21 | Manutenção avançada: limpeza, WinSxS, disco, Dropbox, preparação de imagem (sysprep) |
| `WbaToolkit.Backup` | 2.1.0 | 12 | Backup e restauração de drivers e pontos de restauração |
| `WbaToolkit.Provisioning` | 2.1.0 | 11 | Provisionamento inicial do Windows (núcleo seguro) |
| `WbaToolkit.ScheduledTask` | 2.1.0 | 9 | Tarefas agendadas: listar, exportar, importar e detalhar |
| `WbaToolkit.Services` | 2.1.0 | 8 | Serviços do Windows: estado, inicialização e diagnóstico |
| `WbaToolkit.ShadowCopy` | 2.1.0 | 8 | Cópias de sombra (VSS): storage, proteção e limite |
| `WbaToolkit.SSH` | 2.1.0 | 12 | OpenSSH: chaves, `sshd`, conectividade e ACL |
| `WbaToolkit.Startup` | 2.1.0 | 7 | Gerenciamento de itens de inicialização do Windows |
| `WbaToolkit.Identity` | 2.1.0 | 5 | Identidade e acesso local: logon automático com senha protegida por segredo LSA |
| `WbaToolkit.Licensing` | 2.1.0 | 5 | Licenciamento e ativação (`slmgr`/CIM) |
| `WbaToolkit.Inventory` | 2.1.0 | 1 | Mapa de cobertura para o inventário de hardware/software |
| **Total** | | **149** | |

---

## Scripts operacionais (32 scripts)

### Diagnóstico

| Script | Descrição |
|---|---|
| `scripts\diagnosticar-grafico.ps1` | GPU, DWM, TDR, WHEA — tela preta e congelamento gráfico |
| `scripts\diagnosticar-memoria.ps1` | Top-N consumidores de RAM; métricas de memória paginada e física |
| `scripts\diagnosticar-disco-100.ps1` | Disco 100%: saúde, processos, startup e ações assistidas |
| `scripts\diagnosticar-ad-cliente.ps1` | Cliente de domínio: GPO, canal seguro, sincronização de hora e reparo guiado |
| `scripts\diagnosticar-dropbox.ps1` | Doctor de saúde do cliente Dropbox (processo, rede, Defender, hora) |
| `scripts\testar-conectividade-internet.ps1` | ICMP, DNS, TCP; relatório HTML de conectividade |
| `scripts\verificar-atualizacoes-hardware.ps1` | BIOS, drivers e atualizações de hardware pendentes via Windows Update |
| `scripts\detectar-ip-duplicado.ps1` | Detecção de IP duplicado na rede local |

### Manutenção

| Script | Descrição |
|---|---|
| `scripts\limpar-windows.ps1` | Temporários, logs e cache — funções reutilizáveis no WbaToolkit.Maintenance |
| `scripts\limpar-winsxs.ps1` | Component Store: diagnóstico, limpeza assistida e relatório |
| `scripts\gerenciar-drivers.ps1` | Backup e restauração de drivers OEM via DISM/pnputil |
| `scripts\preparar-imagem-windows.ps1` | Tweaks de perfil Default + sysprep para imagem corporativa, com remoção de bloqueadores Appx, marcador de upgrade e armazenamento reservado |
| `scripts\auditar-arquivos-dropbox.ps1` | Auditoria de arquivos Dropbox por atributos NTFS/Cloud Files |
| `scripts\corrigir-arquivos-dropbox.ps1` | Reparo guiado de arquivos problemáticos do Dropbox |
| `scripts\normalizar-dropbox.ps1` | Normalização de nomes e encadeamento de diretórios do Dropbox |

### Rede e remoto

| Script | Descrição |
|---|---|
| `scripts\gerenciar-winrm.ps1` | Libera, configura, desabilita e diagnostica o WinRM (PowerShell Remoting) |
| `scripts\configurar-acesso-remoto.ps1` | RDP e acesso remoto com regras de firewall |
| `scripts\gerenciar-ssh.ps1` | OpenSSH Server: instalação, chaves e diagnóstico |
| `scripts\sincronizar-relogio.ps1` | Sincronização de hora (W32Time) e validação da fonte |
| `scripts\configurar-idioma-regional.ps1` | Idioma e configurações regionais do Windows |

### Inicialização · Identidade · Agendamento

| Script | Descrição |
|---|---|
| `scripts\gerenciar-inicializacao.ps1` | Interface assistida para gerenciar startup e serviços do Windows |
| `scripts\gerenciar-login-automatico.ps1` | Habilita, desabilita e edita o logon automático (autologon) com salvaguardas |
| `scripts\gerenciar-agendamentos.ps1` | Tarefas agendadas: listar, exportar, importar e detalhar |
| `scripts\gerenciar-servicos.ps1` | Serviços do Windows: estado, inicialização e diagnóstico |
| `scripts\gerenciar-copia-sombra.ps1` | Cópias de sombra (VSS) e proteção do sistema |
| `scripts\gerenciar-copias.ps1` | Cópias de segurança e restauração |
| `scripts\gerenciar-licenciamento.ps1` | Licenciamento e ativação do Windows |

### Inventário · Provisionamento · Utilitários

| Script | Descrição |
|---|---|
| `scripts\inventario-hardware-software.ps1` | Hardware, software e drivers — HTML, TXT, Markdown e JSON |
| `scripts\gerar-configuracao-provisionamento.ps1` | Gera a configuração de provisionamento inicial do Windows |
| `scripts\analisar-espaco-disco.ps1` | Uso de espaço em disco por pasta/arquivo (somente leitura) |
| `scripts\remover-perfis-inativos.ps1` | Remove perfis de usuário inativos |
| `scripts\atualizar-windows.ps1` | Atualização geral via winget/Chocolatey/Windows Update, com spinner e cronômetro |

---

## O que mudou nesta versão

### v2.1.0 — WinRM, preparação de imagem endurecida e Dropbox

> Versão MINOR. Novo script de WinRM, três parâmetros novos no preparo de imagem
> (`-RemoverBloqueadoresAppx`, `-RemoverMarcadorUpgrade`, `-LiberarArmazenamentoReservado`),
> doctor/auditoria Dropbox e uma longa leva de correções validadas em Windows PowerShell 5.1
> real (identificadores estáveis, testes das funções públicas, code review do sysprep).

**Adicionado:**

| Artefato | Descrição |
|---|---|
| `scripts\gerenciar-winrm.ps1` | Libera, configura, desabilita e diagnostica o WinRM (BCK-079). HTTPS com certificado informado ou autoassinado; HTTP só explícito; `AllowUnencrypted` e Basic sempre desligados |
| `preparar-imagem-windows.ps1 -RemoverBloqueadoresAppx` | Remove bloqueadores Appx com autorização explícita, log e `AppxRemovidos` no relatório (BCK-074) |
| `preparar-imagem-windows.ps1 -RemoverMarcadorUpgrade` | Remove `HKLM\SYSTEM\Setup\Upgrade` com backup reversível via `reg export` (BCK-075) |
| `preparar-imagem-windows.ps1 -LiberarArmazenamentoReservado` | Ajusta o `0x800F0975` (armazenamento reservado em uso) antes do sysprep (BCK-077) |
| `diagnosticar-dropbox.ps1` / `auditar-arquivos-dropbox.ps1` | Doctor de saúde e auditoria de arquivos do Dropbox (BCK-060) |
| `Export-ToolkitDocumentation -Mode Help` | Catálogo de funções e scripts em JSON + glossário (ADR-0013) |
| `tools/lint-check.sh` | PSScriptAnalyzer bloqueando erros de severidade Error (ADR-0016) |

**Corrigido:**

| Componente | Correção |
|---|---|
| `preparar-imagem-windows.ps1` | `Concluido` só com evidência real (setuperr intacto); `Falhou` mostra o erro e sai com código ≠ 0; classificação do bloqueio pela origem do erro; `-LiberarArmazenamentoReservado` não informa mais sucesso falso (BCK-073/076/078) |
| Transversal (ADR 0034) | Identificadores estáveis (SID, EditionID, nomes internos) em vez de texto traduzido do Windows (BCK-071) |
| `WbaToolkit.SSH` / `Startup` / `ShadowCopy` / `ScheduledTask` / `Backup` | Correções de uso real em PS 5.1: BOM no `authorized_keys`, perfil por SID, storage VSS por CIM, gatilhos e XML de tarefas, histórico de backup (BCK-069/070) |
| Relançamento elevado | `New-ToolkitElevationCommand` preserva aspas, tabulações e espaços (BCK-070/065) |
| `limpar-windows.ps1` | Spinner do SFC/DISM encerra quando o job termina (BCK-067) |
| Code review 2026-11-25 | Dezenas de correções altas/médias em Rede, Provisioning, Licensing, Maintenance e scripts (BCK-065) |

**Alterado:**

| Componente | Alteração |
|---|---|
| Todos os módulos | Alinhados para `ModuleVersion 2.1.0` |
| Scripts de operador | Saída padronizada com `Write-Ok`/`Write-Fail` (ADR-0021) |

### v2.0.3 — Relatórios HTML migrados para Tailwind CSS local

> Versão PATCH. Implementa a ADR-0012: CSS artesanal dos relatórios e do portal de documentação
> substituído por Tailwind CSS, compilado localmente via CLI standalone (só de build).
> Sem mudança de comportamento funcional.

**Adicionado:**

| Artefato | Descrição |
|---|---|
| `tools/tailwind/input.css` | Fonte do CSS dos relatórios (Tailwind v4 CSS-first + `@layer base`) |
| `tools/build-report-css.sh` | Compila e embute o CSS nos geradores de HTML |

**Corrigido:**

| Componente | Correção |
|---|---|
| `New-PortalIndexHtml.ps1` | Classe `.card-grid` morta — grid do portal nunca aplicava layout |
| `ConvertTo-ConnectivityReportHtml.ps1` | `bg-white` conflitava com a cor de status nos cards de resumo |

### v2.0.2 — Revisão de código completa: relançamento elevado e robustez

> Versão PATCH. Revisão de código dos módulos e scripts (análise estática + revisão manual).
> Corrige um bug sistêmico de quoting no relançamento elevado, um gate de segurança fail-open
> no autologon e bugs de robustez pontuais.

**Adicionado:**

| Artefato | Descrição |
|---|---|
| `New-ToolkitElevationCommand` (Core) | Monta a linha de comando de relançamento elevado preservando arrays e valores com espaço |

**Corrigido:**

| Componente | Correção |
|---|---|
| 14 scripts operacionais | Relançamento elevado colapsava parâmetros array e valores com espaço |
| `Test-PrivilegedAccount` (Identity) | Falha na consulta CIM abria o gate de segurança do autologon (fail-open) |
| Vários | Códigos de saída não verificados, cache de navegador em caminho fixo, spinner que não encerrava e outras correções de robustez |

---

## Início rápido

```powershell
Set-ExecutionPolicy Bypass -Scope Process -Force

# Launcher único (lista e abre os scripts por categoria ou busca):
.\xtudo.ps1

# Ou direto, por exemplo:
.\scripts\gerenciar-winrm.ps1 -Acao Diagnostico      # diagnóstico do WinRM
.\scripts\preparar-imagem-windows.ps1 -ApenasDryRun # simular preparação de imagem
.\scripts\diagnosticar-memoria.ps1 -Top 10           # top 10 consumidores de RAM
.\scripts\limpar-winsxs.ps1 -Modo Diagnostico        # WinSxS (somente leitura)

# Gerar portal de documentação HTML offline:
Import-Module .\modules\WbaToolkit.Core\WbaToolkit.Core.psd1 -Force
Export-ToolkitDocumentation -Mode All -Force
```

---

## Requisitos

- Windows 10 / Windows Server 2016 ou superior
- Windows PowerShell 5.1 ou superior
- Permissões administrativas para a maioria das operações

---

## Autor

**Welyqrson Bastos Amaral** — Administrador de Sistemas · Infraestrutura · Automação · PowerShell
