# Wildlife

Aplicativo nativo para iPhone que acompanha eventos da Canon EOS R5 pela rede local e reproduz avisos sonoros durante as rajadas.

## Aplicativo para iPhone

- Código SwiftUI e projeto XcodeGen: [`ios/`](ios/).
- Documentação de uso, assinatura e limitações: [`ios/README.md`](ios/README.md).
- Configuração de compilação na nuvem: [`codemagic.yaml`](codemagic.yaml).
- Compilação manual pelo GitHub Actions: [`Wildlife iOS`](.github/workflows/ios.yml).

O nome exibido no iPhone é **Wildlife**. O identificador Apple continua `br.com.selva.pro`, e o projeto/esquema interno continua `SELVA`, preservando a configuração de assinatura existente.

## Primeiro build no Codemagic

1. Adicione o repositório **FrancoEvora/wildlife** ao Codemagic.
2. Selecione configuração por **codemagic.yaml** e a branch **main**.
3. Execute o workflow **Wildlife - verificar compilacao** (`wildlife-check`). Ele gera o projeto Xcode, executa os testes do núcleo e compila sem assinatura.
4. Depois de validar a compilação, configure a integração App Store Connect **R5Link**, o certificado e o perfil de distribuição para `br.com.selva.pro`.
5. Execute **Wildlife - TestFlight** (`wildlife-testflight`) para gerar o IPA e enviá-lo ao App Store Connect. A distribuição para grupos do TestFlight é uma etapa posterior; não há envio automático para revisão da App Store.

O workflow sem assinatura verifica a compilação e gera um artefato `.app.zip`; ele não instala o aplicativo no iPhone. A instalação pelo TestFlight depende de uma compilação assinada e processada pela Apple.

## Estrutura do repositório

O app nativo está em `ios/`. Os arquivos web já existentes continuam na raiz; a documentação anterior foi preservada em [`docs/README-web.md`](docs/README-web.md).

## Estado da validação

Os manifests YAML, plist e JSON e os caminhos de compilação foram verificados localmente. A compilação com o SDK iOS, a assinatura e os testes com a câmera e o iPhone ainda precisam ser executados.

Referências: [configuração YAML do Codemagic](https://docs.codemagic.io/yaml-basic-configuration/yaml-getting-started/) e [aplicativos iOS nativos](https://docs.codemagic.io/yaml-basic-configuration/building-a-native-ios-app/).
