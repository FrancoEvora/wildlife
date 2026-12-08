# Ritmo 1.5

Atualização com musculação e atividades aeróbicas. No iPhone, abra **Hoje → Reorganizar ficha e incluir aeróbicos** (ou **Ficha → Reorganizar ficha com a Arisa**), revise os aparelhos, marque as atividades e aplique a avaliação. O histórico é preservado; sessões ativas precisam ser finalizadas antes da alteração.

Com três dias de musculação: A superiores, B inferiores, C corpo inteiro. Com dois dias: corpo inteiro com ênfases distintas. Com quatro: superiores/inferiores alternados, com segunda passagem diferente. Repetições de bases são intencionais, mas sessões não se limitam a renomear ou reordenar a mesma prescrição.

Aeróbicos disponíveis: caminhada ao ar livre, caminhada na esteira, bike indoor e elíptico, somente após confirmação. Início conservador por tempo e percepção de esforço, sem zonas cardíacas estimadas. A preferência após musculação reserva tempo dentro da sessão; dias separados acrescentam duas atividades na semana. O cronômetro e o histórico são próprios e não contam como séries de força. O registro é local; para gravar no Apple Saúde, use o app Treino da Apple no relógio.

## HealthKit e instalação

O IPA solicita HealthKit e sua assinatura preparatória preserva o entitlement. O Sideloadly assina novamente: apenas o IPA original passar nos testes não comprova que a instalação final conserva essa autorização. `Missing com.apple.developer.healthkit entitlement` exige corrigir a assinatura/perfil final, não repetir autorização no Saúde. A tela **Batimentos e Saúde → Diagnóstico e instalação do HealthKit** explica os requisitos e fornece a configuração. Segundo o changelog oficial do Sideloadly, entitlements personalizados são recurso de Patreon para Apple Developer Program. Não há garantia de leitura com conta gratuita ou de instalação do companion pela mesma rota.

Referências: https://sideloadly.io/changelog ; https://developer.apple.com/documentation/healthkit/setting-up-healthkit ; https://www.cdc.gov/physical-activity-basics/measuring/index.html ; https://acsm.org/resistance-training-guidelines-update-2026/

Os intervalos exatos e a divisão são decisões de implementação, não um protocolo validado para o usuário. O app preserva avaliação de saúde, check-in e interrupção por sintomas. Os testes em simulador não validam sensores, permissões concedidas no dispositivo ou assinatura de terceiros.

---

# Ritmo 1.4 — personal virtual para iPhone

Aplicativo nativo SwiftUI para iOS 26 ou posterior. Identificador independente: `br.com.ritmo.personal`.

## Implementado
- Avaliação inicial, com objetivo de ganhar massa muscular e reduzir gordura; 2, 3 ou 4 dias, 30/45/60 minutos, experiência e equipamentos.
- Ficha inicial gerada localmente para adultos sem restrições declaradas; ficha manual para acompanhamento orientado quando há restrição.
- Edição de exercícios, ordem, séries, repetições, descansos e menor incremento de carga; compartilhamento por texto.
- Sessão guiada, check-in de disposição/sono/dor, registro de kg/repetições/repetições de sobra, persistência de sessão em andamento e intervalo baseado em horário absoluto.
- Alternativas equivalentes do catálogo, instruções textuais e leitura por voz.
- Recomendações conservadoras e explicadas; uma sugestão de aumento nunca altera a carga sem escolha do usuário.
- Histórico, gráfico de carga por exercício, peso e cintura opcionais; exportação e restauração de backup JSON com confirmação.
- Treinador conversacional local usando Foundation Models da Apple, quando disponível. Se indisponível, orientações por regras explicitamente identificadas. Nenhuma API remota ou chave embutida.

## Instalação
O workflow `Ritmo iPhone`, na branch `codex/ritmo-v1`, gera `Ritmo-1.5.ipa` com assinatura local preparatória que conserva o entitlement HealthKit do iPhone e do Watch. O empacotamento verifica ambos. Essa assinatura não concede acesso ao Saúde e não permite instalação direta: o instalador deve reassinar com identidade e perfil Apple compatíveis, preservando HealthKit. Use o mesmo Apple ID e identificador do app anterior para atualizar. Esse IPA não é um link TestFlight e não possui assinatura de distribuição.

## Build
No macOS com Xcode 26.3: execute `swiftc Shared/WatchWire.swift Ritmo/Core.swift Ritmo/PulseReading.swift Ritmo/GymCatalog.swift Ritmo/StrengthPlanner.swift Ritmo/Cardio.swift Ritmo/HealthAccessIssue.swift Tests/main.swift -o /tmp/ritmo-tests && /tmp/ritmo-tests`, `swift Scripts/icon.swift`, `python3 Scripts/download-artwork.py`, `xcodegen generate` e `xcodebuild -project Ritmo.xcodeproj -scheme Ritmo -configuration Release -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO -derivedDataPath build build`. Antes de empacotar a cópia em Payload, execute `bash Scripts/prepare-sideload.sh build/ipa/Payload/Ritmo.app`, conforme o workflow.

## Privacidade e limites
Dados salvos localmente em Application Support, com gravação atômica e proteção de arquivo do iOS. O companion sincroniza séries e resumo com o iPhone pareado; não há nuvem. A conversa é temporária; ficha e histórico persistem. Backups exportados contêm registros pessoais. Não excluir o app sem exportar backup.

O aplicativo oferece apoio ao planejamento; não diagnostica, não analisa técnica por câmera, não mede gordura e exibe apenas a estimativa de calorias fornecida pelo Watch e não substitui avaliação presencial. Os templates e limiares de progressão são heurísticas conservadoras de produto, não protocolo clinicamente validado. IA local depende do dispositivo, idioma, região e Apple Intelligence ativada. Não transmite o histórico a servidor externo. O chat não modifica a ficha automaticamente.

Referências consultadas: ACSM, atualização de treinamento de força de 2026 (https://acsm.org/resistance-training-guidelines-update-2026/); Apple Foundation Models (https://developer.apple.com/documentation/foundationmodels/languagemodelsession).

## Validação
O workflow compila testes do núcleo e o binário iOS. Testes físicos de instalação, teclado, notificações, voz e disponibilidade do modelo no aparelho são necessários após a entrega. A compilação não comprova esses comportamentos no iPhone.

## Arisa, exercícios ilustrados e Apple Watch
A personal virtual chama-se Arisa. Os 23 exercícios têm dois exemplos visuais offline, passos de execução, músculos principais, auxiliares/estabilizadores e erros comuns. As 46 imagens são originais de Workout Guide/Everkinetic, CC BY-SA 4.0; os créditos individuais estão em Ritmo/Artwork-attribution.json. O build obtém imagens de commits fixados, valida SHA de cada blob e falha se faltar uma imagem.

Companion nativo para watchOS 10 ou superior, incluindo Apple Watch Ultra de primeira geração atualizado. WatchConnectivity envia a próxima série ao relógio e valida os registros recebidos por identificadores; comandos repetidos não duplicam séries. HealthKit no Watch registra treino de força, frequência cardíaca e energia estimada. O resumo é transmitido ao iPhone e associado à sessão. O relógio solicita permissões do Saúde. A leitura no iPhone consulta somente treinos autorizados.

**Instalação do Watch:** exige assinatura válida de ambos os bundles e permissões HealthKit preservadas. Não é possível garantir que qualquer assinador de IPA utilizado para aplicativos simples instale o companion ou preserve HealthKit. O pacote conserva os entitlements, mas depende da assinatura e do provisionamento feitos pelo instalador. O app Saúde e o app Watch devem mostrar as permissões e a instalação antes dos testes físicos. Não foi conectado a um relógio físico durante o desenvolvimento.

## Avaliação guiada 1.3
Três etapas dentro do aplicativo: perfil, rotina e saúde. As respostas geram a ficha com divisão semanal, exercícios ilustrados, séries, repetições e descansos. A tela final explica a seleção e abre o primeiro treino. A geração é local e não depende do chat ou da disponibilidade da Apple Intelligence. Perfis antigos são lidos normalmente e convidados a completar a nova pergunta de sintomas. Dor, restrições e alertas suspendem a geração; não são contornados pelo motor. O histórico é mantido ao atualizar a ficha.

## Treino guiado

A sessão mostra um exercício por vez, meta de repetições e descanso. A meta usa o início da faixa prescrita e não é desempenho registrado. Ao confirmar a série, o usuário confere carga e repetições reais. A carga externa da primeira série precisa de referência real e não é estimada por idade/peso. Séries antigas continuam legíveis, com a orientação derivada da ficha existente. O Watch é opcional para executar a sessão no iPhone.

## Pulsação pelo Apple Saúde

Em Hoje ou durante o treino, use Ler batimentos do Saúde. A autorização solicita apenas leitura de frequência cardíaca. A consulta usa o registro mais recente dos últimos 7 dias, de qualquer origem autorizada; a origem real é exibida, inclusive registros manuais. Não supõe que todo dado veio do Watch. A consulta não força a sincronização Apple Watch–iPhone. Não há leitura direta do sensor do Watch por Bluetooth.

O modo sincronizado funciona sem instalar o Ritmo no Watch, mas depende de HealthKit disponível, autorização do usuário e assinatura compatível. A assinatura gerada pelo instalador precisa ser validada no aparelho. Os testes de simulador não comprovam essa permissão no iPhone físico.

Dados consultados ficam na memória e não alteram cargas nem o histórico de treinos. A atualização consulta enquanto o app está ativo; não há promessa de transmissão ao vivo ou monitoramento no fundo. O rótulo desatualizado (60s) e o vencimento da transmissão direta (30s) são critérios de interface, não limites de saúde.

## Academia Technogym Selection

Em Hoje, toque em Adaptar ficha à minha academia, confirme os aparelhos e confira a prévia antes de aplicar. Na avaliação inicial, a opção também está na etapa Sua rotina. Chest Incline é o único aparelho confirmado pela foto; pernas e costas precisam de confirmação adicional. A ficha e as trocas usam apenas os recursos marcados. Cada máquina tem nome da placa, instruções e identidade própria de carga. A ficha antiga e os registros permanecem até aplicar a adaptação, que preserva o histórico e exige encerrar qualquer treino ativo. Veja EQUIPMENT-SOURCES.md para as referências e o escopo das imagens.
