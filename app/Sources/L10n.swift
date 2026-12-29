// Texts on the bar in the Mac's language: Portuguese, Spanish, or English for any other.
import Foundation

private let texts: [String: (pt: String, es: String)] = [
    "Thinking": ("Pensando", "Pensando"),
    "Reading": ("Lendo", "Leyendo"),
    "Editing": ("Editando", "Editando"),
    "Running": ("Executando", "Ejecutando"),
    "Searching": ("Pesquisando", "Buscando"),
    "Delegating": ("Delegando", "Delegando"),
    "Working": ("Trabalhando", "Trabajando"),
    "Controlling": ("Controlando", "Controlando"),
    "Your turn": ("Sua vez", "Tu turno"),
    "Limit reached": ("Limite atingido", "Límite alcanzado"),
    "Error": ("Erro", "Error"),
    "Done": ("Pronto", "Listo"),
    "On call": ("Em chamada", "En llamada"),
    "Calling": ("Ligando", "Llamando"),
    "Call Claude": ("Ligar para o Claude", "Llamar a Claude"),
    "Muted": ("Mudo", "Silencio"),
    "End call": ("Encerrar chamada", "Finalizar llamada"),
    "Turn off microphone": ("Desativar microfone", "Desactivar micrófono"),
    "Turn on microphone": ("Ativar microfone", "Activar micrófono"),
    "Control calls from the Touch Bar": ("Controlar chamadas pela Touch Bar", "Controlar llamadas desde la Touch Bar"),
    "To start, mute and end calls with Claude, macOS requires the Accessibility permission. TouchBar Layers uses it only for this.":
        ("Para iniciar, mutar e encerrar chamadas do Claude, o macOS exige a permissão de Acessibilidade. O TouchBar Layers só a usa para isso.",
         "Para iniciar, silenciar y finalizar llamadas con Claude, macOS exige el permiso de Accesibilidad. TouchBar Layers solo lo usa para esto."),
    "Continue": ("Continuar", "Continuar"),
    "Not now": ("Agora não", "Ahora no"),
    "Context": ("Contexto", "Contexto"),
    "Read": ("Ler", "Leer"),
    "Edit": ("Editar", "Editar"),
    "Run": ("Executar", "Ejecutar"),
    "Web": ("Web", "Web"),
    "Agent": ("Agente", "Agente"),
    "Control": ("Controlar", "Controlar"),
    "Allow": ("Permitir", "Permitir"),
    "Approve": ("Aprovar", "Aprobar"),
    "Deny": ("Recusar", "Rechazar"),
    "Denied on the Touch Bar.": ("Recusado na Touch Bar.", "Rechazado en la Touch Bar."),
    "Sign in to Claude Code": ("Entre no Claude Code", "Inicia sesión en Claude Code"),
    "Open": ("Abrir", "Abrir"),
    "rain": ("chuva", "lluvia"),
    "sky": ("céu", "cielo"),
    "battery": ("bateria", "batería"),
    "disk": ("disco", "disco"),
    "Quit (restore the standard Touch Bar)": ("Sair (restaurar a Touch Bar padrão)", "Salir (restaurar la Touch Bar estándar)"),
]

var demoLanguage: String?
private let macLanguage = Locale.preferredLanguages.first ?? "en"

func L(_ s: String, language: String? = nil) -> String {
    let language = language ?? demoLanguage ?? macLanguage
    guard let t = texts[s] else { return s }
    return language.hasPrefix("pt") ? t.pt : language.hasPrefix("es") ? t.es : s
}
