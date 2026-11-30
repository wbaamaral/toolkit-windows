# Runbook — Preparar imagem Windows (sysprep)

Guia operacional para transformar uma VM Windows em imagem/modelo generalizada usando o
`scripts/preparar-imagem-windows.ps1`. Baseado no fluxo validado em VM real (Windows 10 Pro
19045, PowerShell 5.1) em 2026-11-29.

## Objetivo

Aplicar os tweaks do perfil Default, resolver os bloqueadores do sysprep e executar
`sysprep.exe /oobe /generalize /shutdown`, deixando a VM pronta para virar template.

## Pré-requisitos

- VM **descartável** (o sysprep é destrutivo para o estado da instalação).
- PowerShell **como Administrador**, pelo **console da VM** (Proxmox/Hyper-V) — o sysprep não
  funciona por RDP.
- Conhecimento do **modo de boot da instalação** (ver "Contrato de firmware" abaixo).
- Snapshot **pré-sysprep** tirado com a VM **desligada** ou em estado consistente.

> Atenção: os ajustes de contorno (`-RemoverMarcadorUpgrade`,
> `-LiberarArmazenamentoReservado`) não tornam a generalização suportada pela Microsoft.
> Para imagem corporativa de produção, o caminho suportado é instalação limpa.

## Contrato de firmware (importante)

O sysprep generaliza **qualquer** uma das duas formas, mas o **clone tem de nascer com o mesmo
firmware da instalação**:

| Instalação | Firmware do clone | Como conferir no Windows |
|---|---|---|
| BIOS/MBR | **SeaBIOS** | `$env:firmware_type` = `BIOS`; disco `PartitionStyle = MBR` |
| UEFI/GPT | **OVMF (UEFI)** | `$env:firmware_type` = `UEFI`; disco `PartitionStyle = GPT` |

Clone com firmware errado não sobe: `0xc000000f` / `winload.efi` ausente (a VM de modelo deve
ser gerada em **UEFI** para servir de base UEFI). Automação futura: `spec/ideias/ideias-futuras.md`
(IDEIA-006).

## Passo a passo

### 0. Snapshot pré-sysprep

Tire o snapshot da VM **antes** de qualquer passo. Nunca capture snapshot com a VM ligada
durante o sysprep: o generalize trabalha por minutos e só então desliga — snapshot no meio
deixa o disco inconsistente.

### 1. Liberar o armazenamento reservado (rotina) — e reiniciar

Se a VM passou por Windows Update/Store recentemente (quase sempre), o sysprep recusa com
`0x800F0975` (*reserved storage is in use*). Rode primeiro:

```powershell
cd C:\ti\projetos\toolkit-windows\scripts
.\preparar-imagem-windows.ps1 -LiberarArmazenamentoReservado
```

- Aplica `ReserveManager\ShippedWithReserves = 0` (com backup), roda `StartComponentCleanup`
  (5 a 25 min) e limpa o cache de update.
- **Ao final, REINICIE a VM** — o efeito só vale após o boot. O script encerra sozinho.

### 2. Remover o marcador de instalação atualizada (só se a VM foi atualizada in-place)

Se a pré-verificação reclamar de `HKLM\SYSTEM\Setup\Upgrade` (instalação atualizada), inclua
`-RemoverMarcadorUpgrade` no comando do passo 3 (remove com backup) ou remova manualmente:

```powershell
Remove-Item -LiteralPath 'HKLM:\SYSTEM\Setup\Upgrade' -Recurse -Force
```

Alternativa suportada: instalação limpa do Windows.

### 3. Preparar e generalizar

```powershell
.\preparar-imagem-windows.ps1 -Confirmar -ConfirmarSysprep -RemoverBloqueadoresAppx
```

- `-Confirmar`: aplica os tweaks sem prompt de confirmação.
- `-RemoverBloqueadoresAppx`: apaga os pacotes Appx bloqueadores logo após a detecção
  (Photos, Calculator etc. instalados por usuário e não provisionados).
- `-ConfirmarSysprep`: chama o sysprep direto, sem perguntar.

Úteis conforme o caso:

| Parâmetro | Quando usar |
|---|---|
| `-ApenasDryRun` | Pré-visualizar tudo sem alterar nada |
| `-SemSysprep` | Só aplicar tweaks, sem generalizar |
| `-RemoverMarcadorUpgrade` | Remover `HKLM\SYSTEM\Setup\Upgrade` (passo 2) |
| `-IgnorarBloqueadoresAppx <pkgs>` | Manter apps específicos (assumindo o risco) |
| `-CopiarRelatorioPara '\\srv\imagens\relatorios'` | Levar log/relatório **para fora** da imagem antes do sysprep |
| `-ManterArtefatosNaImagem` | Não apagar backups da sessão da imagem |

### 4. Confirmar o sucesso

O sucesso real **desliga a VM** (`/shutdown`). Sinais:

- Console mostra `Iniciando sysprep.exe /oobe /generalize /shutdown /quiet.` e a máquina
  desliga em seguida;
- O log da sessão **termina** nessa linha (sem "Sessao encerrada");
- O JSON da sessão fica com `SysprepEstado = Iniciado` (gravado antes da chamada — por design).

Se houver falha, o script mostra **as linhas reais do `setuperr.log`** no console e sai com
código ≠ 0. Nunca confie só em exit code 0 do sysprep — o script já valida isso.

### 5. Snapshot pós / template / clone

1. Com a VM **desligada**, tire o snapshot "pós-sysprep" (ou converta em template).
2. Crie os clones com o **firmware correto** (tabela "Contrato de firmware").
3. Valide o primeiro clone: deve entrar no **OOBE** (tela de boas-vindas).

## Problemas conhecidos

| Sintoma | Causa | Ação |
|---|---|---|
| `0x800F0975` — *reserved storage is in use* | Atualização/servicing ativo | Passo 1 (`-LiberarArmazenamentoReservado`) + reinício |
| Pré-verificação bloqueia: `HKLM\SYSTEM\Setup\Upgrade` | Instalação atualizada in-place | Passo 2 (chave ou instalação limpa) |
| Bloqueadores Appx na pré-verificação | App por usuário sem provisionamento | `-RemoverBloqueadoresAppx` (ou ciclo interativo) |
| Sysprep "termina" rápido sem desligar | Falha interna com exit code 0 (ex.: 0x800F0975) | O script já mostra o `setuperr.log`; agir pelo erro exibido |
| Boot pós-sysprep: `0xc000000f` / `winload.efi` | Firmware do clone ≠ modo da instalação (BIOS vs UEFI) | Corrigir o firmware do clone (SeaBIOS/OVMF) — seção "Contrato de firmware" |
| Sysprep não roda / quebra em sessão remota | Restrição do Windows | Usar o console da VM |
| Sessão termina em "cancelado pelo operador" | Confirmação recusada (falta `-Confirmar`/`-ConfirmarSysprep`) | Rodar com os switches de confirmação |

## Logs e evidência

- Sessões ficam em `C:\WBA\Relatorios\preparar-imagem\<ddMMyyyy_HHmmss>\`:
  `logs/preparar-imagem.log` e `relatorio-preparacao-imagem.json`.
- Erros do sysprep: `C:\Windows\System32\Sysprep\Panther\setupact.log` e `setuperr.log`.
- Guarde a sessão de **sucesso** e a de **falha** (quando houver) como evidência — em caso de
  relato ao projeto, o padrão é arquivar em `validation/<bck>/` com o número do item.

## Referências

- Fluxo detalhado e estados do relatório: `spec/modulos/maintenance/preparacao-imagem-sysprep/`
- Itens de origem do fluxo: BCK-072 a BCK-077 (evidências em `validation/`)
- Ideia futura (firmware dos clones): `spec/ideias/ideias-futuras.md` — IDEIA-006
