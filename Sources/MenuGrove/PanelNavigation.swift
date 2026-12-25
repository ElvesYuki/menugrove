import AppKit
import GroveCore
import Observation

@MainActor @Observable
final class PanelNavigation {
    var query = "" { didSet { if oldValue != query { selection = nil } } }
    var selection: String?
    // A drag can leave the panel. Only export an opaque, session-local value.
    @ObservationIgnored private var dragTokens = [String: String]()

    func payload(for id: String) -> String {
        if let token = dragTokens[id] { return token }
        let token = UUID().uuidString
        dragTokens[id] = token
        return token
    }

    func entries(_ model: Launcher) -> [Entry] {
        model.options.ordered(model.prefs.apps).filter { query.isEmpty || $0.title.localizedCaseInsensitiveContains(query) }
    }

    func target(_ model: Launcher) -> Entry? {
        let apps = entries(model)
        guard let selection else { return apps.first }
        return apps.first { $0.id == selection }
    }

    func move(_ payload: String, onto id: String, model: Launcher) -> Bool {
        guard !model.needsRecovery, model.launchingID == nil,
              let source = dragTokens.first(where: { $0.value == payload })?.key,
              let result = model.options.moving(source, onto: id,
                  in: model.prefs.apps, visible: Set(entries(model).map(\.id))) else { return false }
        model.prefs.apps = result
        return true
    }

    func handle(_ event: NSEvent, model: Launcher) -> Bool {
        guard !model.needsRecovery, event.type == .keyDown,
              event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty,
              event.keyCode == 125 || event.keyCode == 126 else { return false }
        selection = PanelOptions.step(selection, ids: entries(model).map(\.id), forward: event.keyCode == 125)
        return true
    }
}
