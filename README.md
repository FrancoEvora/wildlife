# Wildlife

Aplicativo nativo para iPhone que acompanha a Canon EOS R5 pela rede local e reúne retorno sonoro, controle de ajustes, transferência de fotografias, diário de campo e análise de imagens.

## Aplicativo para iPhone

- Código SwiftUI e projeto XcodeGen: [`ios/`](ios/).
- Guia das funções, instalação e limites: [`ios/README.md`](ios/README.md).
- Compilação no Codemagic: [`codemagic.yaml`](codemagic.yaml).
- Compilação no GitHub Actions: [`Wildlife iOS`](.github/workflows/ios.yml).

O nome exibido no iPhone é **Wildlife**. O identificador Apple continua `br.com.selva.pro`, e o projeto/esquema interno continua `SELVA`, preservando a configuração de instalação existente.

## Wildlife 2.2

| Área | Funções |
| --- | --- |
| Sessão | Rajada estimada, telemetria, quatro timbres, prévia de rajada, alertas e solicitação de execução com a tela bloqueada. |
| Câmera | Seis perfis editáveis, revisão das alterações, consulta das capacidades CCAPI e confirmação dos valores aplicados. |
| Fotos | Visualizador com ampliação, cópias locais e prévias guardadas, navegação do cartão, seleção e transferência automática após pausa. |
| Campo | Trilha GPS, orientação de ida/volta, abertura de fotos pelos pontos do mapa, ocorrências, riscos, fotos do iPhone, gravações e classificação de sons, GPX e JSON. |
| Análise | Histogramas RGB/luminância, extremos tonais, detalhe aparente, assunto, consulta visual Apple e caderno de espécies. |

A versão 1.0 usada com sucesso no iPhone foi preservada na branch **`stable/wildlife-1.0`**, a 2.0 em **`stable/wildlife-2.0`** e a 2.1 em **`stable/wildlife-2.1`**. As atualizações são desenvolvidas e compiladas em **`wildlife-v2`** antes de atualizar a `main`. O núcleo de cadência original foi mantido.

## Gerar o IPA para Windows e Sideloadly

1. No Codemagic, selecione o repositório **FrancoEvora/wildlife**, a branch da versão desejada e a configuração por `codemagic.yaml`.
2. Execute **Wildlife - verificar compilacao** (`wildlife-check`).
3. Após sucesso, baixe o artefato **`Wildlife.ipa`**. Ele contém `Payload/SELVA.app` e pode ser assinado pelo Sideloadly no Windows, como na instalação anterior.

O build também fornece `Wildlife-unsigned.app.zip` e o log. Se o serviço agrupar os artefatos em um ZIP, extraia-o e use o arquivo `.ipa` de dentro. O ZIP da aplicação e o código-fonte não são o IPA.

No GitHub Actions, o artefato **Wildlife-iPhone** agrupa o IPA e o `.app.zip`. O workflow pode ser iniciado manualmente; alterações em `ios/` na branch `wildlife-v2` também o executam.

O workflow opcional **Wildlife - TestFlight** exige a integração App Store Connect `R5Link` e a assinatura apropriada. Ele não é necessário para o caminho que já funcionou com Sideloadly.

## Estrutura

O app nativo está em `ios/`. Os arquivos web existentes continuam na raiz; a documentação anterior está em [`docs/README-web.md`](docs/README-web.md).

Wildlife é independente e não possui afiliação oficial com a Canon.
