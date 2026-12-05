# Luz, Sol, Lua e fotometria — Wildlife 3.0

O cálculo offline emprega séries de coordenadas equatoriais solares e lunares de Meeus, adaptadas do projeto [SunCalc](https://github.com/mourner/suncalc/blob/master/index.js), de Volodymyr Agafonkin. A licença BSD 2-Clause completa acompanha a aplicação em `Astronomy-LICENSE.txt` e pode ser lida na tela **Luz → Fontes e créditos**.

O Wildlife calcula eventos dentro do **dia civil do fuso escolhido**, inclusive dias de 23 ou 25 horas. Usa amostragem de dois minutos com refinamento por bisseção. Horizonte solar: centro geométrico a −0,833333°. Horizonte lunar: centro topocêntrico, semidiâmetro variável e refração padrão de 34 minutos de arco. Não inclui montanhas, edifícios, obstruções ou altitude do observador. Os horários são aproximações de planejamento, não efemérides certificadas. Datas suportadas: 1900–2100.

Referências primárias:

- [USNO: definições de nascer, pôr e crepúsculo](https://aa.usno.navy.mil/faq/RST_defs).
- [NOAA: refração e limites dos cálculos solares](https://gml.noaa.gov/grad/solcalc/calcdetails.html).
- [SunCalc: coordenadas e licença](https://github.com/mourner/suncalc), fonte consultada em dezembro de 2026.
- [USNO API](https://aa.usno.navy.mil/data/api.html) e [fixtures externos USNO/JPL preservados no SunCalc](https://github.com/mourner/suncalc/blob/master/test/fixtures.json), usados nas verificações independentes de eventos e iluminação lunar.

As janelas fotográficas são convencionais: dourada −4°…+6°; azul −6°…−4°. A classificação não estima atividade da fauna nem garante luz colorida. A direção usa norte verdadeiro, sem orientar automaticamente a tela pela bússola do telefone.

## Fotômetro do iPhone

O módulo usa os dados reais de [exposureDuration](https://developer.apple.com/documentation/avfoundation/avcapturedevice/exposureduration), [ISO](https://developer.apple.com/documentation/avfoundation/avcapturedevice/iso) e [lensAperture](https://developer.apple.com/documentation/avfoundation/avcapturedevice/lensaperture) de uma câmera traseira grande-angular do iPhone. A exposição é contínua e automática, com compensação do dispositivo zerada. Há correção de calibração persistente e congelamento da leitura.

`EV100 = log₂(N²/t) − log₂(ISO/100) + correção`

`t = N² / [2^EV100 × ISO/100]`

A medição é **refletida e aproximada**; não mede lux, CRI, luz incidente nem temperatura de cor. Não grava imagens ou áudio. O AVCaptureSession não tem entrada de microfone e usa `automaticallyConfiguresApplicationAudioSession = false` para não reconfigurar o áudio dos avisos Canon. Start/stop e câmera rodam em fila própria. O módulo fecha a câmera ao sair da tela ou quando o app perde atividade.

É necessário incluir `NSCameraUsageDescription` no Info.plist.

## Previsão opcional

O botão explícito **Consultar previsão** envia apenas latitude/longitude arredondadas a 0,01° ao [Open-Meteo](https://open-meteo.com/en/docs). Recebe sete dias de temperatura, nebulosidade, probabilidade/quantidade de precipitação e vento, em horários Unix UTC. A interface apresenta os horários no fuso escolhido, mostra a data da consulta e permite usar a última resposta guardada offline.

Dados: CC BY 4.0 com atribuição visível. Endpoint gratuito: uso não comercial, sujeito aos [termos do fornecedor](https://open-meteo.com/en/terms). Não se oferece garantia de continuidade nem previsão sem internet sem cache anterior. Para distribuição comercial futura, rever o plano do fornecedor ou hospedar serviço compatível.

## Verificação

`swiftc SELVA/AstronomyCore.swift Tests/Astronomy/main.swift -o /tmp/wildlife-astronomy && /tmp/wildlife-astronomy`

A suíte usa eventos de referência externos USNO (tolerância de 2 minutos para Sol, 3 para Lua), frações iluminadas JPL Horizons, dia/noite polar, ausência de eventos lunares, horário de verão, antimeridiano, limite de data/coordenadas e equivalência/calibração fotométrica. A verificação da câmera, das permissões e da sensibilidade real exige iPhone físico.
