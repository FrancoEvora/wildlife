# Wildlife 2.0 para iPhone

Aplicativo SwiftUI para iOS 26 ou superior. Conecta-se à Canon pela CCAPI na rede local; não precisa de um servidor do Wildlife. O identificador continua **`br.com.selva.pro`**, o projeto e o esquema Xcode continuam **`SELVA`**, e o nome exibido é **Wildlife**.

## Começar

1. Conecte o iPhone à rede da câmera e ative a CCAPI.
2. Na aba **Sessão**, confira o endereço. O padrão é `192.168.1.2:8080`.
3. Se quiser alterar configurações, use **Câmera** antes de iniciar o monitoramento.
4. Para registrar o percurso e localizar as fotos, abra **Campo → Iniciar trilha** e permita localização precisa.
5. Inicie o monitoramento na aba **Sessão**. A trilha e o monitoramento têm controles independentes; encerre ambos ao terminar.

Evite outro cliente consumindo simultaneamente a mesma fila de eventos CCAPI.

## Sessão e sons

O padrão mantém **Acompanhar rajada**, 20 sons/s, volume de 85% e sessão de 30 minutos. O menu permite três beeps no início da rajada, um beep por atualização e silêncio. A prévia toca três sons.

| Timbre | Comportamento |
| --- | --- |
| Beep original | 1500 Hz, 24 ms; padrão preservado da versão validada. |
| Beep grave | 900 Hz, 20 ms. |
| Obturador mecânico | Amostra real de Canon EOS 5D, repetida conforme a cadência estimada. |

A amostra mecânica de 164 ms foi disponibilizada por **chrisvink** sob **CC0**. Não é uma gravação da R5. Fonte, licença e processamento estão em [`SELVA/Sounds/NOTICE.md`](SELVA/Sounds/NOTICE.md).

O contador `recordable.recordableshots` é uma estimativa de capacidade; suas quedas são usadas como indício de captura. Não mede o instante físico da exposição. O núcleo limita a fila sonora a 150 ms e descarta sons atrasados. RAW e JPEG do mesmo nome contam como uma fotografia no monitor.

O usuário validou a versão 1.0 com som praticamente simultâneo e tela bloqueada. A versão 2.0 preserva esse mecanismo, mas as novas funções ainda requerem verificação no aparelho. O iOS pode interromper a tarefa contínua; a interface mostra o estado e encerra a sessão quando recebe a expiração.

## Câmera: aplicar ajustes reais

Com a sessão pausada:

1. Toque em **Consultar câmera**.
2. O app lê os endpoints e valores `ability` disponibilizados pela câmera.
3. Selecione os valores ou prepare um perfil.
4. Revise e toque em **Aplicar na câmera**.

São consultados velocidade, abertura, ISO, compensação de exposição, balanço de branco, avanço, operação/área AF e modo de exposição. A disponibilidade depende do modelo, firmware, lente e posição dos controles físicos. Itens sem permissão de escrita ficam desabilitados.

Cada alteração faz uma nova leitura das opções, envia `PUT` e lê o valor de volta. O app informa quais alterações foram confirmadas. Se uma falhar, interrompe a sequência: as já confirmadas permanecem aplicadas. Não há repetição automática de comandos de escrita.

Perfis são sugestões preparadas para revisão. Só usam valores anunciados pela câmera; não mudam silenciosamente o dial ou opções indisponíveis. Na aba Sessão, escolher um perfil organiza as referências dos alertas; a escrita é feita explicitamente na aba Câmera.

## Fotos: seleção e transferência automática

Consulte cartões e pastas ou veja as fotos recebidas na sessão. A lista distingue os arquivos RAW e JPEG; ambos podem ser transferidos.

- **Original:** preserva os bytes do JPEG, HEIF ou RAW retornados pela câmera.
- **JPEG de visualização:** recebe a imagem `kind=display` da CCAPI; não converte nem substitui o RAW no cartão.
- **Arquivos do Wildlife:** salva em `WildlifePhotos`, visível em Arquivos → No Meu iPhone → Wildlife.
- **Fotos do iPhone:** solicita permissão para adicionar imagens e mantém também a cópia local. Se o Fotos não aceitar um formato, o original continua disponível em Arquivos.

Na transferência automática, somente novos arquivos anunciados depois da referência inicial entram na fila. O padrão espera **3 segundos sem atividade de captura**. Uma nova queda do contador cancela o download em curso e o recoloca na fila, para priorizar a resposta sonora. A fila é limitada a 300 itens; consulte o cartão para selecionar os demais. A transferência pode consumir largura de banda e deve ser conferida em rajadas reais no seu equipamento.

Pausar a sessão pausa as transferências; é possível retomá-las pela aba Fotos. Fechar o app interrompe downloads pendentes; os concluídos e o histórico permanecem salvos. O app não apaga arquivos da câmera.

Use **Analisar prévia** para uma revisão rápida. Originais JPEG/HEIF/PNG já salvos têm **Analisar original**, que lê o arquivo e os metadados antes de reduzir a imagem para processamento. RAW/CR3 pode exigir a prévia JPEG, conforme o suporte do decodificador do iPhone.

## Campo: trilhas, fotos e ocorrências

**Iniciar trilha** ativa o GPS de forma explícita. O percurso pode continuar com a tela bloqueada usando a permissão de localização do iOS, com indicador do sistema. **Parar trilha** desliga o acompanhamento do GPS. Uma nova saída preserva a anterior no histórico.

As notificações de novos arquivos criam pontos fotográficos. A coordenada é a posição do **iPhone próxima do recebimento da notificação**, não um GPS medido na câmera durante a exposição. O registro conserva o horário e a precisão; posições com mais de 30 segundos ou precisão horizontal pior que 100 m não são associadas como atuais. Sem posição válida, a foto fica no diário sem coordenada.

Registros manuais incluem:

- Avistamento, com espécie informada pelo usuário.
- Ocorrência de segurança.
- Área de risco, como ponto ou círculo de 25 a 1.000 m.
- Apoio/descanso e anotações.

É possível indicar severidade, observações e associação à última foto. São registros pessoais; o app não envia alertas externos ou solicita socorro.

O mapa mostra trilhas e marcadores recentes, enquanto **GPX** e **JSON** exportam os dados completos. O mapa de fundo pode precisar de internet; os registros GPS e o diário são locais. Uma lacuna longa de GPS inicia outro segmento para não desenhar um percurso fictício. Interrupções do app preservam os dados já salvos e exigem retomada explícita da trilha.

## Análise de imagens e espécies

Selecione uma imagem da Fototeca, Arquivos ou da galeria da câmera. O analisador local oferece:

- Histogramas RGB e luminância com 256 níveis.
- Percentuais de pixels próximos do preto (≤2) e do branco (≥253).
- Luminância média.
- Variância do Laplaciano na imagem inteira e nos 50% centrais.
- Assuntos sugeridos pelo classificador Apple Vision.
- Avaliação estética Apple Vision na escala documentada de −1 a +1.
- Velocidade, abertura e ISO do EXIF, quando presentes no arquivo original.

As medidas são calculadas em uma imagem renderizada de 8 bits, reduzida a até 1.024 px. Não medem exposição RAW, recuperação de altas luzes ou foco nos olhos. Textura e ruído podem elevar o índice de bordas; compare imagens do mesmo assunto/enquadramento. A classificação sugere assuntos e a avaliação estética é uma estimativa do modelo, não uma nota objetiva da fotografia.

### Consulta visual e caderno de espécies

A consulta visual opcional usa a interface **Visual Look Up da Apple**, após um toque do usuário. Em aparelhos e regiões compatíveis, pode trazer informações sobre animais e plantas. A disponibilidade e os resultados dependem da imagem, do sistema, do idioma/região e possivelmente da internet. O Wildlife não extrai nem registra uma espécie automaticamente a partir dessa interface.

No **caderno de espécies**, registre a hipótese ou uma identificação confirmada por você, associada à referência da foto. A pesquisa de nomes no **GBIF** envia somente o texto digitado, após você tocar em consultar; não envia foto ou coordenadas. Os registros e a exportação JSON ficam no iPhone.

O histograma, as medidas e o classificador de assuntos não fazem upload da imagem. A consulta visual Apple e a pesquisa de nomes são recursos separados e opcionais. Fotografias e locais sensíveis não são publicados pelo aplicativo.

## Compilar e instalar

### Codemagic

O arquivo [`../codemagic.yaml`](../codemagic.yaml) define `ios` como diretório de trabalho.

| Workflow | Resultado |
| --- | --- |
| `wildlife-check` | Testa os modelos, compila para iPhone sem assinatura e gera `Wildlife.ipa`, `.app.zip` e log. |
| `wildlife-testflight` | Fluxo opcional com assinatura App Store Connect, dependente da integração `R5Link`. |

Para o caminho já usado no Windows, baixe **`Wildlife.ipa`** e instale pelo Sideloadly com a mesma configuração de assinatura anterior. O `.ipa` precisa ser assinado pelo instalador; não é um pacote TestFlight. Preserve o app instalado até confirmar a atualização e exporte os diários que quiser manter antes de remover o aplicativo.

### GitHub Actions ou Mac

O workflow **Wildlife iOS** gera os artefatos **Wildlife-iPhone** e **Wildlife-build-log**. Em um Mac com Xcode 26+ e XcodeGen, execute nesta pasta:

```bash
bash Scripts/test-core.sh
xcodegen generate
xcodebuild -project SELVA.xcodeproj -scheme SELVA -configuration Release -sdk iphoneos -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO -derivedDataPath build build
bash Scripts/package-ipa.sh
```

Os testes puros cobrem a cadência existente, deduplicação RAW/JPEG, capacidades e caminhos CCAPI, GPS e GPX, persistência de modelos e medidas de imagem. A compilação iOS verifica as APIs e a interface. A confirmação com a câmera física continua necessária para controles, transferência sob carga, permissões e desempenho durante uma trilha.

## Referências

- [Canon: funções CCAPI](https://developercommunity.usa.canon.com/s/article/CCAPI-Function-List)
- [Apple: Visual Look Up](https://developer.apple.com/documentation/visionkit/imageanalysisinteraction/interactiontypes/visuallookup)
- [Apple: classificação de imagens](https://developer.apple.com/documentation/vision/vnclassifyimagerequest)
- [Apple: escala da avaliação estética](https://developer.apple.com/documentation/vision/vnimageaestheticsscoresobservation/overallscore)
- [GBIF: API de espécies](https://techdocs.gbif.org/en/openapi/v1/species)
- [Gravação mecânica e licença](https://freesound.org/people/chrisvink/sounds/270435/)

Wildlife usa identidade própria e não possui afiliação oficial com a Canon.
