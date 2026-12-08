import SwiftUI

struct MuscleInfo {
    let primary: String
    let secondary: String
    let avoid: String
}
extension Exercise {
    var muscleInfo: MuscleInfo {
        switch muscleID {
        case "tg-chest-incline": return .init(primary:"Peitoral maior, com ênfase na porção clavicular",secondary:"Deltoide anterior e tríceps auxiliam o movimento.",avoid:"Evite afastar as costas do encosto, dobrar os punhos ou bater os pesos. Não solte os pegadores com a carga suspensa.")
        case "tg-legextension": return .init(primary:"Quadríceps",secondary:"Músculos do tronco estabilizam a postura no banco.",avoid:"Evite tirar o quadril do assento, usar impulso ou forçar o joelho no final da extensão.")
        case "legpress": return .init(primary:"Quadríceps e glúteo máximo",secondary:"Adutores; posteriores participam conforme a execução.",avoid:"Não tire o quadril do encosto nem trave os joelhos. Não use uma amplitude que faça a lombar arredondar.")
        case "goblet","chair": return .init(primary:"Quadríceps e glúteo máximo",secondary:"Adutores e musculatura do tronco estabilizam o movimento.",avoid:"Evite perder o apoio dos calcanhares, colapsar os joelhos para dentro ou descer além do controle disponível.")
        case "chest","dbpress","inclinepush": return .init(primary:"Peitoral maior",secondary:"Tríceps e deltoide anterior. O tronco também estabiliza a flexão.",avoid:"Não projete os ombros para a frente nem deixe os punhos dobrados para trás. Não prenda a respiração.")
        case "row","dbrow": return .init(primary:"Grande dorsal, romboides e trapézio médio",secondary:"Bíceps, deltoide posterior e estabilizadores do tronco.",avoid:"Evite puxar com impulso, elevar os ombros ou girar o tronco. A coluna permanece estável.")
        case "pulldown": return .init(primary:"Grande dorsal",secondary:"Bíceps, braquial e músculos que controlam as escápulas.",avoid:"Não puxe a barra atrás da nuca nem use grande inclinação do tronco para mover a carga.")
        case "pullover": return .init(primary:"Peitoral maior e grande dorsal",secondary:"Tríceps (cabeça longa) e músculos do tronco estabilizam.",avoid:"Evite exagerar na amplitude dos ombros ou arquear a lombar. Use carga leve e aprenda a posição com um profissional.")
        case "curlleg": return .init(primary:"Posteriores da coxa: bíceps femoral, semitendinoso e semimembranoso",secondary:"Gastrocnêmio pode auxiliar a flexão do joelho.",avoid:"Não levante o quadril do apoio nem movimente a carga com impulso. Ajuste o eixo da máquina ao joelho.")
        case "rdl": return .init(primary:"Posteriores da coxa e glúteo máximo",secondary:"Eretores da coluna e musculatura abdominal estabilizam.",avoid:"Evite transformar o movimento em agachamento, afastar os halteres das pernas ou arredondar a coluna.")
        case "bridge","hip": return .init(primary:"Glúteo máximo",secondary:"Posteriores da coxa e músculos do tronco.",avoid:"Evite subir além da extensão confortável do quadril, compensando na lombar. Mantenha os pés firmes.")
        case "shoulder","dbshoulder": return .init(primary:"Deltoides anterior e médio",secondary:"Tríceps; trapézio e serrátil anterior participam do controle das escápulas.",avoid:"Não arqueie a lombar para empurrar. Evite amplitude dolorosa e cargas que exijam impulso.")
        case "lateral": return .init(primary:"Deltoide médio",secondary:"Supraespinal, trapézio e serrátil anterior participam do movimento e da estabilidade.",avoid:"Não balance o corpo nem encolha os ombros para levantar os halteres. Prefira carga leve.")
        case "calf": return .init(primary:"Gastrocnêmio e sóleo",secondary:"Músculos do pé e tornozelo ajudam na estabilidade.",avoid:"Não quique, não perca o equilíbrio nem gire os tornozelos para fora. Use um apoio firme.")
        case "curl": return .init(primary:"Bíceps braquial e braquial",secondary:"Braquiorradial e músculos do antebraço.",avoid:"Evite balançar o tronco, levar os cotovelos para a frente ou dobrar os punhos.")
        case "triceps","dbtriceps": return .init(primary:"Tríceps braquial",secondary:"Músculos do ombro e do tronco estabilizam a posição.",avoid:"Não movimente os ombros para vencer a carga. Trabalhe com os cotovelos estáveis e sem dor.")
        case "deadbug": return .init(primary:"Reto abdominal, oblíquos e transverso do abdômen",secondary:"Estabilizadores do quadril e dos ombros.",avoid:"Evite arquear a lombar ou mover braços e pernas rápido demais. Reduza a amplitude se perder o controle.")
        default: return .init(primary:"Estabilizadores do tronco: abdominais e multífidos",secondary:"Glúteos e estabilizadores dos ombros.",avoid:"Evite girar a pelve, elevar demais a perna ou arquear a lombar. O objetivo é manter o corpo estável.")
        }
    }
}
struct ExerciseReferenceView: View {
    let exercise: Exercise
    var frame = 1
    var height: CGFloat = 280
    var body: some View {
        Image(exercise.photoName ?? "guide-\(exercise.illustrationID)-\(frame)")
            .resizable().scaledToFit().frame(maxWidth:.infinity).frame(height:height)
            .accessibilityLabel(exercise.photoName != nil ? "Foto do Chest Incline da sua academia" : "Ilustração de referência de \(exercise.name)")
    }
}
struct ExerciseGuideView: View {
    @Environment(\.dismiss) var dismiss
    let exercise: Exercise
    @State private var frame = 1
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment:.leading,spacing:20) {
                    Text(exercise.name).font(.largeTitle.bold())
                    Text("ARISA · GUIA DE EXECUÇÃO").font(.caption.bold()).tracking(1.5).foregroundStyle(Style.green)
                    if exercise.isTechnogym { Text("Technogym · Selection").font(.headline).foregroundStyle(Style.green) }
                    VStack(spacing:10) {
                        ExerciseReferenceView(exercise:exercise,frame:frame,height:exercise.photoName == nil ? 280 : 420)
                        if exercise.photoName == nil {
                            Picker("Posição de referência",selection:$frame) { Text("Referência 1").tag(1); Text("Referência 2").tag(2) }.pickerStyle(.segmented)
                            Text(exercise.isTechnogym ? "Ilustração genérica do movimento; o aparelho desenhado pode diferir da Selection. Siga os ajustes abaixo e a placa da máquina." : "As duas imagens ilustram posições do movimento. Ajustes e amplitude dependem do aparelho e da sua condição.").font(.caption).foregroundStyle(.secondary)
                        } else {
                            Text("Foto enviada por você: placa do Chest Incline com as posições do movimento e músculos destacados.").font(.caption).foregroundStyle(.secondary)
                        }
                    }.panel()
                    VStack(alignment:.leading,spacing:12) {
                        Label("Como executar",systemImage:"figure.strengthtraining.traditional").font(.headline)
                        ForEach(Array(exercise.cue.components(separatedBy:". ").enumerated()),id:\.offset) { i,line in HStack(alignment:.top,spacing:12) { Text("\(i+1)").font(.headline).foregroundStyle(Style.green); Text(line).fixedSize(horizontal:false,vertical:true) } }
                    }.panel()
                    VStack(alignment:.leading,spacing:12) {
                        Text("Músculos trabalhados").font(.headline)
                        Text("Principais").font(.subheadline.bold()).foregroundStyle(Style.green)
                        Text(exercise.muscleInfo.primary)
                        Text("Auxiliares e estabilizadores").font(.subheadline.bold()).foregroundStyle(.secondary)
                        Text(exercise.muscleInfo.secondary).foregroundStyle(.secondary)
                    }.panel()
                    VStack(alignment:.leading,spacing:12) { Label("Evite estes erros",systemImage:"exclamationmark.triangle").font(.headline).foregroundStyle(.orange); Text(exercise.muscleInfo.avoid) }.panel()
                    Text("Respire continuamente. Interrompa se houver dor, tontura ou mal-estar. As ilustrações ajudam a entender o movimento, mas não verificam sua técnica.").font(.subheadline).foregroundStyle(.secondary)
                    VStack(alignment:.leading,spacing:5) {
                        if exercise.photoName == nil {
                        Text("Ilustrações: Bryl Lim / Workout Guide e Everkinetic / Greg Priday. PNGs originais, sem alterações.").font(.caption).foregroundStyle(.secondary)
                        Link("Licença CC BY-SA 4.0",destination:URL(string:"https://creativecommons.org/licenses/by-sa/4.0/")!).font(.caption)
                        Link("Fontes e créditos",destination:URL(string:exercise.id == "pullover" ? "https://github.com/everkinetic/data/blob/master/README.md" : "https://github.com/bryllim/workout-guide/blob/aac599224bb9780305239607ef98540b7e0ce389/ATTRIBUTION.md")!).font(.caption)
                        }
                        if exercise.isTechnogym {
                            Link("Catálogo Technogym Selection",destination:URL(string:"https://www.technogym.com/pt-BR/category/selection/")!).font(.caption)
                            Text("Os nomes identificam os aparelhos; o Ritmo é um aplicativo independente.").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }.padding(20)
            }.background(Style.background).navigationTitle("Arisa explica").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement:.confirmationAction) { Button("Fechar") { dismiss() } } }
        }
    }
}
