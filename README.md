# PR Pulse

App nativo para acompanhar os seus pull requests abertos no GitHub. Um clique na barra de menus abre imediatamente os PRs com review, CI e merge. Um dashboard independente em grade está disponível como opção. SwiftUI, macOS 14+, sem login no app: usa a conta ativa do GitHub CLI (`gh`). As atualizações do aplicativo usam Sparkle, com versão fixa e arquivos assinados.

## Instalar

Baixe o `.dmg` mais recente em [Releases](https://github.com/raffaelps/prpulse/releases/latest), abra e arraste **PR Pulse** para a pasta **Applications**. Depois, abra o app pela pasta Aplicativos; ele fica na barra de menus. As próximas versões chegam pelo próprio app (**Buscar atualizações…**).

Requisitos: macOS 14 (Sonoma) ou mais recente e o [GitHub CLI](https://cli.github.com) autenticado (`brew install gh` e `gh auth login`).

Enquanto as releases não forem notarizadas pela Apple, a primeira abertura mostra que o macOS não pôde verificar o app. Nesse caso, abra **Ajustes do Sistema › Privacidade e Segurança** e clique em **Abrir Mesmo Assim**. Isso só é necessário uma vez.

## Releases e instalador

Para enviar o código a `raffaelps/prpulse`, configurar a assinatura dos updates e iniciar a primeira release:

```sh
bash scripts/publish.sh
```

O workflow gera uma versão nova, DMG universal, ZIP assinado e appcast a cada push na `master`. O app inclui **Buscar atualizações…** no menu **…** da top bar e nos ajustes. A primeira instalação de uma versão com Sparkle é manual; depois o próprio app consegue atualizar.

Leia [Publicação, chaves, assinatura Apple e notarização](docs/RELEASING.md) para a configuração inicial e os limites da distribuição sem Developer ID. O script exige um canal público de updates e não altera a visibilidade do repositório.

## Executar

Requer macOS 14 ou posterior, Xcode 26+ com Swift 6 e GitHub CLI instalado. O primeiro build precisa de internet para resolver o Sparkle pelo SwiftPM.

```sh
brew install gh
gh auth login
bash scripts/build.sh
open "dist/PR Pulse.app"
```

Se o `gh` já está autenticado, basta compilar e abrir o app. Não é necessário executar login novamente. O app inicia na barra de menus, sem ícone no Dock e sem abrir o dashboard automaticamente. Clique no ícone para ver o painel rápido com os PRs. O botão **Abrir dashboard** abre a janela maior, independente e redimensionável. Fechar essa janela mantém o monitor disponível na barra de menus. Para usar no dia a dia, mova `dist/PR Pulse.app` para Aplicativos e abra de lá. O início automático pode ser habilitado nos ajustes depois dessa instalação.

Também é possível abrir `Package.swift` no Xcode e executar o produto `PRPulse`.

## O que aparece

- PRs de sua autoria em todos os repositórios acessíveis à conta ativa, incluindo privados e rascunhos.
- Resumo por PR com **review**, **CI** e **merge**, com prioridade para falhas, alterações solicitadas, conflitos e conversas não resolvidas.
- Painel rápido ancorado na barra de menus com linhas compactas, três indicadores por PR (review, CI e merge), busca, filtros e checkbox de drafts. Clique para expandir reviewers e checks sem sair do painel.
- Dashboard opcional com cards em grade adaptável à largura da janela, com repositório, número, título, conversas e três linhas alinhadas de status: review, CI e merge.
- Filtros Todos / Atenção / Prontos na cápsula inferior e busca por título, repositório ou número. O checkbox **Mostrar drafts**, quando marcado, inclui rascunhos junto aos PRs normais; desmarcado, oculta-os. A seleção é salva. Preferências do antigo seletor de drafts são migradas automaticamente.
- O total de abertos inclui todos os PRs; os contadores de atenção e prontos consideram o checkbox de drafts. O ícone da barra de menus continua resumindo todos os PRs.
- O painel rápido mantém seu tamanho ao filtrar ou expandir PRs; só a lista rola. No dashboard, redimensione a janela para mudar a quantidade de colunas. Filtros e busca são compartilhados entre as duas telas, e suas listas voltam ao início ao alterar a seleção.
- Liquid Glass nativo nos controles do painel no macOS 26+, usando `glassEffect`, `GlassEffectContainer` e estilo de botão `.glass`, além do material de janela nativo. Cards usam fundo sólido e textos com alto contraste. No macOS 14/15, mantém a compatibilidade com materiais e controles do sistema.
- No painel rápido, clique no título para expandir os detalhes. No dashboard, clique no título ou status de um card para abrir o painel de detalhes. As duas telas exibem reviewers, solicitações de review de equipes, checks e conversas pendentes. Clique na seta para abrir o PR no navegador; os nomes dos checks abrem seus detalhes.
- Atualização automática configurável entre **1 e 120 minutos**, padrão de **5 minutos**, além de atualização manual (`⌘R`), ao iniciar e ao despertar o Mac.
- Atualizações do próprio app via Sparkle, com verificação automática configurável, validação de assinaturas e interface de instalação/reinício. Essa verificação é independente do intervalo dos PRs e só fica ativa em builds configurados para distribuição.
- Ícone de atenção na barra quando há algo para verificar; `!` quando a atualização falha.
- Alerta do sistema quando um PR fica **pronto para merge**. Clique no alerta para abrir o PR. Só avisa na mudança de estado: PRs que já estavam prontos na primeira consulta ou após trocar de conta não geram alerta, e reabrir o app não repete avisos. Estado desconhecido (falha nos detalhes ou merge ainda sendo calculado pelo GitHub) não conta como mudança. Pode ser desligado nos ajustes; modos Foco do macOS podem silenciar os banners.

## Configuração

A engrenagem abre os ajustes de intervalo, início automático, alerta de PR pronto para merge, hostname e caminho do `gh`. O caminho é detectado no Homebrew de Apple Silicon, Intel e no `PATH`. Para instalações diferentes, informe o caminho absoluto do executável. O hostname aceita GitHub Enterprise, por exemplo `github.suaempresa.com`; autentique previamente com `gh auth login --hostname github.suaempresa.com`.

O app usa a conta ativa por hostname. Para alternar contas, execute `gh auth switch --hostname github.com` no Terminal e atualize o app. Não lê nem salva tokens por conta própria; executa `gh api graphql`, que utiliza as credenciais já disponíveis ao CLI. Preferências são salvas em UserDefaults. Os dados dos PRs ficam em memória, e saídas temporárias das consultas usam arquivos privados removidos após cada comando.

## Como interpretar os indicadores

| Indicador | Origem e comportamento |
| --- | --- |
| Review | `reviewDecision` do GitHub determina aprovado, aguardando ou alterações pedidas. Uma aprovação isolada não significa que todas as regras foram satisfeitas. |
| Aprovações | Conta opiniões mais recentes de cada reviewer. São aprovações observadas, não um contador das aprovações elegíveis exigidas por regras, code owners ou permissões. Não inventa um denominador de aprovações mínimas. |
| Reviewers | Combina reviews recentes, opiniões e pedidos de review. Novo pedido de review fica visível mesmo se existe aprovação anterior. Comentários de bots não contam como aprovação. |
| CI | Usa checks e commit statuses do commit atual. Falha tem prioridade sobre execução. Cancelado, timeout e ação necessária são sinalizados. Ignorado/neutro e ausência de checks aparecem explicitamente. |
| Merge | Usa `mergeStateStatus` e `mergeable`. Só mostra pronto com `CLEAN`, `MERGEABLE` e sem pendências observadas de review, CI ou conversas. `MERGEABLE` sozinho apenas indica ausência de conflitos. Hooks pendentes e estados desconhecidos não aparecem como prontos. |
| Conversas | Conta threads de review ainda não resolvidas, inclusive em diffs antigos. Essas conversas podem exigir ação, mas o bloqueio efetivo continua sendo indicado pelo estado de merge do GitHub. |

O GitHub pode calcular o estado de merge de forma assíncrona: nesse período o app mostra estado desconhecido e consulta novamente na próxima atualização. Checks referem-se ao rollup do commit da ponta do PR, como na API; o app não lista execuções históricas nem workflows sem status associado a esse commit. É um monitor: não faz merge, não resolve conversas e não dispara workflows.

## Falhas e limites

Consultas de PRs, checks, reviewers e threads são paginadas. São consultados até quatro PRs em paralelo. A busca do GitHub limita resultados a 1.000 PRs; o app avisa se esse limite for atingido. Cada processo `gh` tem limite de aproximadamente 40 segundos. As regras de rate limit e permissões são as mesmas da conta do CLI; intervalos maiores reduzem o consumo de API em contas com muitos PRs.

Falhas de rede ou autenticação preservam o último resultado em memória, com aviso de dados desatualizados e horário da última atualização bem-sucedida. Falha nos detalhes de um PR mantém o PR visível com estado desconhecido. Ao alterar host/caminho do CLI, os resultados da conexão anterior são descartados. O intervalo de atualização depende de o app estar aberto e o Mac estar acordado.

Se houver erro, teste no Terminal:

```sh
gh api user --jq .login
gh auth status
"dist/PR Pulse.app/Contents/MacOS/PRPulse" --diagnose
```

Repositórios de organizações com SSO precisam estar acessíveis pelo token já configurado no `gh`.

## Desenvolvimento e validação

```sh
bash scripts/test.sh
bash scripts/build.sh debug
open "dist/PR Pulse.app" --args --demo
```

`--demo` mostra sete PRs fictícios, incluindo um rascunho, com selo DEMO, sem consultar o GitHub. Feche o app e abra sem esse argumento para voltar aos dados reais. Os testes cobrem decisões de status, detecção de PRs que ficaram prontos para merge, paginação, falhas parciais, reviewers, combinação de busca/filtros/checkbox e execução do CLI com saídas maiores que um buffer de pipe.

Estrutura:

- `Sources/PRPulse`: app SwiftUI, barra de menus, painel e preferências.
- `Sources/PRPulseCore`: modelo de status e integração GraphQL via CLI.
- `Tests/PRPulseCoreTests`: testes Swift Testing com respostas simuladas.
- `scripts/build.sh`: compila e empacota um `.app`, inclui o Sparkle e assina os componentes. Usa assinatura ad hoc por padrão ou `CODE_SIGN_IDENTITY` quando configurado.
- `.github/workflows/release.yml`: testes, build universal, DMG, updates assinados e publicação de releases a cada push na `master`.
- `scripts/create-dmg.sh`: monta o instalador `.dmg` estilizado (fundo, ícones e atalho para Applications), igual ao do Kiro Usage.
- `scripts/setup-signing.sh`: grava os secrets de assinatura Developer ID e notarização no GitHub, validando o certificado e a chave antes.
- `scripts/release.sh`: prepara os artefatos de distribuição. `scripts/publish.sh`: configura a primeira publicação usando o `gh`.
- `Resources/AppIcon.png`: arte original do ícone. `scripts/build-icon.sh` gera o `.icns` com resoluções de 16 a 1024 pixels e o build o inclui no app.

O build local usa a arquitetura do Mac por padrão. O workflow distribui um app universal para Intel e Apple Silicon. Developer ID e notarização podem ser configurados nos secrets do repositório; sem essas credenciais, as releases são assinadas ad hoc e não notarizadas. O app não usa App Sandbox, pois precisa executar o `gh` e acessar a autenticação já configurada para o CLI.

## Referências

- [GitHub CLI: gh api](https://cli.github.com/manual/gh_api)
- [GitHub GraphQL: pull requests e decisões de review](https://docs.github.com/en/graphql/reference/pulls)
- [GitHub GraphQL: checks e rollup do commit](https://docs.github.com/en/graphql/reference/commits)
- [Apple: Liquid Glass em views customizadas](https://developer.apple.com/documentation/swiftui/applying-liquid-glass-to-custom-views)

## Licença

[MIT](LICENSE).
