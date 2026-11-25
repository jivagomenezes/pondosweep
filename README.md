# Espaço

App de Mac (SwiftUI + Liquid Glass, macOS 26+) para ver o que ocupa espaço no disco. Interface em inglês por padrão e em português quando o Mac está em português (`L("en", "pt")` em `L10n.swift`).

- **Mapa de blocos (treemap):** cada bloco é proporcional ao tamanho. Mostra 2 níveis de pastas. Duplo clique abre a pasta, clique seleciona, botão direito mostra as ações.
- **Lista em árvore** com barras de proporção (estilo TreeSize) e aba **Maiores arquivos**.
- **Divisão por tipo:** apps, vídeos, áudio, imagens, documentos, instaladores, código, caches e outros.
- **Mac inteiro:** analisa o volume de Dados e mostra quanto ficou "fora da análise" (macOS, snapshots, pastas sem permissão).
- **Lixeira:** só move para a Lixeira, com confirmação, e só itens dentro da pasta pessoal ou de /Applications.

Para ver tudo em "Mac inteiro", dê **Acesso Total ao Disco** ao Espaço em Ajustes → Privacidade e Segurança.

## Build

    bash scripts/build.sh            # gera dist/Espaço.app
    bash scripts/build.sh --install  # e instala em /Applications

Autoteste sem abrir janela: `.build/debug/Espaco --self-check <pasta>`.
