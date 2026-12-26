import Foundation

/// App language. `system` follows macOS (including the per-app language in System Settings).
enum Language: String, CaseIterable, Identifiable {
    case system, hu, en, de, fr, es
    var id: String { rawValue }

    /// Each language is listed under its own name, so it can be found whatever the current language is.
    var title: String {
        switch self {
        case .system: "\(Str.systemLanguage) (\(Language.systemLanguage.title))"
        case .hu: "Magyar"
        case .en: "English"
        case .de: "Deutsch"
        case .fr: "Français"
        case .es: "Español"
        }
    }

    /// Best match for a list of preferred languages; English when none of them is supported.
    static func match(_ preferences: [String]) -> Language {
        let supported = ["en", "hu", "de", "fr", "es"]   // the first one is the fallback
        let best = Bundle.preferredLocalizations(from: supported, forPreferences: preferences).first
        return best.flatMap(Language.init(rawValue:)) ?? .en
    }

    static let systemLanguage = match(Locale.preferredLanguages)

    /// The language in use; set by Settings, read on the main thread only.
    static var current: Language = systemLanguage
    static func use(_ l: Language) { current = l == .system ? systemLanguage : l }
}

private func tr(_ hu: String, _ en: String, _ de: String, _ fr: String, _ es: String) -> String {
    switch Language.current {
    case .hu: hu
    case .de: de
    case .fr: fr
    case .es: es
    case .en, .system: en
    }
}

/// Every visible text. All five languages are arguments, so a missing translation doesn't compile.
enum Str {
    // Dropdown sections
    static var processor: String { tr("Processzor", "Processor", "Prozessor", "Processeur", "Procesador") }
    static var graphics: String { tr("Grafikus processzor", "Graphics", "Grafikprozessor", "Processeur graphique", "Procesador gráfico") }
    static var memory: String { tr("Memória", "Memory", "Speicher", "Mémoire", "Memoria") }
    static var network: String { tr("Hálózat", "Network", "Netzwerk", "Réseau", "Red") }
    static var storage: String { tr("Háttértár", "Storage", "Festplatte", "Stockage", "Almacenamiento") }
    static var battery: String { tr("Akkumulátor", "Battery", "Batterie", "Batterie", "Batería") }

    // Dropdown rows
    static var load: String { tr("Terheltség", "Load", "Auslastung", "Charge", "Carga") }
    static var userSystem: String { tr("Felhasználó / rendszer", "User / system", "Benutzer / System", "Utilisateur / système", "Usuario / sistema") }
    static var tempAverage: String { tr("Hőmérséklet (átlag)", "Temperature (average)", "Temperatur (Mittel)", "Température (moyenne)", "Temperatura (media)") }
    static var tempMax: String { tr("Hőmérséklet (max)", "Temperature (max)", "Temperatur (max.)", "Température (max.)", "Temperatura (máx.)") }
    static var temperature: String { tr("Hőmérséklet", "Temperature", "Temperatur", "Température", "Temperatura") }
    static var loadAverage: String { tr("Átlagterhelés", "Load average", "Durchschnittslast", "Charge moyenne", "Carga media") }
    static var uptime: String { tr("Üzemidő", "Uptime", "Betriebszeit", "Allumé depuis", "Tiempo encendido") }
    static var used: String { tr("Használt", "Used", "Belegt", "Utilisée", "En uso") }
    static var apps: String { tr("Alkalmazások", "Apps", "Apps", "Apps", "Apps") }
    static var wiredCompressed: String { tr("Rögzített / tömörített", "Wired / compressed", "Reserviert / komprimiert", "Résidente / compressée", "Fija / comprimida") }
    static var memoryPressure: String { tr("Memórianyomás", "Memory pressure", "Speicherdruck", "Pression mémoire", "Presión de memoria") }
    static var pressureNormal: String { tr("Normál", "Normal", "Normal", "Normale", "Normal") }
    static var pressureWarning: String { tr("Emelkedett", "Elevated", "Erhöht", "Élevée", "Elevada") }
    static var pressureCritical: String { tr("Kritikus", "Critical", "Kritisch", "Critique", "Crítica") }
    static var swap: String { tr("Swap", "Swap", "Swap", "Swap", "Swap") }
    static var download: String { tr("Letöltés", "Download", "Download", "Réception", "Descarga") }
    static var upload: String { tr("Feltöltés", "Upload", "Upload", "Envoi", "Subida") }
    static var interface: String { tr("Interfész", "Interface", "Schnittstelle", "Interface", "Interfaz") }
    static var totalSinceBoot: String { tr("Összesen (indítás óta)", "Total since startup", "Gesamt seit Start", "Total depuis démarrage", "Total desde el inicio") }
    static var diskUsed: String { tr("Foglalt", "Used", "Belegt", "Utilisé", "Ocupado") }
    static var diskFree: String { tr("Szabad", "Free", "Frei", "Libre", "Libre") }
    static var read: String { tr("Olvasás", "Read", "Lesen", "Lecture", "Lectura") }
    static var write: String { tr("Írás", "Write", "Schreiben", "Écriture", "Escritura") }
    static var ssdTemperature: String { tr("SSD hőmérséklet", "SSD temperature", "SSD-Temperatur", "Température du SSD", "Temperatura del SSD") }
    static var chargeLevel: String { tr("Töltöttség", "Charge", "Ladestand", "Niveau de charge", "Nivel de carga") }
    static var state: String { tr("Állapot", "Status", "Status", "État", "Estado") }
    static var onBattery: String { tr("Akkumulátorról", "On battery", "Batteriebetrieb", "Sur batterie", "Con batería") }
    static var charging: String { tr("Töltődik", "Charging", "Wird geladen", "En charge", "Cargando") }
    static var charged: String { tr("Feltöltve, hálózatról", "Charged, on power", "Geladen, Netzbetrieb", "Chargée, sur secteur", "Cargada, con corriente") }
    static var notCharging: String { tr("Hálózatról, nem tölt", "On power, not charging", "Netzbetrieb, lädt nicht", "Sur secteur, ne charge pas", "Con corriente, sin cargar") }
    static var timeRemaining: String { tr("Hátralévő idő", "Time remaining", "Restzeit", "Temps restant", "Tiempo restante") }
    static var untilFull: String { tr("(teljes töltésig)", "(until full)", "(bis voll)", "(jusqu’à 100 %)", "(hasta el 100 %)") }
    static var power: String { tr("Teljesítmény", "Power", "Leistung", "Puissance", "Potencia") }
    static var drawing: String { tr("(fogyasztás)", "(drawing)", "(Verbrauch)", "(consommation)", "(consumo)") }
    static var chargingPower: String { tr("(töltés)", "(charging)", "(Laden)", "(charge)", "(carga)") }
    static var charger: String { tr("Töltő", "Charger", "Netzteil", "Chargeur", "Cargador") }
    static var batteryHealth: String { tr("Akku állapota", "Battery health", "Batteriezustand", "État de la batterie", "Salud de la batería") }
    static var cycles: String { tr("Ciklusszám", "Cycle count", "Ladezyklen", "Nombre de cycles", "Ciclos de carga") }
    static var batteryTemperature: String { tr("Akku hőmérséklet", "Battery temperature", "Batterietemperatur", "Température de la batterie", "Temperatura de la batería") }

    // Dropdown commands
    static var openActivityMonitor: String { tr("Tevékenységfigyelő megnyitása", "Open Activity Monitor", "Aktivitätsanzeige öffnen", "Ouvrir le Moniteur d’activité", "Abrir Monitor de Actividad") }
    static var settingsMenu: String { tr("Beállítások…", "Settings…", "Einstellungen …", "Réglages…", "Ajustes…") }
    static var quitApp: String { tr("Kilépés a MacStatusból", "Quit MacStatus", "MacStatus beenden", "Quitter MacStatus", "Salir de MacStatus") }
    static var accessibility: String { tr("MacStatus rendszerinformációk", "MacStatus system information", "MacStatus Systeminformationen", "Informations système MacStatus", "Información del sistema MacStatus") }

    static func uptime(days: Int, hours: Int, minutes: Int) -> String {
        if days > 0 { return tr("\(days) nap \(hours) óra", "\(days) d \(hours) h", "\(days) T \(hours) Std.", "\(days) j \(hours) h", "\(days) d \(hours) h") }
        if hours > 0 { return tr("\(hours) óra \(minutes) perc", "\(hours) h \(minutes) min", "\(hours) Std. \(minutes) Min.", "\(hours) h \(minutes) min", "\(hours) h \(minutes) min") }
        return tr("\(minutes) perc", "\(minutes) min", "\(minutes) Min.", "\(minutes) min", "\(minutes) min")
    }

    // Settings: general
    static var settingsTitle: String { tr("MacStatus beállítások", "MacStatus Settings", "MacStatus-Einstellungen", "Réglages de MacStatus", "Ajustes de MacStatus") }
    static var general: String { tr("Általános", "General", "Allgemein", "Général", "General") }
    static var language: String { tr("Nyelv", "Language", "Sprache", "Langue", "Idioma") }
    static var systemLanguage: String { tr("A rendszer nyelve", "System language", "Systemsprache", "Langue du système", "Idioma del sistema") }
    static var launchAtLogin: String { tr("Indítás bejelentkezéskor", "Launch at login", "Bei der Anmeldung starten", "Ouvrir à la connexion", "Abrir al iniciar sesión") }
    static var loginApproval: String { tr("Engedélyezni kell a Rendszerbeállítások › Általános › Bejelentkezési elemek alatt.",
                                          "Needs to be allowed in System Settings › General › Login Items.",
                                          "Muss unter Systemeinstellungen › Allgemein › Anmeldeobjekte erlaubt werden.",
                                          "À autoriser dans Réglages Système › Général › Ouverture.",
                                          "Hay que permitirlo en Ajustes del Sistema › General › Ítems de inicio.") }
    static var open: String { tr("Megnyitás", "Open", "Öffnen", "Ouvrir", "Abrir") }
    static var refresh: String { tr("Frissítés", "Refresh", "Aktualisierung", "Actualisation", "Actualización") }
    static func every(_ s: Int) -> String {
        s == 1 ? tr("1 másodpercenként", "Every second", "Jede Sekunde", "Chaque seconde", "Cada segundo")
               : tr("\(s) másodpercenként", "Every \(s) seconds", "Alle \(s) Sekunden", "Toutes les \(s) secondes", "Cada \(s) segundos")
    }

    // Settings: appearance
    static var appearance: String { tr("Megjelenés", "Appearance", "Erscheinungsbild", "Apparence", "Apariencia") }
    static var layout: String { tr("Elrendezés", "Layout", "Anordnung", "Disposition", "Disposición") }
    static var twoLine: String { tr("Kompakt (kétsoros)", "Compact (two lines)", "Kompakt (zweizeilig)", "Compact (deux lignes)", "Compacto (dos líneas)") }
    static var oneLine: String { tr("Egysoros", "One line", "Einzeilig", "Une ligne", "Una línea") }
    static var labelStrength: String { tr("Felirat erőssége", "Label strength", "Stärke der Beschriftung", "Intensité des libellés", "Intensidad de las etiquetas") }
    static var faint: String { tr("Halvány", "Faint", "Schwach", "Faible", "Tenue") }
    static var strong: String { tr("Erős", "Strong", "Stark", "Forte", "Fuerte") }
    static var labelStrengthHelp: String { tr("A feliratok (CPU, RAM…) vastagsága és kontrasztja a menüsorban. A középső állás az alapértelmezett.",
                                              "Weight and contrast of the labels (CPU, RAM…) in the menu bar. The middle position is the default.",
                                              "Schriftstärke und Kontrast der Beschriftungen (CPU, RAM …) in der Menüleiste. Die mittlere Position ist Standard.",
                                              "Graisse et contraste des libellés (CPU, RAM…) dans la barre des menus. La position centrale est celle par défaut.",
                                              "Grosor y contraste de las etiquetas (CPU, RAM…) en la barra de menús. La posición central es la predeterminada.") }
    static var legibility: String { tr("Olvashatóság", "Legibility", "Lesbarkeit", "Lisibilité", "Legibilidad") }
    static var legibilityHelp: String { tr("Ellentétes világosságú árnyék vagy körvonal a szöveg körül, hogy mintás háttér előtt is olvasható legyen.",
                                           "A contrasting shadow or outline around the text keeps it readable on any wallpaper.",
                                           "Ein kontrastierender Schatten oder Umriss hält den Text vor jedem Hintergrund lesbar.",
                                           "Une ombre ou un contour contrasté garde le texte lisible sur tous les fonds d’écran.",
                                           "Una sombra o un contorno de contraste mantiene el texto legible sobre cualquier fondo.") }
    static var contrastOff: String { tr("Nincs", "None", "Ohne", "Aucun", "Ninguno") }
    static var contrastShadow: String { tr("Árnyék", "Shadow", "Schatten", "Ombre", "Sombra") }
    static var contrastOutline: String { tr("Körvonal", "Outline", "Umriss", "Contour", "Contorno") }
    static var fahrenheit: String { tr("Hőmérséklet Fahrenheitben", "Temperature in Fahrenheit", "Temperatur in Fahrenheit", "Température en Fahrenheit", "Temperatura en Fahrenheit") }

    // Settings: warnings
    static var warnings: String { tr("Figyelmeztetések", "Warnings", "Warnungen", "Alertes", "Avisos") }
    static var colorWarnings: String { tr("Színes figyelmeztetés magas értékeknél", "Color warning for high values", "Farbige Warnung bei hohen Werten", "Alerte en couleur pour les valeurs élevées", "Aviso en color con valores altos") }
    static var loadLimit: String { tr("Terheltség határ", "Load limit", "Grenzwert Auslastung", "Seuil de charge", "Límite de carga") }
    static var tempLimit: String { tr("Hőmérséklet határ", "Temperature limit", "Grenzwert Temperatur", "Seuil de température", "Límite de temperatura") }
    static var warningsNote: String { tr("A határ felett narancssárga, jóval felette piros lesz az érték a menüsorban.",
                                         "Above the limit the value turns orange in the menu bar, well above it red.",
                                         "Über dem Grenzwert wird der Wert in der Menüleiste orange, weit darüber rot.",
                                         "Au-delà du seuil, la valeur devient orange dans la barre des menus, puis rouge bien au-delà.",
                                         "Por encima del límite, el valor se vuelve naranja en la barra de menús; muy por encima, rojo.") }

    // Settings: items
    static var items: String { tr("Menüsor elemei", "Menu bar items", "Elemente der Menüleiste", "Éléments de la barre des menus", "Elementos de la barra de menús") }
    static var defaults: String { tr("Alapértelmezett", "Restore defaults", "Standard", "Par défaut", "Predeterminado") }
    static var itemsNote: String { tr("A sorrendet a sorok megfogásával és húzásával állíthatod (vagy jobb klikk). A felirat a kétsoros nézetben az érték fölött jelenik meg. Kattints a menüsorra a részletes adatokért.",
                                      "Drag the rows to change the order (or right-click). In the two-line layout the label appears above the value. Click the menu bar readout for details.",
                                      "Ziehe die Zeilen, um die Reihenfolge zu ändern (oder Rechtsklick). Im zweizeiligen Layout steht die Beschriftung über dem Wert. Ein Klick auf die Anzeige in der Menüleiste zeigt Details.",
                                      "Faites glisser les lignes pour changer l’ordre (ou clic droit). En disposition sur deux lignes, le libellé s’affiche au-dessus de la valeur. Cliquez sur l’affichage de la barre des menus pour voir les détails.",
                                      "Arrastra las filas para cambiar el orden (o clic derecho). En la disposición de dos líneas, la etiqueta aparece encima del valor. Haz clic en la barra de menús para ver los detalles.") }
    static var moveFirst: String { tr("Előre a sor elejére", "Move to the beginning", "Ganz nach vorne", "Placer au début", "Mover al principio") }
    static var moveBack: String { tr("Egyet előre", "Move one forward", "Eins nach vorne", "Avancer d’une place", "Adelantar un puesto") }
    static var moveForward: String { tr("Egyet hátra", "Move one back", "Eins nach hinten", "Reculer d’une place", "Atrasar un puesto") }
    static var moveLast: String { tr("A sor végére", "Move to the end", "Ganz nach hinten", "Placer à la fin", "Mover al final") }
    static var dragHelp: String { tr("Fogd meg és húzd a kívánt helyre", "Drag to the desired position", "An die gewünschte Stelle ziehen", "Faites glisser à l’endroit voulu", "Arrastra hasta la posición deseada") }
    static var unit: String { tr("Mértékegység", "Unit", "Einheit", "Unité", "Unidad") }
    static var unitBytes: String { tr("Bájt (MB/s)", "Bytes (MB/s)", "Byte (MB/s)", "Octets (MB/s)", "Bytes (MB/s)") }
    static var unitBits: String { tr("Bit (Mb/s)", "Bits (Mb/s)", "Bit (Mb/s)", "Bits (Mb/s)", "Bits (Mb/s)") }
    static var unitHelp: String { tr("Hálózati sebesség bájtban (MB/s) vagy bitben (Mb/s)", "Network speed in bytes (MB/s) or bits (Mb/s)", "Netzwerkgeschwindigkeit in Byte (MB/s) oder Bit (Mb/s)", "Vitesse du réseau en octets (MB/s) ou en bits (Mb/s)", "Velocidad de red en bytes (MB/s) o bits (Mb/s)") }
    static var labelHelp: String { tr("Felirat a menüsorban (max. 6 karakter)", "Label in the menu bar (max. 6 characters)", "Beschriftung in der Menüleiste (max. 6 Zeichen)", "Libellé dans la barre des menus (6 caractères max.)", "Etiqueta en la barra de menús (máx. 6 caracteres)") }
    static var quit: String { tr("Kilépés", "Quit", "Beenden", "Quitter", "Salir") }

    // Metrics
    static var cpuUsage: String { tr("CPU terheltség", "CPU load", "CPU-Auslastung", "Charge du CPU", "Carga de la CPU") }
    static var cpuTemp: String { tr("CPU hőmérséklet", "CPU temperature", "CPU-Temperatur", "Température du CPU", "Temperatura de la CPU") }
    static var gpuUsage: String { tr("GPU terheltség", "GPU load", "GPU-Auslastung", "Charge du GPU", "Carga de la GPU") }
    static var gpuTemp: String { tr("GPU hőmérséklet", "GPU temperature", "GPU-Temperatur", "Température du GPU", "Temperatura de la GPU") }
    static var networkTraffic: String { tr("Hálózati forgalom", "Network traffic", "Netzwerkverkehr", "Trafic réseau", "Tráfico de red") }
    static var diskUsage: String { tr("Háttértár telítettség", "Storage usage", "Speicherbelegung", "Occupation du stockage", "Uso del almacenamiento") }
    static var diskIO: String { tr("Háttértár adatforgalom", "Storage activity", "Festplattenaktivität", "Activité du stockage", "Actividad del almacenamiento") }
    static var batteryLabel: String { tr("AKKU", "BATT", "AKKU", "BATT", "BATT") }

    // Value formats
    static var coreAverage: String { tr("Magok átlaga", "Average of cores", "Mittel der Kerne", "Moyenne des cœurs", "Media de los núcleos") }
    static var coreHottest: String { tr("Legmelegebb mag", "Hottest core", "Heißester Kern", "Cœur le plus chaud", "Núcleo más caliente") }
    static var usedPercent: String { tr("Használt %", "Used %", "Belegt %", "Utilisée %", "En uso %") }
    static var usedGB: String { tr("Használt GB", "Used GB", "Belegt GB", "Utilisée GB", "En uso GB") }
    static var pressurePercent: String { tr("Memórianyomás %", "Memory pressure %", "Speicherdruck %", "Pression mémoire %", "Presión de memoria %") }
    static var downAndUp: String { tr("Le- és feltöltés", "Download and upload", "Download und Upload", "Réception et envoi", "Descarga y subida") }
    static var downOnly: String { tr("Csak letöltés", "Download only", "Nur Download", "Réception seule", "Solo descarga") }
    static var upOnly: String { tr("Csak feltöltés", "Upload only", "Nur Upload", "Envoi seul", "Solo subida") }
    static var diskPercent: String { tr("Foglalt %", "Used %", "Belegt %", "Utilisé %", "Ocupado %") }
    static var freeSpace: String { tr("Szabad hely", "Free space", "Freier Speicher", "Espace libre", "Espacio libre") }
    static var readAndWrite: String { tr("Olvasás és írás", "Read and write", "Lesen und Schreiben", "Lecture et écriture", "Lectura y escritura") }
    static var combined: String { tr("Összesen", "Combined", "Gesamt", "Total", "Total") }
    static var percentAndTime: String { tr("Százalék + hátralévő idő", "Percentage + time remaining", "Prozent + Restzeit", "Pourcentage + temps restant", "Porcentaje + tiempo restante") }
    static var timeOnly: String { tr("Csak hátralévő idő", "Time remaining only", "Nur Restzeit", "Temps restant seul", "Solo tiempo restante") }
    static var percentOnly: String { tr("Csak százalék", "Percentage only", "Nur Prozent", "Pourcentage seul", "Solo porcentaje") }
}
