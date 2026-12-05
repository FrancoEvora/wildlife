# Wildlife

Aplicativo nativo para iPhone que acompanha a Canon EOS R5 pela rede local e reúne retorno sonoro, controle de ajustes, transferência de fotografias, diário de campo e análise de imagens.

## Aplicativo para iPhone

- Código SwiftUI e projeto XcodeGen: [`ios/`](ios/).
- Guia das funções, instalação e limites: [`ios/README.md`](ios/README.md).
- Compilação no Codemagic: [`codemagic.yaml`](codemagic.yaml).
- Compilação no GitHub Actions: [`Wildlife iOS`](.github/workflows/ios.yml).

O nome exibido no iPhone é **Wildlife**. O identificador Apple continua `br.com.selva.pro`, e o projeto/esquema interno continua `SELVA`, preservando a configuração de instalação existente.

## Wildlife 3.0

| Área | Funções |
| --- | --- |
| Sessão | Rajada estimada, telemetria, quatro timbres, prévia de rajada, alertas e solicitação de execução com a tela bloqueada. |
| Câmera | Seis perfis editáveis, revisão das alterações, consulta das capacidades CCAPI e confirmação dos valores aplicados. |
| Fotos | Visualizador com ampliação, cópias locais e prévias guardadas, navegação do cartão, seleção e transferência automática após pausa. |
| Campo | Trilha GPS, orientação de ida/volta, abertura de fotos pelos pontos do mapa, ocorrências, riscos, fotos do iPhone, gravações e classificação de sons, GPX e JSON. |
| Ferramentas | Planejamento de luz, fotômetro do iPhone, laboratório de lentes, análise de imagem, comparação de sequências, trilhas, espécies, sons e relatórios. |
| Trilhas | Renomear, excluir, buscar/ordenar, importar/exportar GPX/KML/KMZ, mapa/satélite, traçado offline, altimetria, retorno e avisos locais de proximidade. |
| Luz | Sol/Lua offline, crepúsculos, janelas douradas/azuis, azimute/elevação, EV100 por exposição do iPhone e previsão opcional. |
| Lentes | Inventário, lentes manuais, metadados EXIF, medições salvas, gráficos por configuração e calculadora óptica. |
| Biodiversidade | Caderno privado com fotos, sons, habitat, comportamento, hipóteses/confirmações, busca, edição e exportação com coordenadas protegidas. |
| Sons e estatísticas | Biblioteca de gravações, espectrograma local, relatórios mensais/anuais e assistente fotográfico por regras explícitas. |

A versão 1.0 usada com sucesso no iPhone foi preservada na branch **`stable/wildlife-1.0`**, a 2.0 em **`stable/wildlife-2.0`** a 2.1 em **`stable/wildlife-2.1`** e a 2.2 em **`stable/wildlife-2.2`**. As atualizações são desenvolvidas e compiladas em **`wildlife-v2`** antes de atualizar a `main`. O núcleo de cadência original foi mantido.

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

## Instalar a atualização

Use o `Wildlife.ipa` do artefato **Wildlife-iPhone** gerado pelo workflow **Wildlife iOS**. No Windows, instale pelo Sideloadly com a mesma conta e identificador usados na versão anterior. O identificador permanece `br.com.selva.pro`; não exclua o aplicativo antes de instalar a atualização, para preservar os dados locais. Exporte os diários importantes antes de atualizar.

O IPA é compilado para iPhone e não tem assinatura de distribuição. A assinatura para instalação continua sendo feita pelo fluxo que o usuário já utiliza no Sideloadly. A versão 3.0 exige iOS 26 ou superior.

Veja [o guia completo da versão 3.0](ios/RELEASE-3.0.md). Não há servidor próprio nem chave de IA embutida. Reconhecimento automático de espécie e avaliação óptica controlada não são alegados: o aplicativo distingue medições, sugestões e confirmações do usuário.
