# Guia Prático — Como Diagnosticar e Corrigir Falha de Confiança no AD com `diagnosticar-ad-cliente.ps1`

Este guia explica, passo a passo e em linguagem simples, como usar o script
[`scripts/diagnosticar-ad-cliente.ps1`](../scripts/diagnosticar-ad-cliente.ps1) para investigar e corrigir o erro
conhecido no Windows como **falha na relação de confiança** (*"Falha na relação de confiança entre esta estação de
trabalho e o domínio primário"* / *"The trust relationship between this workstation and the primary domain failed"*).

---

## 1. O que é "falha de confiança" (em linguagem simples)?

Quando um computador entra no **Active Directory (AD)** (o domínio da empresa), ele e o servidor do domínio
(**Controlador de Domínio / DC**) combinam uma espécie de "senha secreta automática" exclusiva daquele computador.
Essa ligação de confiança entre o computador e o servidor se chama **canal seguro** (*secure channel*).

Quando essa senha secreta perde a sincronia ou a comunicação falha, aparece o erro de **falha de confiança** na tela
de login.

Os motivos mais comuns para isso acontecer são:

- O computador ficou muito tempo desligado ou fora da rede da empresa/VPN;
- A máquina foi restaurada de um backup ou *snapshot* antigo;
- Alguém resetou ou mexeu na conta do computador lá no servidor do AD;
- Dois computadores acabaram com o mesmo nome na rede (por exemplo, clonagem sem Sysprep);
- O **DNS** ou o **relógio** do computador está errado, impedindo a conversa correta com o servidor.

> **Importante:** o `diagnosticar-ad-cliente.ps1` verifica tudo isso de uma vez só (rede, DNS, relógio, serviços,
> compartilhamentos e o próprio canal seguro) antes de tentar qualquer reparo.

---

## 2. O que você precisa antes de começar

1. **Entrar no computador com problema:**
   - Se o usuário do domínio não conseguir fazer login por causa da falha de confiança, entre usando uma **conta de
     administrador local** do próprio Windows (ex.: `.\Administrador` ou outro usuário administrador local cadastrado
     na máquina).
2. **Ter uma credencial do domínio em mãos (só para o reparo):**
   - Para apenas **diagnosticar** (ler e gerar relatório), o modo padrão não altera nada.
   - Se for **reparar** o canal seguro, o Windows vai abrir uma janela pedindo usuário e senha de uma conta do
     domínio que tenha permissão para resetar contas de computador no AD (normalmente um Administrador de Domínio ou
     conta de suporte delegada).
3. **Estar conectado à rede da empresa (cabo, Wi-Fi corporativo ou VPN):**
   - Sem comunicação com o Controlador de Domínio (DC), não é possível validar nem reparar a relação de confiança.

---

## 3. Como abrir o PowerShell do jeito certo

1. Clique no menu **Iniciar**, digite **PowerShell**.
2. Clique com o botão direito em **Windows PowerShell** e escolha **Executar como Administrador**.
   *(Se você abrir sem privilégio de administrador, o próprio script também tenta solicitar elevação via UAC.)*
3. Entre na pasta do toolkit e libere a execução apenas para esta janela:

```powershell
Set-Location C:\ti\wba-windows-toolkit
Set-ExecutionPolicy Bypass -Scope Process -Force
```

> Ajuste `C:\ti\wba-windows-toolkit` se o toolkit estiver salvo em outra pasta no seu computador.
> O comando `Set-ExecutionPolicy ... -Scope Process` vale só enquanto essa janela estiver aberta e não altera a
> segurança permanente do Windows.

---

## 4. Passo 1 — Fazer o diagnóstico primeiro (seguro, não altera nada)

Antes de tentar consertar, sempre rode o script no modo padrão (`Diagnostico`), que é **somente leitura**:

```powershell
.\scripts\diagnosticar-ad-cliente.ps1 -GerarHtml -AbrirRelatorio
```

### Se você souber o domínio, o servidor (DC) ou o DNS da empresa

Se quiser que o script também confira se o DNS do Windows está apontando para o servidor certo da empresa, informe
os parâmetros extras:

```powershell
.\scripts\diagnosticar-ad-cliente.ps1 -DomainFQDN empresa.local -PreferredDc DC01 -DnsServers 192.168.4.10 -GerarHtml -AbrirRelatorio
```

O que cada opção faz:

- `-GerarHtml`: cria um relatório visual colorido em página web (`.html`), além do relatório em texto (`.txt`).
- `-AbrirRelatorio`: abre o relatório HTML automaticamente no navegador ao terminar.
- `-DomainFQDN`: nome completo do domínio (opcional; se você não informar, o script descobre pelo próprio Windows).
- `-PreferredDc`: nome ou IP do Controlador de Domínio preferencial (opcional).
- `-DnsServers`: IP(s) do(s) servidor(es) DNS do AD esperados na rede (opcional; se omitido, o script apenas registra um
  aviso informando que não havia referência para comparar).

---

## 5. Passo 2 — Como ler o relatório (entendendo o que deu errado)

No final da execução, o script mostra um resumo na tela e gera o relatório completo:

- **Status geral:** `Excelente`, `Bom`, `Degradado` ou `Crítico`.
- **Reputação:** nota de `0` a `100` (começa em 100 e perde pontos a cada aviso ou falha).
- **Códigos de retorno do script:** `0` = tudo OK; `1` = apenas avisos; `2` = há pelo menos uma falha crítica.

Na tabela do relatório, cada item recebe um status:

- **OK** (verde): está funcionando.
- **AVISO** (amarelo): merece atenção, mas não necessariamente quebrou o domínio.
- **FALHA** (vermelho): problema encontrado — é aqui que você deve focar.
- **PULADO** (cinza): teste ou correção não executada por falta de parâmetro ou cancelamento.

### Guia rápido de cada checagem do relatório

| Categoria | Nome no relatório | O que significa na prática |
|---|---|---|
| **Domínio** | `Ingresso no domínio` | Verifica se o Windows ainda está dentro do domínio. Se der **FALHA**, o PC está em *Grupo de Trabalho (Workgroup)* — alguém tirou a máquina do domínio. |
| **Domínio** | **`Canal seguro`** | **É o teste principal da falha de confiança.** Se der `OK` (*"Secure channel íntegro."*), a confiança está boa. Se der **`FALHA`** (*"Secure channel quebrado."*), a falha de confiança foi confirmada. |
| **DNS** | `Configuração DNS` | Confere se os servidores DNS informados em `-DnsServers` estão configurados no adaptador de rede. |
| **DNS** | `Host do dominio`, `SRV LDAP`, `SRV Kerberos TCP`, `SRV Kerberos UDP` | Testa se o computador consegue "encontrar o endereço" do servidor do AD pelo nome. Se der **FALHA**, o DNS do PC provavelmente está apontando para o roteador ou internet (ex.: `8.8.8.8`) em vez do servidor AD. |
| **Conectividade** | `Ping ao DC`, `LDAP 389`, `SMB 445` | Testa se o computador alcança o servidor na rede e nas portas essenciais do AD (`389` e `445`). Se der **FALHA**, pode ser cabo desconectado, VPN desligada ou firewall bloqueando. |
| **Shares** | `SYSVOL`, `NETLOGON` | Testa acesso às pastas padrão do domínio (`\\servidor\SYSVOL` e `NETLOGON`). Falha aqui impede políticas (GPO) e scripts de logon. |
| **Tempo** | `Sincronização de hora` | Verifica se o relógio do PC está sincronizado com um par de rede do domínio (não apenas relógio local). Se o horário estiver muito diferente do servidor, o login Kerberos falha. |
| **Serviços** | `gpsvc`, `Netlogon`, `Dnscache`, `W32Time`, `LanmanWorkstation` | Confere se os 5 serviços essenciais do Windows para funcionar em domínio estão rodando (`Running`). |
| **AD** | `Conta de computador no AD` | Se o módulo RSAT ActiveDirectory estiver instalado no PC, consulta no servidor se a conta do computador existe, se está **habilitada** ou **desabilitada**, e quando a senha da máquina foi trocada pela última vez. |
| **GPO** | `gpresult` | Salva o resultado das políticas de computador em `logs\gpresult-computer.txt` para análise técnica mais profunda. |

---

## 6. Passo 3 — Simular antes de corrigir (opcional)

Se você quiser ver exatamente o que o script faria para consertar, **sem alterar nada de verdade**, adicione `-DryRun`
(ou `-WhatIf`):

```powershell
.\scripts\diagnosticar-ad-cliente.ps1 -Modo Assistido -Hora -Canal -DryRun
```

Ou simulando todas as correções (inclusive DNS e serviços):

```powershell
.\scripts\diagnosticar-ad-cliente.ps1 -Modo Corrigir -CorrigirTodos -DnsServers 192.168.4.10 -DryRun
```

As linhas marcadas com `[DryRun]` mostram o que seria executado quando você rodar de verdade.

---

## 7. Passo 4 — Como corrigir a falha de confiança

> **Dica de ouro antes de reparar:** olhe o diagnóstico do Passo 1 primeiro. Se **DNS**, **Conectividade** (`Ping`/`389`/`445`)
> ou **Serviços** (`Netlogon`, `Dnscache`, `W32Time`) estiverem falhando, eles impedem o reparo do canal seguro. Corrija
> esses itens antes ou junto com o reparo do canal.

Você tem duas formas de usar o script para corrigir:

### Opção A — Modo Assistido (recomendado para técnicos iniciantes)

Use esta opção quando quiser corrigir apenas o **canal seguro** (e opcionalmente a **hora**), sem mexer no DNS ou em
outras configurações sem necessidade:

```powershell
.\scripts\diagnosticar-ad-cliente.ps1 -Modo Assistido -Hora -Canal -GerarHtml -AbrirRelatorio
```

O que vai acontecer:

1. O script refaz todos os testes.
2. Se a **hora** estiver errada, pergunta se você deseja corrigir (`S/N`) e sincroniza com a hierarquia do domínio (`w32tm`).
3. Se o **`Canal seguro`** estiver quebrado, vai abrir uma janela do Windows pedindo **credencial de domínio** para
   executar o comando de reparo (`Reset-ComputerMachinePassword`).
4. Digite o usuário do domínio com permissão (ex.: `EMPRESA\admin.ti` ou `admin.ti@empresa.local`) e a senha, e clique
   em **OK**.
5. O próprio script testa novamente o canal seguro logo em seguida para confirmar se voltou a funcionar.

> **Nota sobre DNS e serviços no Modo Assistido:** se você também quiser que o script ofereça corrigir DNS e serviços no
> modo assistido, informe `-DnsServers <IP_DO_DNS>` no comando:
>
> ```powershell
> .\scripts\diagnosticar-ad-cliente.ps1 -Modo Assistido -Hora -Canal -CorrigirDns -CorrigirServicos -DnsServers 192.168.4.10 -GerarHtml
> ```

### Opção B — Modo Corrigir automático (quando precisa corrigir tudo de uma vez)

O modo `Corrigir` ativa **automaticamente todas as correções** (hora, canal seguro, DNS e serviços). Por segurança, ele
exige o parâmetro `-Force` (a menos que esteja usando `-DryRun`), e `-CorrigirDns` exige que `-DnsServers` seja
informado:

```powershell
.\scripts\diagnosticar-ad-cliente.ps1 -Modo Corrigir -CorrigirTodos -DnsServers 192.168.4.10 -Force -GerarHtml -AbrirRelatorio
```

> Mesmo usando `-Force`, o Windows ainda vai abrir a janela pedindo usuário e senha do domínio quando precisar reparar
> o canal seguro, pois a credencial não fica salva no script.

---

## 8. Passo 5 — Confirmar que o problema foi resolvido

Depois que o reparo terminar:

1. Rode mais uma vez o diagnóstico somente leitura para garantir que tudo ficou limpo:

```powershell
.\scripts\diagnosticar-ad-cliente.ps1 -GerarHtml -AbrirRelatorio
```

2. Confira no relatório se **`Canal seguro`** aparece como **`OK`** (*"Secure channel íntegro."*).
3. Faça logoff (ou reinicie o computador se algum serviço crítico estava parado) e teste o login normal com o **usuário
   do domínio**.

---

## 9. E se ainda continuar falhando? (Guia rápido de solução)

| O que aconteceu | Causa provável | O que fazer |
|---|---|---|
| `Configuração DNS` ou `SRV LDAP` deu **FALHA** | O adaptador de rede está com DNS errado (ex.: DNS do provedor ou `8.8.8.8`) | Descubra o IP do servidor DNS do AD, rode com `-CorrigirDns -DnsServers <IP>` e depois tente reparar o canal novamente. |
| `Ping ao DC`, `LDAP 389` ou `SMB 445` deu **FALHA** | Sem rede até o servidor, VPN desconectada ou firewall bloqueando | Confira cabo/Wi-Fi, conecte a VPN (se for máquina remota) e valide se o firewall não bloqueia as portas 389 e 445. |
| A janela de credencial deu **"Acesso negado"** | A conta digitada não tem permissão para resetar computadores no AD | Peça a credencial para o administrador do AD ou use uma conta com permissão de *Domain Admin* / reset de conta de máquina. |
| O reparo falha dizendo que a conta não existe ou está **desabilitada** | O computador foi apagado ou desabilitado no Active Directory | Peça ao administrador do AD para verificar o objeto do computador no console *Usuários e Computadores do Active Directory*. |
| Tudo de rede/DNS/hora está `OK`, mas `Reset-ComputerMachinePassword` continua falhando | A relação ou o objeto da máquina está corrompido no AD | Como último recurso (logado como **administrador local**): remova o computador do domínio (passe para *Grupo de Trabalho*, reinicie), confira com o admin do AD se a conta antiga foi limpa/resetada e ingresse no domínio novamente (reinicie). |

---

## 10. Onde ficam os relatórios salvos?

A menos que você escolha outra pasta com `-DiretorioSaida` (ou `-Path`), o script cria automaticamente uma pasta com
data e hora dentro da raiz de relatórios do toolkit (por padrão `C:\WBA\Relatorios`):

```text
C:\WBA\Relatorios\diagnostico-ad\<ddMMyyyy_HHmmss>\
├── diagnostico-ad-cliente.txt     # Resumo em texto
├── diagnostico-ad-cliente.html    # Relatório visual (quando usar -GerarHtml)
└── logs\
    └── gpresult-computer.txt      # Políticas de computador aplicadas (se estiver no domínio)
```

Anexe esses arquivos ao chamado de atendimento. Não envie senhas ou prints de credenciais no chamado.

---

## 11. Cola rápida de comandos

```powershell
# 1. Entrar na pasta do toolkit (PowerShell como Administrador)
Set-Location C:\ti\wba-windows-toolkit
Set-ExecutionPolicy Bypass -Scope Process -Force

# 2. Apenas diagnosticar e abrir relatório visual (não altera nada)
.\scripts\diagnosticar-ad-cliente.ps1 -GerarHtml -AbrirRelatorio

# 3. Simular reparo de canal seguro e hora sem aplicar mudanças
.\scripts\diagnosticar-ad-cliente.ps1 -Modo Assistido -Hora -Canal -DryRun

# 4. Reparar canal seguro e hora no modo assistido (vai pedir credencial de domínio)
.\scripts\diagnosticar-ad-cliente.ps1 -Modo Assistido -Hora -Canal -GerarHtml -AbrirRelatorio

# 5. Reparar tudo automaticamente (DNS + serviços + hora + canal seguro)
.\scripts\diagnosticar-ad-cliente.ps1 -Modo Corrigir -CorrigirTodos -DnsServers 192.168.4.10 -Force -GerarHtml -AbrirRelatorio

# 6. Ver ajuda completa dos parâmetros no terminal
.\scripts\diagnosticar-ad-cliente.ps1 -Help
```
