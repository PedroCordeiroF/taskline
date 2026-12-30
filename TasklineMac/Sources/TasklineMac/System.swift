import AppKit
import Carbon.HIToolbox
import TasklineCore
import UserNotifications

enum HotKeyChoice: String, CaseIterable, Identifiable {
    case controlOptionSpace = "⌃⌥Espaço"
    case optionSpace = "⌥Espaço"
    case controlShiftSpace = "⌃⇧Espaço"
    case commandShiftK = "⌘⇧K"
    case off = "Desligado"
    var id: String { rawValue }

    var code: (key: Int, modifiers: Int)? {
        switch self {
        case .controlOptionSpace: return (kVK_Space, controlKey | optionKey)
        case .optionSpace: return (kVK_Space, optionKey)
        case .controlShiftSpace: return (kVK_Space, controlKey | shiftKey)
        case .commandShiftK: return (kVK_ANSI_K, cmdKey | shiftKey)
        case .off: return nil
        }
    }
}

/// Atalho global sem pedir permissão de Acessibilidade.
final class HotKey {
    private static var action: (() -> Void)?
    private var reference: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private static var themeAction: (() -> Void)?
    private var themeReference: EventHotKeyRef?

    /// Claro ↔ escuro de qualquer lugar, na combinação escolhida (padrão ⌘⇧L). Chamar depois de `register`.
    func registerThemeToggle(_ combo: KeyCombo, action: @escaping () -> Void) {
        HotKey.themeAction = action
        if let themeReference { UnregisterEventHotKey(themeReference) }
        themeReference = nil
        guard let code = combo.keyCode else { return }
        var modifiers = 0
        if combo.command { modifiers |= cmdKey }
        if combo.shift { modifiers |= shiftKey }
        if combo.option { modifiers |= optionKey }
        if combo.control { modifiers |= controlKey }
        let id = EventHotKeyID(signature: OSType(0x544C_4E45), id: 2)
        RegisterEventHotKey(UInt32(code), UInt32(modifiers), id, GetApplicationEventTarget(), 0, &themeReference)
    }

    func register(_ choice: HotKeyChoice, action: @escaping () -> Void) {
        HotKey.action = action
        if let reference { UnregisterEventHotKey(reference) }
        reference = nil
        if handler == nil {
            var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetApplicationEventTarget(), { _, event, _ -> OSStatus in
                var id = EventHotKeyID()
                GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                  nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
                let theme = id.id == 2
                DispatchQueue.main.async { theme ? HotKey.themeAction?() : HotKey.action?() }
                return noErr
            }, 1, &spec, nil, &handler)
        }
        guard let code = choice.code else { return }
        let id = EventHotKeyID(signature: OSType(0x544C_4E45), id: 1)
        RegisterEventHotKey(UInt32(code.key), UInt32(code.modifiers), id, GetApplicationEventTarget(), 0, &reference)
    }
}

enum Notifications {
    /// Fora de um pacote .app (ex.: `swift run`) o sistema não permite notificações.
    private static var available: Bool { Bundle.main.bundleURL.pathExtension == "app" }

    static func requestPermission() async {
        guard available else { return }
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
    }

    static func schedule(_ snapshot: Snapshot, now: Date = Date()) {
        guard available else { return }
        var planned: [(id: String, title: String, body: String, date: Date)] = []
        for task in snapshot.tasks where task.isOpen {
            if let start = task.scheduledAt {
                planned.append(("start-" + task.id.uuidString, task.title, "Começa agora", start))
            }
            if let due = task.dueDate {
                let parts = (task.dueTime ?? "09:00").split(separator: ":").compactMap { Int($0) }
                let minute = parts.count >= 2 ? parts[0] * 60 + parts[1] : 540
                planned.append(("due-" + task.id.uuidString, task.title, "Vence hoje", due.date(minute: minute)))
            }
            if let remind = task.remindAt {
                planned.append(("remind-" + task.id.uuidString, task.title, "Lembrete", remind))
            }
        }
        let center = UNUserNotificationCenter.current()
        center.removeAllPendingNotificationRequests()
        for item in planned.filter({ $0.date > now }).sorted(by: { $0.date < $1.date }).prefix(60) {
            let content = UNMutableNotificationContent()
            content.title = item.title
            content.body = item.body
            content.sound = .default
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, item.date.timeIntervalSince(now)), repeats: false)
            center.add(UNNotificationRequest(identifier: item.id, content: content, trigger: trigger))
        }
    }
}

enum Open {
    static func web(_ text: String) {
        if let url = URL(string: text), ["https", "http"].contains(url.scheme ?? "") { NSWorkspace.shared.open(url) }
    }

    static func maps(_ place: String) {
        var parts = URLComponents(string: "https://maps.apple.com/")
        parts?.queryItems = [URLQueryItem(name: "q", value: place)]
        if let url = parts?.url { NSWorkspace.shared.open(url) }
    }

    static func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    /// Só videoconferência: no campo de link, no local ou nas notas.
    static func meetingLink(_ event: LocalEvent) -> String? {
        MeetingLink.find(url: event.url, location: event.location, notes: event.notes)
    }
}
