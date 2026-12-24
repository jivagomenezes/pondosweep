# Espaço

**Veja o que está enchendo o seu Mac.** Um mapa do espaço em disco, de código aberto, feito com SwiftUI e Liquid Glass.

[English](README.md) · [Segurança](SECURITY.md) · [Licença MIT](LICENSE)

![Espaço mostrando o mapa de uso do disco](docs/screenshot.png)

- **Mapa de blocos:** cada bloco tem o tamanho do espaço que ocupa. Duplo clique entra na pasta.
- **Lista em árvore** com barras de proporção e uma aba com os **maiores arquivos**.
- **A conta do disco fecha:** macOS, swap e áreas protegidas aparecem como blocos, com os números do próprio macOS.
- **Cópias contadas uma vez:** clones do APFS e hard links dividem o mesmo espaço e não são somados de novo.
- **Inglês e português**, conforme o idioma do Mac.

Precisa do macOS 26 ou mais recente. Funciona em Apple Silicon e Intel.

## Transparência: o que ele acessa e por quê

Para mapear o disco inteiro, o Espaço pede **Acesso Total ao Disco**, a permissão de arquivos mais ampla do macOS. Você deve saber exatamente o que um app faz com ela.

| | O que o Espaço faz | Onde está no código |
|---|---|---|
| **Lê** | Nome, tipo, tamanho e pasta de cada arquivo | [`Scanner.swift`](Sources/Espaco/Scanner.swift) |
| **Lê** | Tamanho de cada volume do disco, pelo `diskutil` da Apple (só os comandos de listar e informar) | [`Access.swift`](Sources/Espaco/Access.swift), `DiskBreakdown` |
| **Verifica** | Se o acesso está ligado, tentando abrir pastas como `~/Library/Safari`. Fecha sem ler | [`Access.swift`](Sources/Espaco/Access.swift), `DiskAccess.hasFull` |
| **Muda** | Move um item para a Lixeira, um por vez, depois de você confirmar | [`AppModel.swift`](Sources/Espaco/AppModel.swift), `performTrash` |
| **Nunca** | Lê o conteúdo dos seus arquivos | |
| **Nunca** | Envia nada: não há código de rede, conta, estatísticas de uso nem atualização automática | |
| **Nunca** | Apaga de vez, esvazia a Lixeira ou pede a sua senha | |

A análise fica na memória e some quando você fecha o app. O Espaço não grava lista nem histórico dos seus arquivos; o próprio macOS pode lembrar o tamanho e a posição da janela.

### O que a permissão permite de verdade

O macOS não tem uma permissão "só tamanhos". Tecnicamente, o Acesso Total ao Disco permitiria a qualquer app ler arquivos protegidos. Os limites acima são cumpridos pelo código, não impostos pelo macOS. Por isso o código é aberto, pequeno e sem dependências de terceiros.

A permissão é **opcional**. Sem ela, o Espaço pula as pastas protegidas, avisa que a análise é parcial e não enche a tela de perguntas. Você pode desligá-la quando quiser em Ajustes do Sistema → Privacidade e Segurança → Acesso Total ao Disco.

### Confira você mesmo

```bash
scripts/audit.sh                      # confere o código-fonte
scripts/audit.sh "dist/Espaço.app"    # confere também o app compilado
```

O script reprova se encontrar APIs de rede, leitura do conteúdo de arquivos, exclusão permanente, outras ferramentas ou pacotes de terceiros. Ele roda a cada mudança pelo [GitHub Actions](.github/workflows/build.yml). É uma busca por padrões, não uma prova, e o projeto não passou por auditoria de segurança independente. Para ter mais garantia, leia o código, compile você mesmo ou observe o app com um monitor de rede, como Little Snitch ou LuLu.

### O que continua fechado mesmo com o acesso

- **Pastas só do administrador:** índice de busca, registros e bancos de dados dos serviços do sistema.
- **Cofres trancados pelo macOS:** protegidos pela Proteção de Integridade do Sistema.

O app lista cada uma e explica por que ficou de fora. O tamanho somado aparece como um bloco só.

## Instalar

**Compile você mesmo** (recomendado, precisa do Xcode 26 ou mais recente):

```bash
git clone https://github.com/jivagomenezes/espaco.git
cd espaco
bash scripts/build.sh --install
```

Se você tiver um certificado Apple Development, o script o usa, e o macOS mantém a permissão entre versões.

**Ou baixe um DMG** em Releases, quando houver. Essas versões ainda não são notarizadas pela Apple, então o macOS bloqueia a primeira abertura: vá em Ajustes do Sistema → Privacidade e Segurança e clique em **Abrir Mesmo Assim**. Antes, compare o arquivo com o código de verificação publicado:

```bash
shasum -a 256 -c Espaco-1.2.dmg.sha256
```

## Limites conhecidos

- O tamanho das áreas protegidas é a diferença entre o que o macOS informa e o que deu para listar, então é aproximado.
- Quando cópias dividem o mesmo espaço, só a primeira encontrada mostra o tamanho.
- Google Drive, OneDrive e parecidos ficam de fora, a menos que você ligue a opção.

## Licença

[MIT](LICENSE) © 2026 Jivago Menezes
