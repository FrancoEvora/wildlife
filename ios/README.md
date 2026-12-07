# Wildlife 3.0 para iPhone

Aplicativo SwiftUI para iOS 26 ou superior. Conecta-se à Canon pela CCAPI na rede local; não precisa de um servidor do Wildlife. O identificador continua **`br.com.selva.pro`**, o projeto e o esquema Xcode continuam **`SELVA`**, e o nome exibido é **Wildlife**.

## Começar

1. Conecte o iPhone à rede da câmera e ative a CCAPI.
2. Na aba **Sessão**, confira o endereço. O padrão é `192.168.1.2:8080`.
3. Se quiser alterar configurações, use **Câmera** antes de iniciar o monitoramento.
4. Para registrar o percurso e localizar as fotos, abra **Campo → Iniciar trilha** e permita localização precisa.
5. Inicie o monitoramento na aba **Sessão**. A trilha e o monitoramento têm controles independentes; encerre ambos ao terminar.

Evite outro cliente consumindo simultaneamente a mesma fila de eventos CCAPI.

## Sessão e sons

O padrão mantém **Acompanhar rajada**, 20 sons/s, volume de 85% e sessão de 30 minutos. O menu permite três beeps no início da rajada, um beep por atualização e silêncio. Há prévia de três disparos separados e de oito disparos na cadência escolhida.

| Timbre | Comportamento |
| --- | --- |
| Beep original | 1500 Hz, 24 ms; padrão preservado da versão validada. |
| Beep grave | 900 Hz, 20 ms. |
| Obturador mecânico | Amostra real de Canon EOS 5D, repetida conforme a cadência estimada. |
| Rajada esportiva (tipo R1) | Síntese original curta de 22 ms, com dois impulsos; não é uma gravação oficial da R1. |

A amostra mecânica de 164 ms foi disponibilizada por **chrisvink** sob **CC0**. Não é uma gravação da R5. Fonte, licença e processamento estão em [`SELVA/Sounds/NOTICE.md`](SELVA/Sounds/NOTICE.md).

O contador `recordable.recordableshots` é uma estimativa de capacidade; suas quedas são usadas como indício de captura. Não mede o instante físico da exposição. O núcleo limita a fila sonora a 150 ms e descarta sons atrasados. RAW e JPEG do mesmo nome contam como uma fotografia no monitor.

O usuário validou a versão 1.0 com som praticamente simultâneo e tela bloqueada. A versão 3.0 preserva esse mecanismo, mas as novas funções ainda requerem verificação no aparelho. O iOS pode interromper a tarefa contínua; a interface mostra o estado e encerra a sessão quando recebe a expiração.

## Câmera: aplicar ajustes reais

Com a sessão pausada:

1. Abra **Ferramentas → Controles da câmera** e toque em **Consultar câmera**.
2. O app lê os endpoints e valores `ability` disponibilizados pela câmera.
3. Selecione os valores ou prepare um perfil.
4. Revise a lista de mudanças, toque em **Aplicar na câmera** e confirme os valores apresentados.

São consultados velocidade, abertura, ISO, compensação de exposição, balanço de branco, avanço, operação/área AF e modo de exposição. A disponibilidade depende do modelo, firmware, lente e posição dos controles físicos. Itens sem permissão de escrita ficam desabilitados.

Cada alteração faz uma nova leitura das opções, envia `PUT` e lê o valor de volta. O app informa quais alterações foram confirmadas. Se uma falhar, interrompe a sequência: as já confirmadas permanecem aplicadas. Não há repetição automática de comandos de escrita.

Perfis são sugestões preparadas para revisão. Só usam valores anunciados pela câmera; não mudam silenciosamente o dial ou opções indisponíveis. Na aba Sessão, escolher um perfil organiza as referências dos alertas; **Revisar ajustes na câmera** leva à aba de aplicação. Preparar outro perfil descarta escolhas ainda não aplicadas e começa pelos valores lidos da câmera.

| Perfil | Valores sugeridos, quando disponíveis |
| --- | --- |
| Aves em voo | 1/2000 s, ISO automático e Servo AF. |
| Aves pousadas | 1/800 s e ISO automático. |
| Macro | 1/250 s, f/8 e ISO automático. |
| Paisagem | f/8 e ISO 100. |
| Noturna | M, 1 s, f/8 e ISO 100 para cena estática com tripé. |
| Lentes manuais | 1/800 s e ISO automático; foco e abertura ajustados na lente. |

Esses valores são pontos de partida editáveis. O perfil Noturna não se destina a animais em movimento nem a astrofotografia. A troca para M só entra na revisão se for disponibilizada pela câmera. Quando aprovada, é aplicada primeiro; o Wildlife consulta novamente os controles antes dos demais ajustes já revisados. Se o novo modo liberar valores que antes estavam indisponíveis, prepare e revise o perfil novamente. Não são criados registros C1/C2/C3 na câmera.

Grafias numéricas equivalentes, como f/8 e f/8.0, são reconhecidas, mas o comando sempre utiliza um valor que a câmera anunciou. Uma seleção alterada depois da revisão exige nova confirmação. O resultado informa individualmente os valores confirmados por leitura da câmera.

## Fotos: seleção e transferência automática

Consulte cartões e pastas ou veja as fotos recebidas na sessão. A lista distingue os arquivos RAW e JPEG; ambos podem ser transferidos.

- **Original:** preserva os bytes do JPEG, HEIF ou RAW retornados pela câmera.
- **JPEG de visualização:** recebe a imagem `kind=display` da CCAPI; não converte nem substitui o RAW no cartão.
- **Arquivos do Wildlife:** salva em `WildlifePhotos`, visível em Arquivos → No Meu iPhone → Wildlife.
- **Fotos do iPhone:** solicita permissão para adicionar imagens e mantém também a cópia local. Se o Fotos não aceitar um formato, o original continua disponível em Arquivos.

Na transferência automática, somente novos arquivos anunciados depois da referência inicial entram na fila. O padrão espera **3 segundos sem atividade de captura**. Uma nova queda do contador cancela o download em curso e o recoloca na fila, para priorizar a resposta sonora. A fila é limitada a 300 itens; consulte o cartão para selecionar os demais. A transferência pode consumir largura de banda e deve ser conferida em rajadas reais no seu equipamento.

Pausar a sessão pausa as transferências; é possível retomá-las pela aba Fotos. Fechar o app interrompe downloads pendentes; os concluídos e o histórico permanecem salvos. O app não apaga arquivos da câmera.

Use **Analisar prévia** para uma revisão rápida. Originais JPEG/HEIF/PNG já salvos têm **Analisar original**, que lê o arquivo e os metadados antes de reduzir a imagem para processamento. RAW/CR3 pode exigir a prévia JPEG, conforme o suporte do decodificador do iPhone.

### Abrir uma fotografia e ver antes de transferir

Na aba **Fotos**, toque no olho ao lado de um arquivo. Em **Campo**, toque no marcador de câmera ou no registro fotográfico; o mesmo visualizador é aberto. Fotografias históricas também podem ser abertas no mapa da orientação de uma trilha salva. O visualizador permite ampliar, mover a imagem, consultar sua origem, compartilhar uma cópia local e abrir a análise.

A busca começa pelas transferências existentes no iPhone, com o mesmo caminho completo e endereço CCAPI. Em seguida, procura uma prévia já guardada. Se não houver uma imagem legível, **Carregar prévia da câmera** consulta somente o JPEG de visualização ou a miniatura. O original só entra na fila quando você escolhe transferi-lo. Desligue a transferência automática se quiser escolher cada arquivo depois de visualizar.

As prévias abertas podem permanecer disponíveis sem conexão. O armazenamento dessas cópias é limitado a 200 imagens e 150 MiB, removendo as menos recentemente usadas ao atingir o limite; isso não apaga originais transferidos nem diários. A imagem exibida é renderizada com até 4.096 px no lado maior; compartilhar um original local preserva seus bytes.

Registros antigos sem endereço da câmera só abrem automaticamente uma cópia local quando a associação for única. Correspondências ambíguas são informadas; o nome isolado do arquivo não é usado para escolher outra fotografia. A origem registrada identifica um endereço CCAPI, não o número de série físico da câmera. Sem cópia local ou prévia guardada, é necessário conectar a câmera para consultar a imagem.

## Campo: trilhas, fotos e ocorrências

**Iniciar trilha** ativa o GPS de forma explícita. O percurso pode continuar com a tela bloqueada usando a permissão de localização do iOS, com indicador do sistema. **Parar trilha** desliga o acompanhamento do GPS. Uma nova saída preserva a anterior no histórico.

As notificações de novos arquivos criam pontos fotográficos automaticamente enquanto o monitoramento estiver ativo. A coordenada é a posição do **iPhone próxima do recebimento da notificação**, não um GPS medido na câmera durante a exposição. O registro conserva o horário e a precisão; posições com mais de 30 segundos ou precisão horizontal pior que 100 m não são associadas como atuais. Sem posição válida, a foto fica no diário sem coordenada. A associação fica no diário; o aplicativo não escreve coordenadas no RAW/JPEG original nem altera o cartão da câmera.

Registros manuais incluem:

- Avistamento, com espécie informada pelo usuário.
- Ocorrência de segurança.
- Área de risco, como ponto ou círculo de 25 a 1.000 m.
- Apoio/descanso e anotações.

É possível indicar severidade, observações e associação à última foto. São registros pessoais; o app não envia alertas externos ou solicita socorro.

O mapa mostra trilhas e marcadores recentes, enquanto **GPX** e **JSON** exportam os dados completos. O mapa de fundo pode precisar de internet; os registros GPS e o diário são locais. Uma lacuna longa de GPS inicia outro segmento para não desenhar um percurso fictício. Interrupções do app preservam os dados já salvos e exigem retomada explícita da trilha.

### Refazer uma trilha salva

Abra **Campo → Histórico**, escolha uma saída e toque em **Refazer esta trilha**. Escolha **Ida** ou **Volta** e depois **Iniciar orientação**. O aplicativo mostra o traçado salvo, rumo geográfico, distância até uma referência adiante, distância restante registrada, progresso e afastamento do percurso. Registros históricos de risco e segurança aparecem no mapa e podem ser consultados.

A trilha de referência fica preservada. Quando não houver outra saída gravando, a orientação cria uma nova saída e solicita o GPS. Ao trocar de aba ou voltar ao diário, o progresso permanece ativo; **Retomar orientação** reabre o acompanhamento. **Encerrar orientação** não desliga o GPS: use **Parar trilha** em Campo ao terminar. Encerrar completamente o aplicativo exige iniciar a orientação novamente.

O acompanhamento segue os pontos salvos, sem serviço de rotas, voz ou cálculo de atalhos. O rumo é relativo ao norte e não acompanha a orientação física do telefone. A leitura de GPS precisa estar recente, com precisão de até ±35 m; saltos incompatíveis não avançam o progresso. Lacunas de GPS permanecem separadas e exigem decisão explícita para orientar ao próximo trecho. O traçado não garante acesso ou condições atuais do terreno; o mapa de fundo pode precisar de internet.

### Fotos do iPhone e sons nos registros

Em **Campo → Registrar**, a seção **Fotos e sons** aceita até quatro anexos. **Anexar foto do iPhone** abre a seleção da Fototeca e cria uma cópia JPEG de até 2.048 px; a imagem original não é alterada. O local do registro continua sendo o GPS do iPhone no momento do registro, não o EXIF da foto selecionada.

**Gravar som do ambiente** solicita acesso ao microfone apenas após o toque e salva até dois minutos em M4A. A gravação termina ao sair do aplicativo ou bloquear a tela. Cada anexo pode ser ouvido ou compartilhado. Para proteger a resposta sonora da câmera, pause sua sessão e aguarde a prévia antes de gravar, reproduzir ou classificar áudio de campo.

**Identificar tipos de som** usa o classificador local Apple SoundAnalysis e registra sugestões gerais, como vocalização de ave, água ou vento, com scores e instantes. Esses rótulos não identificam a espécie. Para pesquisar espécies pelo canto, use **Compartilhar → Salvar em Arquivos** e **Identificar espécies no BirdNET**. O site oficial abre no navegador e exige escolher a gravação exportada; o Wildlife não envia áudio automaticamente nem importa os resultados. As sugestões precisam de conferência.

As cópias dos anexos ficam no iPhone. JSON/GPX exportam suas referências e metadados, não incorporam o conteúdo dos JPEGs/M4As; compartilhe esses arquivos pelos detalhes do registro. Diários da 2.0 continuam legíveis sem anexos.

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

Os testes puros cobrem a cadência existente, deduplicação RAW/JPEG, capacidades e caminhos CCAPI, GPS/GPX, orientação com inversão/loops/lacunas/saltos, compatibilidade dos diários, caminhos de anexos e medidas de imagem. A compilação iOS verifica as APIs e a interface. A confirmação com a câmera física continua necessária para controles, transferência sob carga, permissões, gravação e desempenho durante uma trilha.

## Referências

- [Canon: funções CCAPI](https://developercommunity.usa.canon.com/s/article/CCAPI-Function-List)
- [Apple: Visual Look Up](https://developer.apple.com/documentation/visionkit/imageanalysisinteraction/interactiontypes/visuallookup)
- [Apple: classificação de imagens](https://developer.apple.com/documentation/vision/vnclassifyimagerequest)
- [Apple: escala da avaliação estética](https://developer.apple.com/documentation/vision/vnimageaestheticsscoresobservation/overallscore)
- [GBIF: API de espécies](https://techdocs.gbif.org/en/openapi/v1/species)
- [Gravação mecânica e licença](https://freesound.org/people/chrisvink/sounds/270435/)
- [Canon R1: obturador e aviso sonoro](https://cam.start.canon/en/C018/manual/html/UG-03_Shooting-1_0330.html)
- [Apple: classificação de sons](https://developer.apple.com/documentation/soundanalysis/classifying-sounds-in-an-audio-file)
- [BirdNET: identificação no navegador](https://birdnet.cornell.edu/demo/)

Wildlife usa identidade própria e não possui afiliação oficial com a Canon.


## Recursos da versão 3.0

As abas principais são **Sessão**, **Fotos**, **Campo** e **Ferramentas**. Todos os recursos novos estão documentados em [RELEASE-3.0.md](RELEASE-3.0.md). A atualização mantém os arquivos da versão 2.2 e acrescenta apenas campos opcionais aos modelos antigos.

A compilação executa 12 grupos de verificações Swift: captura, câmera/perfis, prévias, diário, orientação, anexos, pixels, gestão/importação de trilhas, astronomia/fotometria, óptica/EXIF, bioacústica e privacidade/relatórios. O build completo usa Xcode 26.3 no runner macOS do GitHub Actions. Verificações com a câmera Canon, GPS real, permissões, clima e fotômetro dependem do aparelho e ambiente do usuário.


## Wildlife 3.1 — revisão de usabilidade

- **Trilhas:** ações **Abrir / Renomear / Excluir** sempre visíveis; renomeação em tela própria, exclusão com confirmação. Registros anteriores continuam legíveis.
- **Cliques na trilha:** número de exposições **estimadas pelas reduções do contador CCAPI** enquanto a gravação GPS estiver ativa. Não é contagem física de pressões no botão. Fotos são arquivos anunciados pela Canon, separados do contador. Trilhas antigas sem medição exibem "não medido".
- **Identificação → caderno:** no painel Busca Visual, digite ou cole o nome recebido na interface Apple e toque em **Usar identificação no caderno**. A origem da foto e a hipótese são levadas ao formulário. Na análise por Vision, toque em **Usar** ao lado de uma sugestão genérica, ou **Registrar espécie desta imagem**. O painel proprietário da Apple não fornece à aplicação o nome automaticamente; a confirmação da espécie é sempre sua.
- **Foto original:** prévia e ficha de foto oferecem o botão principal **Baixar ORIGINAL para o iPhone**; a lista da câmera ganhou ação direta por arquivo e seleção de originais independentemente da opção de prévia. Os bytes originais são guardados em Arquivos (e enviados ao Fotos quando você escolheu esse destino e o iOS aceita o formato).
- **Comparação:** **Comparar as 12 últimas fotos** e **Comparar até 24 fotos recentes**, sem seleção manual. A escolha arquivo a arquivo fica recolhida. A análise é feita sobre cópias locais e não descarta arquivos.
- **Fotômetro:** selecione assunto e abertura real da lente; a partir de EV100 refletido, o Wildlife sugere velocidade de referência e ISO padronizado, mostra os limites de luz e permite **Revisar estes ajustes na R5**. A revisão lê as capacidades reais da Canon e só prepara valores divulgados pela CCAPI; aplicar continua exigindo confirmação humana.

Os cálculos são estimativas, não substituem exposímetro calibrado ou testes ópticos. A integração de captura, GPS, interface Apple, câmera real e a estabilidade em segundo plano ainda devem ser validadas em campo.


## Wildlife 4.0 — controles remotos Canon R5

Nova central em **Ferramentas → Controle remoto R5**, com Live View JPEG, disparo, AF, deslocamento de foco, vídeo, intervalômetro, detector simples de movimento e HDR de três exposições. Inclui ajustes avançados adicionais na tela de controles e editor de qualidade RAW/JPEG quando a estrutura de opções é anunciada pela Canon.

O monitoramento sonoro deve ser pausado antes do controle remoto para preservar a latência do obturador. As ações são condicionadas aos métodos e URLs anunciados pela R5 e não dispensam testes físicos. Consulte [RELEASE-4.0.md](RELEASE-4.0.md) para o manual, limitações e validações.

**Presets por lente (v4.0):** a aba Ferramentas inclui cadastro de presets por lente com valores lidos diretamente da R5. O aplicativo só prepara valores presentes na tabela de capacidades atual e exige confirmação de aplicação. Consulte o guia de v4.0.
