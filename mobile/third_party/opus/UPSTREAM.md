# libopus vendorizado

Fonte C do encoder Opus usado pelo app Android (`app/src/main/cpp/opus_jni.c`).

| Campo | Valor |
|---|---|
| Projeto | libopus (Xiph.Org) |
| Versão | **1.6.1** |
| Tag | `https://github.com/xiph/opus/archive/refs/tags/v1.6.1.tar.gz` |
| SHA-256 do tarball | `bf0b97ec7a65890b8db90ef94c4d6c18de12584c3085031953a10986f5917745` |
| Licença | BSD-3-Clause (ver `COPYING`) |
| Fallback de versão | `package_version` (`PACKAGE_VERSION="1.6.1"`), porque o snapshot não tem `.git` |

**1.6.1 é exatamente a versão que o PC compila** — o crate `opus 0.4` usa
`opusic-sys 0.7.9`, que embute a mesma árvore (confirmado por `opus::version()`
no autoteste: `libopus 1.6.1`). Encoder e decoder dos dois lados da rede são o
mesmo código, então não há diferença de comportamento entre plataformas por
versão de biblioteca. iOS não usa isto: codifica pelo `kAudioFormatOpus` do
AudioToolbox, cujo round-trip é validado pelo probe do app antes de Opus entrar
no seletor.

## Por que snapshot vendorizado e não submodule

Os jobs de CI usam `actions/checkout` sem `submodules: true` (4+ lugares entre
`ci.yml` e `release.yml`). Com submodule, um clone sem inicialização builda uma
árvore quebrada em silêncio — o pior tipo de falha de release. O snapshot é
reprodutível offline e diffável.

## O que foi removido do tarball

`dnn/` (15 MB, só usado com `OPUS_DEEP_PLC`/`OPUS_DRED`/`OPUS_OSCE`, todos OFF
por padrão), `tests/`, `doc/`, `training/`, `scripts/`, `meson*`, `m4/`,
`win32/`, `ChangeLog`, `NEWS`, `README*`, `releases.sha2`, `tar_list.txt`,
`autogen.bat`.

Mantidos porque o build CMake os lê: `celt/ silk/ src/ include/ cmake/`,
`*.mk` (as listas de fonte), `Makefile.am`, `configure.ac`, `autogen.sh`,
`opus.pc.in`, `opus-uninstalled.pc.in`, `CMakeLists.txt`, `COPYING`,
`LICENSE_PLEASE_READ.txt`, `AUTHORS`, `package_version`.

## Como re-vendorizar

```bash
V=1.6.2
curl -sL -o /tmp/opus-$V.tar.gz https://github.com/xiph/opus/archive/refs/tags/v$V.tar.gz
sha256sum /tmp/opus-$V.tar.gz          # anote o hash nesta tabela
rm -rf mobile/third_party/opus && mkdir -p mobile/third_party/opus
tar -xzf /tmp/opus-$V.tar.gz -C /tmp
# copie o mesmo conjunto de arquivos listado acima e ajuste package_version
```

Depois disso, rode o autoteste do PC (`cargo test self_test_prova`), os testes
JVM do `OpusPacket` e, num aparelho, o probe do app: é ele que prova que o
binário codifica de verdade, não a versão da biblioteca.
