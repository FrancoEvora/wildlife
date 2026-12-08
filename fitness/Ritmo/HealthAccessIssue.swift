import Foundation

enum HealthAccessIssue {
    static func missingEntitlement(_ description: String) -> Bool {
        let value = description.lowercased()
        return value.contains("com.apple.developer.healthkit") && (value.contains("missing") || value.contains("entitlement") || value.contains("ausente"))
    }
    static let signingTitle = "A assinatura instalada não permite acessar o Saúde"
    static let signingMessage = "O iOS informou que falta a autorização HealthKit na assinatura deste aplicativo. Permissões no Saúde e reconectar o Watch não corrigem esse bloqueio. É necessário reinstalar com uma assinatura e um perfil Apple que incluam HealthKit. Sua ficha, cronômetros e registros continuam disponíveis."
    static let entitlementXML = """
    <?xml version="1.0" encoding="UTF-8"?>
    <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
    <plist version="1.0"><dict><key>com.apple.developer.healthkit</key><true/></dict></plist>
    """
}
