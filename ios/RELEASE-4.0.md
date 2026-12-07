# Wildlife 4.0 — Controle Remoto Canon R5

**Entrega de desenvolvimento (sem teste físico na câmera).** SwiftUI, iOS 26+, compilação GitHub Actions, IPA sem assinatura para Sideloadly. O núcleo de detecção do som de disparo em Core.swift permanece inalterado.

## Acesso

Na aba **Ferramentas → Controle remoto R5**, pare a sessão sonora antes de conectar a câmera. A central descobre GET /ccapi e mostra somente comandos anunciados como disponíveis. Também é possível acessar os ajustes avançados em **Controles da câmera**.

- **Live View JPEG:** requer POST /shooting/liveview, GET /shooting/liveview/flip e uma parada (DELETE /shooting/liveview ou o método POST-off documentado pela Canon) na mesma versão. A prévia é consultada com requisições limitadas; grade de terços e histograma aproximado de luminosidade são calculados localmente. Não há RTP/H.264 nem garantia de 30 FPS, histograma RAW ou nível eletrônico da câmera.
- **Disparo remoto:** envia POST /shooting/control/shutterbutton com af escolhido pelo usuário, sem repetição automática depois de erro. Resposta HTTP aceita não prova que um arquivo foi registrado.
- **AF e foco:** POST /shooting/control/af é um ciclo curto start/stop; a parada é enviada mesmo quando o início falha. O ajuste relativo de foco utiliza um passo para perto/longe, se drivefocus for anunciado. Não oferece posição absoluta ou reconhecimento de olhos pela API.
- **Vídeo:** o modo foto/vídeo só é alterado se a Canon anunciar GET/POST moviemode, com confirmação por leitura. O comando REC recbutton solicita iniciar ou parar a gravação; confira o indicador na R5.
- **Configurações avançadas:** a tela de ajustes consulta velocidade, abertura, ISO, compensação, WB, Kelvin, medição, AEB, Picture Style, cor, formato, ampliação de Live View, vídeo e áudio. Somente GET + PUT com ability válido permitem alterar valores. Cada alteração é revisada e lida novamente após a escrita. **Qualidade RAW/JPEG** possui editor separado e só escreve um objeto estruturado quando a câmera anunciar claramente os campos e opções.
- **Intervalômetro:** 2 a 120 solicitações, intervalo 2 a 3.600 s, máximo 8 horas. Exige primeiro plano e Live View desligado; interrupções ou atrasos não geram disparos acumulados.
- **HDR:** fluxo separado de três exposições −1/0/+1 EV; exige modo M, ISO fixo, AEB desligado e velocidades anunciadas exatamente pela R5. Faz disparos individualizados e tenta restaurar e verificar a velocidade original mesmo após cancelamento. Se falhar, exibe alerta para conferência física.
- **Movimento:** no Live View, analisa diferença aproximada entre quadros reduzidos, não reconhece aves. Requer confirmação explícita, duas leituras de movimento, mínimo 8 s entre ações, 20 disparos no máximo, desligado ao sair ou quando o app vai para segundo plano.

Os seis grupos principais são implementações condicionais da CCAPI. **A disponibilidade real de cada função depende do firmware, do modo da câmera e da lente**. Os controles não enviam comandos de zoom motorizado às teleobjetivas EF; ajustes C1/C2/C3 e configurações não anunciadas não são forçados.

## Limites importantes

A central remota **não funciona ao mesmo tempo que o monitor de obturador**, para preservar a resposta sonora validada pelo usuário. Operações de Live View podem consumir bateria e banda Wi-Fi. Timelapse/HDR/movimento não são programados autonomamente no corpo: dependem do app em primeiro plano e conexão ativa. O app não fornece garantia de disparos exatos, nem confirma por si só os arquivos ou o foco físico.

## Verificação

GitHub Actions executa os testes do núcleo e a compilação iOS sem assinatura. Testes puros adicionais cobrem descoberta/método/versionamento, parada do Live View, payloads, limites do intervalômetro, detector de movimento e matemática HDR. Depois de instalar, valide individualmente na sua Canon R5 o Live View, AF, passos de foco, gravação, troca de modo, ajustes, HDR, intervalos e retorno ao modo normal.

Referências:
- [Canon CCAPI Function List](https://developercommunity.usa.canon.com/s/article/CCAPI-Function-List)
- [Canon Camera API Package](https://asia.canon/en/campaign/developerresources/cap)
- [SDK CCAPI versão atual](https://asia.canon/en/campaign/developerresources/sdk)

- **Presets por lente:** em Ferramentas → Presets por lente, leia as configurações atuais da R5 e salve um nome por lente. Os valores ficam apenas no iPhone. Para preparar uma lente cadastrada, faça uma nova leitura da câmera, selecione o preset e revise cada ajuste; não há aplicação automática. Valores antigos indisponíveis no modo atual são ignorados com aviso.
