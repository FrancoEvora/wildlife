# 1.5 · Semana de treino e aeróbicos

- Três dias passam a superiores / inferiores / corpo inteiro; dois e quatro dias também recebem ênfases, escolhas e prescrições distintas.
- A geração respeita todos os inventários Technogym, sem inventar equipamentos para criar variedade.
- Avaliação inclui caminhada, esteira, bike indoor e elíptico; opção após musculação ou dois dias separados.
- O tempo da sessão reserva espaço para o aeróbico. Aquecimento, parte principal e desaceleração têm metas explícitas.
- Cronômetro persiste entre aberturas, desconta pausas e permite corrigir o tempo realizado para baixo. Histórico próprio com esforço e interrupção por dor.
- Migração preserva fichas e registros anteriores; o usuário revisa e aplica a nova programação.
- Erro de assinatura sem HealthKit tem diagnóstico específico, interrompe consultas repetidas e abre orientações de instalação. Não promete consertar a assinatura aplicada externamente pelo Sideloadly.
- Testes cobrem todos os inventários válidos, distribuição semanal, cardio, migração, bloqueios de segurança e fluxo de interface.

# Ritmo 1.4

- Inventário Technogym Selection na avaliação e em Minha academia, com Chest Incline confirmado pela foto.
- Ficha semanal e alternativas restritas aos equipamentos confirmados; prévia antes da aplicação.
- Nomes das placas, instruções próprias, flexora sentada distinta da mesa flexora e histórico de carga por máquina.
- Foto do Chest Incline e referências ilustradas adicionais, disponíveis offline.
- Migração compatível com perfis e backups anteriores; histórico preservado e atualização bloqueada durante treino ativo.
- Testes de inventário, geração, restrições, persistência e navegação completa.

# Ritmo 1.3

Fluxo padrão de validação: testes de regras, compilação iPhone/Watch e teste de interface no simulador.

- Empacotamento preserva e verifica o entitlement HealthKit de ambos os aplicativos; a instalação ainda requer assinatura e perfil Apple compatíveis.

- Consulta de frequência cardíaca pelo HealthKit no iPhone, sem depender do app Ritmo no Watch.
- Solicitação explícita de leitura; sem gravar dados cardíacos no Saúde ou em backups do Ritmo.
- Cartão de pulsação na tela Hoje e no treino, com origem e horário da medição.
- Dados sincronizados nunca aparecem como transmissão ao vivo; medições com mais de 60 segundos recebem aviso de desatualização (regra de apresentação, não limite clínico).
- Transmissão direta do Ritmo no Watch tem prioridade enquanto recente; após 30 segundos sem transmissão o app retorna ao Saúde ou informa ausência de leitura.
- Consulta a cada 15 segundos enquanto a tela estiver ativa, atualização manual e opção de pausar a consulta.
- Permissão negada ou ausência de dados não gera zero bpm; erros de assinatura/HealthKit recebem orientação.
- Mantidos ficha, histórico e sessão ativa. Testes de dados recentes, antigos, inválidos e ausência de acesso/dados na interface.

# Ritmo 1.2

- Treino guiado com exercício atual, imagem, instruções, série e meta de repetições visíveis.
- Separação explícita entre meta prescrita e resultado realizado: nenhuma série é registrada automaticamente.
- Confirmação de série com a meta preenchida, descanso e avanço automático pela ficha.
- Carga informada na primeira série é reutilizada nas próximas, sem inventar peso inicial.
- Sessões já iniciadas abrem no novo modo sem apagar respostas, ficha ou histórico.
- Tela de treino em tela cheia e ficha completa disponível durante a sessão.
- Watch: verifica pareamento e instalação antes de sincronizar, sem confundir conexão pendente com falha no treino.
- Correção do foco de teclado no teste da avaliação; teste percorre geração, registro, descanso e retomada.

# Ritmo 1.1

- Avaliação guiada em três etapas dentro do aplicativo.
- Perguntas de perfil, disponibilidade, equipamentos, dor, restrições e sintomas recentes.
- Ficha completa gerada a partir das respostas, com explicação da divisão e semana sugerida.
- Acesso às imagens e instruções de cada exercício diretamente na ficha pronta.
- Botão para começar o primeiro treino e persistência da sessão em andamento.
- Leitura dos dados da versão 1.0 preservada; perfis anteriores precisam responder à nova pergunta de saúde.
- Testes de regras e teste de interface para avaliação, geração, início e retomada do treino.
