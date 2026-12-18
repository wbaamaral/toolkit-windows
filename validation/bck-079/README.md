# BCK-079 — execução real do `scripts/gerenciar-winrm.ps1`

- Data: 2026-12-18
- Máquina: `VM-W11WBA` (192.168.100.77), Windows 11 Pro build 26300, pt-BR
- PowerShell: Windows PowerShell 5.1.26100, sessão elevada (`VM-W11WBA\wba_a`)
- Rede: interface `Ethernet` com perfil **Público**
- Estado inicial: WinRM em execução (Automático), só listener HTTP `*:5985`, regras do Windows
  `WINRM-HTTP-In-TCP*`, `AllowUnencrypted` e Basic desligados, `LocalAccountTokenFilterPolicy = 1`

Cada pasta é uma sessão de relatório do script (`winrm-status.json` + transcrição em `logs/`).

| Pasta | Comando | Resultado |
|---|---|---|
| `18122026_131641` | `Diagnostico` | Código 0. Estado inicial lido por inteiro, avisos de rede Pública e de `LocalAccountTokenFilterPolicy = 1` |
| `18122026_131708` | `Habilitar -GerarCertificadoAutoassinado -PerfisFirewall Private,Public` (versão anterior) | Código 1. **Defeito encontrado:** com rede Pública, `Set-Item WSMan:\localhost\Service\AllowUnencrypted` falha (WSMan 2150859113) mesmo regravando o mesmo valor. Passo `Endurecimento` sem sucesso, `Firewall` e `Verificacao` como `NaoExecutado`, sem falso sucesso. Corrigido: o passo lê a configuração e só grava o que estiver ligado, por `Set-WSManInstance` |
| `18122026_131938` | `Habilitar ... -PerfisFirewall 'private,Public' -DryRun` via `-File` | Código 0. Lista com vírgula vinda de `-File` aceita e normalizada; certificado do passo anterior reutilizado; nada aplicado |
| `18122026_131944` | `Habilitar ... -PerfisFirewall 'Private,Rede'` | Código 1. Perfil inválido recusado antes de qualquer alteração |
| `18122026_131950` | `Habilitar -GerarCertificadoAutoassinado -PerfisFirewall Private,Public -Confirm:$false` | Código 0. Serviço, listener (já conforme), endurecimento (já desligados), regra `WBA-WinRM-HTTPS-In` criada e verificação pós-etapa OK |
| `18122026_132009` | `TestarConexao -Computador VM-W11WBA` (certificado ainda não confiável) | Código 1. Porta aberta; `Test-WSMan` recusado por autoridade desconhecida, com a orientação de importar o `.cer` |
| `18122026_132029` | `TestarConexao -Computador VM-W11WBA` (`.cer` importado em `LocalMachine\Root`) | Código 0. WS-Management respondeu |
| `18122026_132041` | `Desabilitar -DryRun` | Código 0. Plano mostrado, nada aplicado |
| `18122026_132045` | `Desabilitar -Confirm:$false` | Código 0. Listener HTTPS e regra `WBA-WinRM-HTTPS-In` removidos |
| `18122026_132048` | `Desabilitar -Confirm:$false` (de novo) | Código 0. Idempotente: nada a remover |
| `18122026_132051` | `Diagnostico` | Código 0. Estado igual ao inicial |

Conferências fora do script, na mesma sessão:

- De outra máquina da sub-rede (Linux, 192.168.100.150): `POST https://192.168.100.77:5986/wsman` respondeu
  HTTP 411 (WinRM ativo, regra `LocalSubnet` liberando o perfil Público); o certificado entregue era
  `CN=VM-W11WBA`, SHA-1 `0F:CB:BB:29:CF:8E:D5:67:23:42:68:59:3C:D3:39:E6:91:9C:7C:89`, válido até 2028-12-18.
- `Invoke-Command -ComputerName VM-W11WBA -UseSSL -Port 5986` executou o bloco remoto
  (`VM-W11WBA 5.1.26100.10248 VM-W11WBA\wba_a`).
- Limpeza: certificado de teste removido de `LocalMachine\Root` e de `LocalMachine\My` (com a chave); nenhum
  certificado `WBA WinRM HTTPS` restante. O `.cer` exportado não foi arquivado.
