# BCK-078 — validação em Windows PowerShell 5.1 real

- Data: 2026-12-18
- Máquina: `VM-W11WBA` (192.168.100.77), Windows 11 Pro build 26300 (`Professional`), pt-BR
- PowerShell: Windows PowerShell 5.1.26100.10248 (Desktop), Pester 5.7.1, PSScriptAnalyzer 1.25.0
- Usuário: `VM-W11WBA\wba_a`, administrador elevado
- Código: commit `5d311c6` (correções do BCK-078 em `c194b9c` + `5d311c6`); os dry-runs usaram `cdbde2c`,
  sem mudança em `preparar-imagem-windows.ps1` desde `5d311c6`

## Suíte Pester

| Pasta | Execução | Resultado |
|---|---|---|
| `suite-sem-git/` | Código do `git archive` (sem `.git`), Git ausente na máquina | Foco do BCK-078 117/117; suíte completa 1769/1776, **0 falhas**, 7 pulados (5 exigem Git, 2 de ambiente) |
| `suite-com-git/` | Clone de `git bundle` (com `.git`), Git 2.56.1 instalado | Foco do BCK-078 117/117; suíte completa 1774/1776, **0 falhas**, 2 pulados |

Os 2 pulados que restam são de ambiente:

- `Get-DropboxFileReport` — "Nao aborta a auditoria inteira quando uma subpasta nao pode ser enumerada": usa
  `chmod 000` e por desenho só roda fora do Windows.
- `Test-SysprepEnvironment` — "Deve retornar IsValid false quando nao e Administrador": só roda sem elevação; a
  máquina está com o UAC desligado (`EnableLUA = 0`), então a conta de teste sempre recebe token elevado.

Antes desses resultados, a execução com `c194b9c` teve 1 falha real (`PSUseOutputTypeCorrectly` em
`Get-SysprepPantherErrorTail`), corrigida em `5d311c6`.

## Execução real do script (`dryrun/`)

`console.txt` tem a saída completa; cada pasta é a sessão de relatório correspondente.

| Pasta | Comando | Resultado |
|---|---|---|
| `18122026_201223` | `-LiberarArmazenamentoReservado -ApenasDryRun -SemSysprep` | Código 0. Aviso de parâmetro ignorado (`-SemSysprep`, R9), aviso de reinício, lista dos três passos e "Nenhum ajuste foi aplicado"; `ShippedWithReserves` continuou 1 |
| `18122026_201226` | `-RemoverMarcadorUpgrade -ApenasDryRun -SemSysprep` | Código 0. Marcador ausente na máquina ("nada a remover"); pré-verificação real (BitLocker ativo e Appx detectados como aviso) e simulação dos tweaks sem alteração |

## O que não teve execução real

- **Caminho sem Administrador** de `-RemoverMarcadorUpgrade`/`-LiberarArmazenamentoReservado` (R3: relatório
  `BloqueadoFalhaPreVerificacao` e código 1): com o UAC desligado, só um usuário local comum temporário rodaria
  sem elevação, e a criação desse usuário na máquina não foi autorizada. Coberto **só por teste de texto**
  (`Exige Administrador e remove o marcador antes da pre-verificacao`, que confere a ordem das checagens no
  script), não por teste de comportamento.
- **Passo com falha no `-LiberarArmazenamentoReservado`** (R2: código 1 e passo listado): provocar a falha real
  exigiria danificar o servicing da máquina. A função `Invoke-SysprepReservedStorageRelease` tem testes de
  comportamento com mocks (chave, DISM, serviço que não para, item preso no cache), que rodaram em Windows
  PowerShell 5.1 real; o `exit 1` do script nesse caso é coberto por teste de texto.
- **Ramo "seria removido" do `-RemoverMarcadorUpgrade`**: a chave `HKLM\SYSTEM\Setup\Upgrade` não existe nessa
  máquina.
