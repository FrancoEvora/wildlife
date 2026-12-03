# Wildlife para iPhone

Projeto nativo SwiftUI para iOS 26 ou superior, sem dependências de execução externas. O aplicativo acompanha os eventos CCAPI da Canon EOS R5 e oferece retorno sonoro para fotografia em campo.

## Configuração padrão

- Modo **rajada estimada**, a 20 beeps por segundo.
- Timbre eletrônico de 1500 Hz, com 24 ms por beep.
- Prévia sonora com três beeps.
- Endereço da câmera: `192.168.1.2:8080`, ajustável na interface.

O contador `recordable.recordableshots` representa uma estimativa de capacidade. Sua queda é usada como sinal aproximado de atividade; não fornece o instante físico da exposição. Os arquivos recebidos são contados separadamente, com deduplicação de RAW e JPEG pelo caminho base. A fila sonora é limitada a 150 ms e pode descartar sons atrasados.

## Uso

Conecte o iPhone à rede CCAPI da câmera, permita o acesso à rede local e inicie a sessão. Evite outros clientes consultando simultaneamente a mesma fila de eventos. O monitoramento usa a rede local e não depende de acesso à internet.

O aplicativo inclui perfis de som, telemetria fornecida pela câmera, alertas, modo de campo com tela escurecida, localização sob demanda, diário de arquivos, exportação de relatório JSON e consulta da última miniatura após pausar a sessão.

Eventos acumulados na conexão ou depois de uma lacuna são usados como referência, para reduzir avisos antigos. Fotos feitas durante essas lacunas podem não ser contadas. As consultas à câmera nesta versão são somente leitura; o intervalômetro remoto não faz parte deste projeto nativo.

## Segundo plano

Ao iniciar uma sessão, o aplicativo solicita uma tarefa `BGContinuedProcessingTask` do iOS 26. A duração selecionada organiza a sessão, mas não garante tempo de execução concedido pelo sistema. O iOS pode negar, suspender ou expirar a tarefa; o status é mostrado na interface.

A sessão de áudio reproduz os avisos reais. O funcionamento com a tela bloqueada precisa ser validado no aparelho e não é garantido. O modo de campo é a alternativa com a tela ligada e escurecida.

## Compilação pelo Codemagic

O arquivo [`../codemagic.yaml`](../codemagic.yaml) fica na raiz do repositório e define `ios` como diretório de trabalho.

| Workflow | Finalidade |
| --- | --- |
| `wildlife-check` | Executa os testes do núcleo, gera o projeto Xcode e compila sem assinatura. |
| `wildlife-testflight` | Configura a assinatura, gera o IPA e envia ao App Store Connect usando a integração `R5Link`. |

Use primeiro `wildlife-check`. Para o fluxo assinado, configure no Codemagic a integração App Store Connect chamada **R5Link**, o certificado e o perfil de distribuição. O aplicativo também precisa estar cadastrado no App Store Connect com o Bundle ID **br.com.selva.pro**. Após o processamento do build pela Apple, adicione-o ao grupo apropriado do TestFlight.

O projeto e o esquema Xcode internos continuam **SELVA**, e o identificador Apple permanece **br.com.selva.pro**. O nome comercial e o nome exibido no iPhone são **Wildlife**.

## Compilação local em um Mac

Com Xcode 26 ou superior e XcodeGen instalados, execute a partir desta pasta:

```bash
swiftc SELVA/Core.swift Tests/main.swift -o /tmp/wildlife-tests
/tmp/wildlife-tests
xcodegen generate
xcodebuild -project SELVA.xcodeproj -scheme SELVA -configuration Release -sdk iphoneos -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO -derivedDataPath build build
```

O workflow manual `Wildlife iOS`, em GitHub Actions, executa as mesmas etapas em um Mac na nuvem.

## Verificação no aparelho

Após obter a compilação assinada, confira reprodução e pausa do áudio, rajadas curtas e longas, reconexão Wi-Fi, restauração do brilho, telemetria, localização, exportação e miniaturas. Para segundo plano, confirme o status da tarefa e compare o comportamento antes e depois de bloquear a tela por diferentes intervalos.

Os manifests e caminhos foram verificados localmente nesta integração. Não foi executada compilação iOS, assinatura ou teste físico nesta etapa.

Wildlife usa identidade visual própria e não possui afiliação oficial com a Canon.
