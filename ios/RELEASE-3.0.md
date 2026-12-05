# Wildlife 3.0 — guia de uso e limites das medições

Aplicativo nativo para iPhone, iOS 26 ou superior. Nome e identificador de instalação preservados: **Wildlife**, `br.com.selva.pro`. Versão 3.0, build 5.

## Encontrar os recursos

| Aba | Conteúdo |
| --- | --- |
| Sessão | Monitoramento da Canon, áudio de disparo, telemetria, perfil e revisão dos controles. |
| Fotos | Cartão da câmera, prévias antes da transferência, seleção e transferências. |
| Campo | Diário, GPS, percurso, fotografias no mapa e ocorrências. |
| Ferramentas | Controles, assistente, sons, luz, fotômetro, lentes, análise, sequências, trilhas, espécies e relatórios. |

## Trilhas

Em **Ferramentas → Minhas trilhas → Histórico**, pesquise, ordene, renomeie ou exclua um diário. A exclusão exige confirmação e preserva fotografias originais, arquivos transferidos e anexos. Encerre a gravação, orientação e sessão de captura que usam uma trilha antes de alterá-la. As exclusões são registradas de forma persistente para que uma gravação pendente não recrie uma trilha removida.

Importe **GPX, KML ou KMZ** pelo seletor de Arquivos. Cada importação cria um percurso separado e mantém a saída corrente. GPX aceita trilhas, rotas e pontos; KML aceita linhas e pontos. KMZ aceita armazenamento simples e DEFLATE. Não são seguidos links externos do arquivo, nem extraídos caminhos para o sistema de arquivos. Importações limitadas a 10 MiB, 25 mil pontos e 5 mil registros. Horários e precisão importados não são considerados medições verificadas pelo Wildlife.

Exporte o percurso selecionado em GPX, KML ou KMZ pelo botão de compartilhamento. Esses arquivos contêm o percurso e, portanto, coordenadas. Fotografias e áudios permanecem arquivos separados. O formato JSON do diário continua disponível em Campo.

**Traçado offline** mostra o percurso vetorial e a altimetria sem conexão. O mapa de fundo e a opção satélite usam o MapKit; não há promessa de download de mapas satelitais ou de curvas de nível. A altimetria utiliza o GPS registrado ou o arquivo importado, sem inventar elevações ausentes.

**Refazer trilha** utiliza o percurso salvo e permite o sentido inverso. Trechos separados não são unidos por um caminho inventado. O retorno ao início mostra distância em linha reta e rumo geográfico; não calcula uma rota segura pelo terreno. A precisão e atualidade do GPS aparecem na interface.

**Avisos de proximidade** são optativos. Ao habilitar, o aplicativo solicita notificações locais e compara sua posição recente com riscos e ocorrências de segurança cadastrados. Não consulta um mapa externo de criminalidade e não envia mensagens de emergência. Os avisos dependem do GPS, usam precisão de até 50 m e evitam repetir a mesma ocorrência por cinco minutos. O texto na tela bloqueada não inclui coordenadas precisas nem suas anotações privadas.

## Luz, Sol e Lua

Escolha o local pelo GPS, pelo primeiro ponto do percurso ou por coordenadas manuais; ajuste a data e o **fuso do local**. O aplicativo calcula offline:

- Nascer/pôr do Sol e duração do dia;
- Crepúsculos civil, náutico e astronômico;
- Janelas douradas e azuis;
- Elevação e azimute do Sol e da Lua;
- Nascer/pôr, fase e fração iluminada da Lua;
- Gráfico da elevação solar ao longo do dia.

Os eventos pertencem ao dia civil selecionado, incluindo dias de 23 ou 25 horas. Há tratamento de dia/noite polar e ausência de eventos. Horários usam horizonte livre ao nível do mar, sem correção de relevo ou obstruções. As janelas são referências de planejamento, não garantia de boa luz ou presença de fauna. Fontes e licença do cálculo estão na própria tela e em [SOURCES-LIGHT.md](SOURCES-LIGHT.md).

**Consultar previsão** é uma ação explícita. Consulta Open-Meteo enviando coordenadas arredondadas a 0,01°, com temperatura, nuvens, precipitação e vento. A última resposta fica guardada com data de consulta; previsão atualizada exige internet. A tela atribui a fonte. O endpoint gratuito utilizado é destinado a uso não comercial; uma distribuição comercial futura precisa rever o serviço e seus termos.

## Fotômetro do iPhone

Abra **Ferramentas → Fotômetro do iPhone** e toque em **Iniciar fotômetro**. A câmera é solicitada somente nessa ação. Enquadre a região relevante, aguarde a exposição estabilizar e, se necessário, congele a leitura. Escolha abertura/ISO de destino para ver a velocidade equivalente.

O EV100 é calculado com abertura, tempo de exposição e ISO reais da câmera do iPhone. A calibração permite comparar o mesmo cartão cinza, sob luz estável, com um instrumento/câmera de referência. É fotometria **refletida aproximada**, dependente do enquadramento e dos limites da exposição automática. Não é medição calibrada de lux, CRI, luz incidente ou temperatura de cor. Nenhuma foto é salva ou enviada pelo fotômetro, e ele fecha ao sair da tela ou perder atividade.

## Lentes e equipamento

Cadastre câmeras, lentes, extensores, filtros e acessórios, inclusive lentes manuais. O cadastro aceita focal, abertura e notas. Excluir um equipamento não apaga fotografias nem medições.

Depois de **Analisar imagem**, escolha **Salvar medição** para vincular os resultados a uma lente. O histórico guarda o EXIF disponível, dimensões, condição de prévia/original, índices de detalhe no centro/periferia e extremos tonais. Dados ausentes podem receber informações manuais identificadas como tal. Os gráficos agrupam medições reais salvas por abertura, focal, velocidade, ISO e extensor.

O índice de detalhe é a variância de um Laplaciano da luminância de uma imagem reduzida para análise. Também responde a textura, ruído, movimento e processamento. Não mede MTF, resolução óptica controlada, precisão do autofoco nem garante foco nos olhos. Compare imagens de mesma cena, enquadramento, escala, iluminação e processamento. O aplicativo não atribui defeitos a uma lente com base nesse índice.

A **Calculadora óptica** apresenta profundidade de campo, hiperfocal, ângulos/campo de visão, equivalência de sensor, efeitos geométricos de extensor e ocupação do assunto em pixels. São estimativas de lente fina; não incluem foco respirante, aberrações, pupilas, distância mínima de foco ou degradação óptica. Pixels sobre o assunto representam ocupação, não resolução efetiva. Veja [OPTICS-SOURCES.md](OPTICS-SOURCES.md).

## Comparar sequências

Escolha até 24 imagens já transferidas para o iPhone. A análise é sequencial, local e cancelável, com miniaturas e abertura no visualizador. Ordene pelo índice de detalhe central/total ou pela proporção de brancos extremos. O agrupamento temporal opcional utiliza data EXIF, mesma origem e pasta, com até dois segundos entre imagens adjacentes.

Horário ausente não é substituído por data de transferência. Um grupo temporal não comprova que as imagens pertencem à mesma rajada física. A classificação ajuda na revisão; não escolhe automaticamente a melhor postura, não confirma foco nos olhos e não exclui arquivos. O trabalho é interrompido ao iniciar a sessão de captura ou ao entrar em segundo plano.

## Espécies e gravações

O **Caderno de espécies** registra nome científico/popular, data, habitat, comportamento, notas, local opcional e vínculo com uma foto Canon. Pode anexar fotos do iPhone e gravar sons. Registros antigos continuam legíveis. Há busca, edição, exclusão com confirmação e exportação JSON/CSV. A exclusão do registro preserva os arquivos de mídia.

A consulta GBIF envia apenas o nome digitado e retorna referências taxonômicas. A classificação visual Apple sugere assuntos e o recurso nativo de consulta visual pode ajudar na pesquisa. Nenhum desses resultados é promovido automaticamente a confirmação de uma espécie. **Confirmada por mim** representa a revisão do usuário.

As coordenadas ficam protegidas por padrão. Para incluí-las no arquivo exportado, é necessário liberar o local do registro e ativar a inclusão na exportação. Trocar a opção ou alterar o caderno invalida uma exportação previamente preparada. Textos são escapados no CSV para evitar execução de fórmulas por planilhas.

A **Biblioteca de sons** reúne as gravações dos diários e do caderno. Permite ouvir, compartilhar e gerar um espectrograma local. A prévia analisa até 240 janelas Hann de 2.048 amostras distribuídas pelo áudio e mostra amplitudes relativas em dBFS, frequência e duração. Trechos entre as janelas podem não aparecer. Não equivale a nível de pressão sonora calibrado nem identifica uma espécie pela frequência.

A classificação de som local sugere categorias. Para pesquisar uma espécie pelo canto, o fluxo BirdNET abre no navegador, com importação manual da gravação salva em Arquivos. O Wildlife não envia áudio automaticamente nem importa/valida o resultado. O usuário pode registrá-lo no caderno como hipótese e revisar.

## Assistente e relatórios

O **Assistente fotográfico** combina assunto escolhido, focal/recorte, apoio, leitura de ISO e extremos tonais da imagem analisada. Usa regras locais declaradas, sem modelo de linguagem, servidor ou assinatura. Permite encaminhar um perfil à revisão dos controles; não aplica mudanças automaticamente.

As **Estatísticas de campo** reúnem saídas gravadas, distância, tempo com GPS contínuo, fotos, ocorrências, nomes no caderno e medições salvas. Gráficos por mês e hora do dia usam dados efetivos. Percursos importados ficam fora dos totais de atividade, evitando que importar uma cópia simule uma saída. Relatórios de texto e CSV não contêm coordenadas.

Horários de fotos da Canon continuam sendo horários de **recebimento no iPhone**, não de exposição física. A posição no mapa é uma associação aproximada; o aplicativo não grava GPS no EXIF da fotografia original. Quantidade de fotos por hora também depende do esforço de fotografia, e não mede isoladamente a atividade da fauna.

## Atualizar e validar no aparelho

Instale o IPA pelo Sideloadly com a mesma conta e identificador da versão já usada. **Não apague o aplicativo antes de atualizar.** Exporte os diários importantes primeiro. O projeto continua usando `br.com.selva.pro`, sem mudança no mecanismo de áudio/cadência validado anteriormente pelo usuário.

A compilação verifica 12 grupos de testes Swift e o build iOS completo. Fotômetro, GPS, câmera Canon, permissões, comportamento com tela bloqueada e atualização de rede exigem verificação física. O funcionamento anterior com tela bloqueada permanece uma observação do usuário; o sistema ainda pode encerrar a execução conforme suas condições.
