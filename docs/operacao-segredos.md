# Operação de segredos — rotação e limpeza de histórico

Runbook do Micshare para o caso de um segredo (token, senha, chave) ter sido
commitado. O objetivo é duplo:

1. o segredo **para de valer** (rotação), e
2. o segredo **deixa de estar no histórico** (limpeza).

A ordem importa: **rotacionar primeiro**. Limpar o histórico não invalida um
credencial que já foi exposto — ele continua funcionando até ser trocado, e
qualquer clone já feito tem a cópia antiga.

---

## 1. Detectar

```bash
# Instalar (uma vez)
brew install gitleaks                 # macOS
# ou: winget install Gitleaks.Gitleaks   # Windows
# ou: go install github.com/gitleaks/gitleaks@latest

# Varredura do historico inteiro, com os valores mascarados
gitleaks detect --source . --redact --report-format json --report-path gitleaks.json
```

O job `secrets` do CI (`ci.yml`) roda a mesma varredura a cada push e pull
request. Para rodar **localmente** igual ao CI:

```bash
gitleaks detect --source . --no-banner --redact --log-opts="--all" --exit-code 1
```

`--log-opts="--all"` varre **todas as branches e tags**, não só a `main`.

O GitHub também tem a varredura nativa: em
[Settings → Code security → Secret scanning](https://github.com/dellannegabryel-commits/Micshare/settings/code_security)
ela está **desligada** neste repositório (ver `gh api` no checklist final do
relatório de auditoria). Ligar é gratuito em repositório público.

---

## 2. Rotacionar (faça isto ANTES de limpar o histórico)

| Segredo | Onde vive | Como rotacionar |
|---|---|---|
| `ANDROID_KEYSTORE_BASE64` | GitHub Actions Secret | Gere um keystore novo (`keytool`), faça `base64 -w0` e atualize o secret. **Invalide o keystore antigo.** |
| `ANDROID_KEYSTORE_PASSWORD` / `ANDROID_KEY_PASSWORD` | GitHub Actions Secret | Troque os dois juntos — o `build.gradle.kts` usa a mesma propriedade (`android.keystore.password`) para os dois. |
| `ANDROID_KEY_ALIAS` | GitHub Actions Secret | Troque junto com o keystore (o alias é definido no keystore). |
| Token do GitHub / PAT | sessão local ou CI | `gh auth refresh` ou revogue em Settings → Developer settings → Personal access tokens. |
| Credencial de acesso ao repositório | — | Verifique o log de auditoria da organização: se o token vazou, quem o tinha pode ter lido o repositório. |

Depois de rotacionar, **publicamente** não comente o valor antigo. Registre
apenas: "segredo X rotacionado em <data>, commit <sha>".

---

## 3. Limpar o histórico

> ⚠️ Reescrita de histórico é **destrutiva e irreversível** no remoto.
> Todo mundo com clone local precisa reclonar. Faça isso só com o mantenedor
> ciente — e nunca force-push em uma branch compartilhada sem avisar antes.

### 3.1 Pré-requisitos

```bash
pipx install git-filter-repo        # ou: pip install git-filter-repo
git filter-repo --version           # deve imprimir uma versao (>= 2.36)
```

O `git-filter-repo` **não** vem com o Git. Alternativa: `pip install git-filter-repo`.

Faça um **clone limpo**, não worked no seu clone de trabalho:

```bash
git clone --mirror https://github.com/dellannegabryel-commits/Micshare.git micshare-clean.git
cd micshare-clean.git
```

### 3.2 Caso 1 — o segredo está em TODO o histórico (padrão mais comum)

Substitua o valor literal em todos os commits:

```bash
cd micshare-clean.git

git filter-repo \
  --replace-text <(echo 'AKIAIOSFODNN7EXAMPLE==>AKIA_REMOVIDO_POR_ROTACAO') \
  --sensitive-data-removal \
  --force

# confere que o valor sumiu de TODO o historico
gitleaks detect --source . --redact --log-opts="--all" --exit-code 1 && echo "OK: sem segredos"
```

> `--replace-text` recebe um arquivo com linhas `valor_original==>novo_valor`.
> `git filter-repo` tambem aceita `--replace-text <(echo 'valor')` (sem `==>`),
> que substitui pelo placeholder `***REMOVED***`.

### 3.3 Caso 2 — o segredo está em UM arquivo específico (ex.: `.env`)

Apague o arquivo do histórico inteiro, mantendo os outros commits:

```bash
cd micshare-clean.git

git filter-repo --path .env --invert-paths --force
```

Para apagar um conjunto de caminhos:

```bash
git filter-repo \
  --path mobile/local.properties \
  --path '**/*.keystore' \
  --path '**/*.jks' \
  --invert-paths --force
```

### 3.4 Caso 3 — o segredo só existe em UM commit

Reescreva apenas aquele commit com `--commit-callback`:

```bash
cd micshare-clean.git
git filter-repo --commit-callback '
  if commit.message.strip() == b"add ci token" {
    blob.data = b"CI_TOKEN=${{ secrets.CI_TOKEN }}"
  }
' --force
```

### 3.5 Caso 4 — remover um arquivo grande de terceiros (opcional)

Só com o mantenedor ciente — é o único caso em que o tamanho do repo muda de
verdade:

```bash
cd micshare-clean.git
git filter-repo --path mobile/third_party/opus --invert-paths --force
```

**Atenção:** isso quebra o build Android (o `CMakeLists.txt` faz
`add_subdirectory` do libopus). Só faz sentido junto com a estratégia de
re-vendorizar descrita em `mobile/third_party/opus/UPSTREAM.md`.

### 3.6 Publicar

```bash
cd micshare-clean.git

# confirme antes: o que vai subir
git log --oneline -5
git rev-list --all --objects | wc -l

git remote add origin https://github.com/dellannegabryel-commits/Micshare.git
git push --force --mirror origin
```

Se houver **tags** que precisam sumir junto:

```bash
git push origin --delete <tag-antiga>
```

Depois do `--force --mirror`, os **GitHub Actions Secrets não mudam** — por
isso a rotação da seção 2 é obrigatória e independente.

### 3.7 Limpeza local

```bash
# apaga o clone antigo (que tem o segredo no .git) e o mirror limpo
rm -rf ~/path/para/o/clone/antigo
rm -rf micshare-clean.git
```

### 3.8 O que ainda pode sobrar no GitHub

Mesmo depois do `--force --mirror`:

- **Objetos pendurados** ficam acessíveis pelo SHA até o GC do GitHub rodar
  (semanas). Se o segredo for reutilizado, a rotação já o invalidou — é o
  motivo de rotacionar primeiro.
- **Cache de PRs e de visualização**: podem reter o conteúdo antigo.
- **Clones de terceiros**: fora do seu controle.
- **Logs do GitHub Actions**: se o segredo foi impresso no log de um job, o
  log persiste mesmo após deletar o run (é preciso pedir a remoção ao
  suporte do GitHub).

---

## 4. Checklist de fechamento

- [ ] Segredo rotacionado no emissor (chave trocada, token revogado).
- [ ] Segredos do GitHub Actions atualizados.
- [ ] `gitleaks detect --log-opts="--all"` limpo no clone limpo.
- [ ] `--force --mirror` publicado.
- [ ] Tags obsoletas removidas.
- [ ] Clone local antigo apagado.
- [ ] Time avisado para reclonar (`git clone` novo; `git fetch` não basta).
- [ ] Entrada no `CHANGELOG.md` (sem o valor do segredo).
- [ ] Secret scanning nativo do GitHub ligado.
