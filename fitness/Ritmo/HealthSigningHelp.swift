import SwiftUI

struct HealthSigningHelp: View {
    @ObservedObject private var pulse = HealthPulse.shared
    var body: some View {
        List {
            Section("Diagnóstico da instalação") {
                Text(pulse.signingBlocked ? HealthAccessIssue.signingTitle : "Acesso ao Saúde depende da assinatura instalada").font(.headline).accessibilityIdentifier("health-signing-title")
                Text(pulse.signingBlocked ? HealthAccessIssue.signingMessage : "Se aparecer o erro Missing com.apple.developer.healthkit entitlement, a assinatura final não permite acessar o Saúde. O pedido de permissão só funciona depois que esse requisito da instalação está atendido.")
                Text("A versão \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "") solicita HealthKit. O instalador assina novamente o IPA; é essa assinatura final que o iPhone verifica.").font(.subheadline).foregroundStyle(.secondary)
            }
            Section("Como resolver") {
                Text("1. Exporte seus registros em Ajustes antes de alterar a instalação.")
                Text("2. Use uma assinatura Apple com HealthKit habilitado no identificador e no perfil de provisionamento. A autorização deve constar tanto no perfil quanto no aplicativo assinado.")
                Text("3. Reinstale preservando o identificador do app e a conta usados anteriormente. Depois, solicite o acesso ao Saúde novamente.")
                Text("Gerar outro IPA com a mesma assinatura incompatível não libera o recurso.").font(.subheadline).foregroundStyle(.orange)
            }
            Section("Sideloadly") {
                Text("O Sideloadly documenta entitlements personalizados como recurso para contas Apple Developer Program e assinantes Patreon. Esse recurso depende da conta e do perfil; o arquivo abaixo não concede a autorização por si só.")
                ShareLink("Compartilhar configuração HealthKit",item:HealthAccessIssue.entitlementXML)
                Link("Documentação do Sideloadly",destination:URL(string:"https://sideloadly.io/changelog")!)
                Link("Configuração oficial da Apple",destination:URL(string:"https://developer.apple.com/documentation/healthkit/setting-up-healthkit")!)
            }
            Section("Enquanto a assinatura não for corrigida") {
                Text("Use o app Treino da Apple no relógio para acompanhar seus batimentos. No Ritmo, siga a ficha e registre séries e aeróbicos pela percepção de esforço. Não exibimos leituras simuladas.")
            }
        }.navigationTitle("Instalação e Saúde").navigationBarTitleDisplayMode(.inline)
    }
}
