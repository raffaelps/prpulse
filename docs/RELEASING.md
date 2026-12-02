# Publicação e atualizações do PR Pulse

O código usa Sparkle 2.10.1 para baixar, verificar, instalar e reiniciar o app a partir de updates assinados. O GitHub Actions gera um DMG universal e um ZIP de atualização a cada push na `master`.

## Primeira publicação

Execute no Terminal do Mac, na pasta do projeto, com Xcode 26+ e `gh` autenticado:

```sh
bash scripts/publish.sh
```

O script:

1. Confere o acesso a `raffaelps/prpulse`, a visibilidade pública e o remote existente.
2. Resolve o Sparkle pela versão fixa do `Package.swift`; o SwiftPM valida o checksum do artefato oficial.
3. Cria ou reutiliza a chave Ed25519 da conta `com.codekoala.prpulse` no Keychain. Exporta um backup privado em `.release-secrets/` com permissões restritas, e grava apenas a chave pública em `Resources/SparklePublicKey.txt`.
4. Configura `SPARKLE_PRIVATE_KEY` como secret do repositório, sem imprimir o valor.
5. Inicializa Git em `master` se necessário. Se o remote já tiver histórico, parte da `master` remota ou, na ausência dela, da `main` remota. Preserva entradas remotas que não fazem parte dos arquivos enviados.
6. Faz commit dos arquivos do projeto e push, sem force push; configura `master` como branch padrão.

O script não muda a visibilidade do repositório. Nesta configuração, o código e o feed precisam estar públicos: o Sparkle consulta o feed HTTPS diretamente. Para código privado, é necessário separar um repositório público de distribuição ou implementar um feed autenticado antes da publicação. Não use um token dentro da URL do feed.

O script interrompe se houver outro remote, alterações já staged ou uma chave pública diferente da identidade existente. Ele não resolve divergências destrutivamente. Se o token clássico do `gh` não puder enviar `.github/workflows`, siga o erro do GitHub e conceda o escopo `workflow` à sessão do CLI.

Guarde um backup seguro da chave privada. Não faça commit, não anexe a issues e não inclua nos artefatos. A chave pública é deliberadamente versionada. A identidade de assinatura não deve ser recriada a cada release: versões instaladas só confiam na chave pública com a qual foram distribuídas.

## O que o workflow publica

[Workflow](../.github/workflows/release.yml): execução em `macos-26`, para push na `master` ou acionamento manual nessa branch.

- Versão de exibição: `1.3.<github.run_number>`.
- Build interno: `1000 + github.run_number`, crescente e superior aos builds locais antigos.
- App universal: arm64 e x86_64, macOS 14+.
- `PRPulse-<versão>.dmg`: abra e arraste **PR Pulse** para **Applications**.
- `PRPulse-<versão>.zip`: arquivo usado pelo Sparkle.
- `appcast.xml`: metadados e assinatura do update, gerados pela ferramenta oficial do Sparkle.
- `SHA256SUMS`: checksums dos arquivos publicados.

As releases ficam em <https://github.com/raffaelps/prpulse/releases>. A release só é publicada depois de testes, build, empacotamento e geração do appcast terem passado. Um rerun não sobrescreve os binários de uma release já publicada; usa seu appcast existente para reparar uma publicação do feed que tenha falhado.

O feed estável é <https://raw.githubusercontent.com/raffaelps/prpulse/updates/appcast.xml>. O workflow atualiza somente a branch `updates` para esse canal; isso não dispara outra release da `master`. Publicações concorrentes usam o SHA do arquivo como controle de conflito e comparam o build antes da escrita: um workflow antigo que termina depois não substitui o feed de uma versão mais nova. Os bytes do XML assinado são preservados sem reformatar.

PRs destinados à `master` executam o workflow CI, sem receber o segredo de assinatura.

## Atualizar pelo próprio app

Depois de instalar o primeiro DMG que inclui Sparkle:

- No painel da top bar, abra **… → Buscar atualizações…**.
- Nos ajustes, use **Atualizações do app → Buscar atualizações…**.
- O toggle **Verificar novas versões automaticamente** controla as verificações do Sparkle. O download e a instalação usam a interface padrão do Sparkle, com confirmação de instalação e reinício.

O intervalo de atualização dos PRs é independente da verificação de versões do app. Arquivos de atualização e feed são assinados; `SUVerifyUpdateBeforeExtraction` e `SURequireSignedFeed` ficam habilitados.

Instale em `/Applications` antes de atualizar. Não execute o app de dentro do DMG, que é somente leitura. Builds anteriores à integração do Sparkle precisam dessa primeira instalação manual; eles não ganham um atualizador retroativamente.

## Assinatura Apple e notarização

A assinatura Ed25519 do Sparkle é obrigatória para os updates. A assinatura Apple Developer ID e a notarização são opcionais nesta configuração, pois dependem de credenciais do proprietário.

Sem Developer ID, os builds são assinados ad hoc e **não notarizados**. O Gatekeeper pode bloquear a primeira abertura de um download. Para distribuição sem esse bloqueio, configure estes secrets:

| Secret | Conteúdo |
| --- | --- |
| `DEVELOPER_ID_P12_BASE64` | Certificado **Developer ID Application** com a chave privada, exportado como P12 e codificado em base64. |
| `DEVELOPER_ID_P12_PASSWORD` | Senha do P12; pode estar vazia se o arquivo não tiver senha. |
| `CODE_SIGN_IDENTITY` | Nome completo ou SHA-1 da identidade Developer ID importada. |
| `NOTARY_KEY_BASE64` | Chave privada P8 da API de notarização, em base64. |
| `NOTARY_KEY_ID` | Key ID dessa chave. |
| `NOTARY_ISSUER_ID` | Issuer ID da equipe Apple. |

Para configurar tudo de uma vez, exporte o certificado e crie a chave da API (passos abaixo) e rode no Terminal:

```sh
bash scripts/setup-signing.sh ~/Desktop/DeveloperID.p12 ~/Downloads/AuthKey_KEYID.p8
```

O script pede a senha do P12 e o Issuer ID, importa o certificado num Keychain descartável como o workflow faz, confirma com a Apple que a chave de notarização funciona e só então grava os seis secrets via stdin, sem exibi-los. `CODE_SIGN_IDENTITY` é gravado como o SHA-1 do certificado: o nome completo pode não ser encontrado pelo `codesign` quando tem acentos.

1. **Certificado:** em **Acesso às Chaves › Meus Certificados**, clique com o botão direito em **Developer ID Application: …** › **Exportar…**, escolha o formato `.p12` e defina uma senha.
2. **Chave da API:** em [App Store Connect › Usuários e Acesso › Integrações › App Store Connect API](https://appstoreconnect.apple.com/access/integrations/api), crie uma chave de equipe com acesso **Developer**, baixe o `AuthKey_<KEYID>.p8` (só é possível uma vez) e anote o **Issuer ID** exibido no topo da página.

O workflow usa um Keychain temporário e o remove ao terminar. As credenciais de notarização devem ser configuradas em conjunto. Com elas, o app é notarizado e recebe o ticket antes do ZIP; o DMG também é notarizado e recebe seu ticket. Não copie esses secrets para o código-fonte.

### Reaproveitar a configuração local do Kiro Usage

O projeto `kiro-usage` usa Developer ID, `xcodebuild archive`/`-exportArchive`, o perfil de notarização `kiro-usage-notary` do Keychain e um DMG estilizado. O PR Pulse aceita esse mesmo perfil local sem exportar suas credenciais de notarização:

```sh
export NOTARY_PROFILE=kiro-usage-notary
export CODE_SIGN_IDENTITY="Developer ID Application: NOME DO TITULAR (TEAMID)"
```

Use o nome ou SHA-1 real do seu certificado, acessível no Keychain. Execute o script de release com as variáveis de versão e Sparkle descritas abaixo. O perfil tem prioridade sobre as credenciais `NOTARY_KEY_*`, que continuam disponíveis para o GitHub Actions. A assinatura Apple do PR Pulse continua sendo feita pelo script de assinatura dos componentes; ele não utiliza o projeto Xcode do Kiro nem altera seus arquivos.

O instalador segue o layout do Kiro Usage: janela de 660×400 com fundo próprio (título, instrução e seta), o app à esquerda e o atalho para Applications à direita, além do ícone do PR Pulse no volume. `scripts/create-dmg.sh` usa o [dmgbuild](https://github.com/dmgbuild/dmgbuild) (versão fixa, instalado em `.build/dmgbuild-venv` na primeira execução), que grava o layout do Finder diretamente no `.DS_Store`; por isso o mesmo visual sai no GitHub Actions, onde o `create-dmg` precisava pular a automação do Finder. A geometria fica em `scripts/dmg-settings.py`. O fundo `Resources/dmg-background.tiff` (1x e Retina) é gerado por:

```sh
swift scripts/make-dmg-background.swift /tmp/bg.png 1
swift scripts/make-dmg-background.swift /tmp/bg@2x.png 2
tiffutil -cathidpicheck /tmp/bg.png /tmp/bg@2x.png -out Resources/dmg-background.tiff
```

O verificador do Kiro consulta a API de releases a cada 24 horas e abre a página da release quando o usuário clica no aviso. No PR Pulse, Sparkle é responsável por validar o download e executar a instalação e o reinício dentro do app.

## Release manual

Depois da configuração inicial, com a chave privada disponível e a chave pública já versionada:

```sh
export PRPULSE_VERSION=1.3.500
export PRPULSE_BUILD=1500
export SPARKLE_PRIVATE_KEY="$(cat .release-secrets/sparkle-private-key)"
bash scripts/test.sh
bash scripts/release.sh
unset SPARKLE_PRIVATE_KEY
```

Escolha um build superior ao último publicado e não reutilize números. O script manual prepara os artefatos; o workflow é a forma recomendada de criar as releases e atualizar o feed.

Para gerar somente o instalador de um app já compilado:

```sh
bash scripts/create-dmg.sh "dist/PR Pulse.app"
```

## Validação sem rede

Em um ambiente sem acesso ao GitHub:

```sh
PRPULSE_OFFLINE_BUILD=1 bash scripts/test.sh
PRPULSE_OFFLINE_BUILD=1 bash scripts/build.sh release
```

Isso valida o app e os testes de metadados/publicação sem baixar Sparkle. O bundle fica em `.build/offline/` e informa que o atualizador não foi incluído. Não é um build distribuível, não valida a integração binária do Sparkle e é recusado pelo script de release. O build normal, os tools reais do Sparkle, o DMG e a atualização instalada precisam ser validados com rede e serviços de disco do macOS disponíveis.

## Referências

- <https://sparkle-project.org/documentation/>
- <https://sparkle-project.org/documentation/programmatic-setup/>
- <https://sparkle-project.org/documentation/sandboxing/>
