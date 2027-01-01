# Security Policy

## Versões suportadas

| Versão | Suportada |
|---|---|
| `0.7.x` (última release) | ✅ |
| `< 0.7.0` | ❌ |

## Como reportar uma vulnerabilidade

**Não abra uma issue pública.** Use o relatório privado do GitHub:

1. [Security tab do repositório](https://github.com/dellannegabryel-commits/Micshare/security/advisories/new)
   → *Report a vulnerability*.
2. Se o formulário estiver indisponível, abra uma issue privada
   ([Security tab](https://github.com/dellannegabryel-commits/Micshare/security))
   com o mínimo de informação: tipo de falha, passos de reprodução e impacto.

Inclua sempre: versão/commit afetada, passos de reprodução, impacto e o que
você esperava que acontecesse. Não inclua dados de terceiros, credenciais de
rede reais ou gravações de áudio de outras pessoas.

| | |
|---|---|
| Prazo de resposta inicial | até 7 dias |
| Prazo de correção | até 90 dias, com crédito no CHANGELOG |
| Canal | GitHub Security Advisories (privado) |

## Modelo de ameaça do Micshare

O Micshare foi desenhado para uma **rede local confiável** (casa, escritório).
Isso **não** é criptografia de ponta a ponta — leia antes de usar em rede
pública. Os limites estão documentados em
[`docs/arquitetura.md`](docs/arquitetura.md) §10.

O que o Micshare **faz**:

- **Allowlist de IP para o áudio.** O datagrama UDP de áudio só é aceito de um
  IP que abriu sessão de controle (`hello`). Sem sessão, o pacote é descartado e
  contado em `JitterMetrics::rejected`.
- **Validação estrita do pacote.** Magic, versão, `payload_len`, `channels == 1`
  e `codec ∈ {0,1}` são checados no receptor. Um byte de codec desconhecido é
  rejeitado, nunca convertido para PCM.
- **Limite de tamanho** nas mensagens de controle WebSocket (1 KB).
- **Valores de rede nunca viram caminho de arquivo ou comando.** Volume e mute
  são clampados.

O que o Micshare **não faz** (limitação conhecida, não bug):

- **Sem criptografia.** O áudio trafega em claro na LAN. Quem estiver na mesma
  rede e fizer sniffing consegue ouvir. Também não há TLS no WebSocket de
  controle.
- **Sem pareamento por código.** Não existe PIN de 6 dígitos: o controle de
  acesso é a allowlist de IP mais a sessão de controle ativa.
- **Sem autenticação do operador no PC.** A UI local do Tauri não tem login;
  qualquer usuário com acesso à sessão do desktop controla o servidor.
- **O beacon de descoberta é broadcast.** Ele anuncia IP, porta e nome do
  dispositivo para toda a subnet, por design (zero-config).

Se precisar de criptografia ou de isolamento de tenants, a saída é migrar o
transporte de áudio para WebRTC (SRTP/DTLS) — o protocolo de áudio foi mantido
pequeno e substituível justamente para deixar essa porta aberta.

## Segredos e builds de release

- **A chave de assinatura do Android nunca fica no repositório.** Ela vive
  apenas nos GitHub Actions Secrets (`ANDROID_KEYSTORE_BASE64`,
  `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`,
  `ANDROID_KEY_PASSWORD`). Sem esses secrets, o `release.yml` gera APK com a
  chave de debug e marca a release como tal — nunca inventa credencial.
- **Um build de release local** lê `ANDROID_KEYSTORE_PATH`,
  `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS` e `ANDROID_KEY_PASSWORD` do
  ambiente (ou as propriedades `android.keystore.*` no `gradle.properties`,
  que são gitignored).
- **Varredura de segredos** roda no CI (job `secrets`, gitleaks) a cada push e
  pull_request, sobre todo o histórico do repositório.
- **Se um segredo vazou**, a correção é **rotacionar o segredo primeiro** e
  só depois limpar o histórico — reescrever o histórico não invalida um
  credencial que já foi exposto. O procedimento está em
  [`docs/operacao-segredos.md`](docs/operacao-segredos.md).
