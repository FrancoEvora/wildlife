# Ritmo 1.0 — personal virtual para iPhone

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
O workflow `Ritmo iPhone`, na branch `codex/ritmo-v1`, gera `Ritmo-1.0.ipa` sem assinatura. Use o mesmo fluxo de assinatura/instalação usado para outros IPAs no iPhone. Esse IPA não é um link TestFlight, não possui assinatura de distribuição e não instala apenas tocando no arquivo.

## Build
No macOS com Xcode 26.3: execute `swiftc Ritmo/Core.swift Tests/main.swift -o /tmp/ritmo-tests && /tmp/ritmo-tests`, `swift Scripts/icon.swift`, `xcodegen generate` e `xcodebuild -project Ritmo.xcodeproj -scheme Ritmo -configuration Release -sdk iphoneos -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO -derivedDataPath build build`.

## Privacidade e limites
Dados salvos localmente em Application Support, com gravação atômica e proteção de arquivo do iOS. Não há sincronização entre dispositivos. A conversa é temporária; ficha e histórico persistem. Backups exportados contêm registros pessoais. Não excluir o app sem exportar backup.

O aplicativo oferece apoio ao planejamento; não diagnostica, não analisa técnica por câmera, não mede gordura ou calorias e não substitui avaliação presencial. Os templates e limiares de progressão são heurísticas conservadoras de produto, não protocolo clinicamente validado. IA local depende do dispositivo, idioma, região e Apple Intelligence ativada. Não transmite o histórico a servidor externo. O chat não modifica a ficha automaticamente.

Referências consultadas: ACSM, atualização de treinamento de força de 2026 (https://acsm.org/resistance-training-guidelines-update-2026/); Apple Foundation Models (https://developer.apple.com/documentation/foundationmodels/languagemodelsession).

## Validação
O workflow compila testes do núcleo e o binário iOS. Testes físicos de instalação, teclado, notificações, voz e disponibilidade do modelo no aparelho são necessários após a entrega. A compilação não comprova esses comportamentos no iPhone.
