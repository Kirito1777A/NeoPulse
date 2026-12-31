import SwiftUI
import UIKit
import UserNotifications

struct Group: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var icon: String = "📁"
    var color: String = "Purple"
    var enabled = true
}
struct TaskItem: Codable, Identifiable, Equatable {
    var id = UUID()
    var title = ""
    var note = ""
    var icon = "🔔"
    var group: UUID?
    var minutes = 60
    var enabled = true
}
struct StateData: Codable {
    var groups = [Group(name: "Personal", icon: "⭐"), Group(name: "Health", icon: "💚", color: "Green"), Group(name: "Business", icon: "💼", color: "Blue"), Group(name: "Study", icon: "📚", color: "Orange")]
    var tasks: [TaskItem] = []
    var quiet = true
    var bed = 23 * 60
    var wake = 7 * 60
    var sound = true
}
struct Notice {
    var id: String
    var content: UNMutableNotificationContent
    var trigger: UNNotificationTrigger
}
enum Scheduler {
    static let limit = 63 // Reserve one slot for a manual test.
    static func active(_ task: TaskItem, _ state: StateData) -> Bool {
        task.enabled && (state.groups.first { $0.id == task.group }?.enabled ?? true)
    }
    static func slots(step: Int, wake: Int, bed: Int) -> [Int] {
        let span = (bed - wake + 1440) % 1440
        guard span > 0, step > 0 else { return [] }
        return stride(from: 0, to: span, by: step).map { (wake + $0) % 1440 }
    }
    static func content(_ task: TaskItem, _ state: StateData) -> UNMutableNotificationContent {
        let c = UNMutableNotificationContent()
        c.title = task.icon + " " + task.title
        c.body = task.note.isEmpty ? (state.groups.first { $0.id == task.group }?.name ?? "Neo Pulse") : task.note
        if state.sound { c.sound = .default }
        return c
    }
    static func plan(_ state: StateData) -> [Notice] {
        state.tasks.filter { active($0, state) }.flatMap { task -> [Notice] in
            let step = max(1, task.minutes)
            let c = content(task, state)
            let id = "pulse-" + task.id.uuidString
            if !state.quiet {
                return [Notice(id: id, content: c, trigger: UNTimeIntervalNotificationTrigger(timeInterval: Double(step) * 60, repeats: true))]
            }
            return slots(step: step, wake: state.wake, bed: state.bed).map { minute in
                let date = DateComponents(hour: minute / 60, minute: minute % 60)
                return Notice(id: id + "-" + String(minute), content: c, trigger: UNCalendarNotificationTrigger(dateMatching: date, repeats: true))
            }
        }
    }
}
@MainActor final class Store: ObservableObject {
    @Published private(set) var data: StateData
    @Published var status = ""
    @Published private(set) var busy = false
    private let center = UNUserNotificationCenter.current()
    private let key = "NeoPulse.state.v1"
    init() {
        data = (UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(StateData.self, from: $0) }) ?? StateData()
    }
    var count: Int { Scheduler.plan(data).count }
    func permission() async -> Bool {
        do {
            let s = await center.notificationSettings()
            if s.authorizationStatus == .authorized || s.authorizationStatus == .provisional || s.authorizationStatus == .ephemeral { return true }
            if s.authorizationStatus == .denied { status = "Allow notifications in iPhone Settings > Notifications > Neo Pulse."; return false }
            let ok = try await center.requestAuthorization(options: [.alert, .sound, .badge])
            if !ok { status = "Notifications were not allowed." }
            return ok
        } catch { status = error.localizedDescription; return false }
    }
    func apply(_ draft: StateData) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        if draft.quiet && draft.bed == draft.wake { status = "Bedtime and wake time must be different."; return }
        let plan = Scheduler.plan(draft)
        guard plan.count <= Scheduler.limit else {
            status = "This setup needs \(plan.count) notification slots; the limit is \(Scheduler.limit). Use longer intervals, pause tasks, or disable sleep mode. Nothing was changed."
            return
        }
        if !plan.isEmpty {
            guard await permission() else { return }
        }
        let previous = Scheduler.plan(data)
        let pending = await center.pendingNotificationRequests()
        let oldIDs = pending.map(\.identifier).filter { $0.hasPrefix("pulse-") }
        center.removePendingNotificationRequests(withIdentifiers: oldIDs)
        do {
            for item in plan {
                try await center.add(UNNotificationRequest(identifier: item.id, content: item.content, trigger: item.trigger))
            }
            let encoded = try JSONEncoder().encode(draft)
            UserDefaults.standard.set(encoded, forKey: key)
            data = draft
            status = ""
        } catch {
            center.removePendingNotificationRequests(withIdentifiers: plan.map(\.id))
            for item in previous { try? await center.add(UNNotificationRequest(identifier: item.id, content: item.content, trigger: item.trigger)) }
            status = "Could not save reminders: " + error.localizedDescription
        }
    }
    func test(_ task: TaskItem? = nil) async {
        guard !busy else { return }
        guard await permission() else { return }
        let item = task ?? TaskItem(title: "Band connection test", note: "Neo Pulse is working!", icon: "🔔")
        do {
            try await center.add(UNNotificationRequest(identifier: UUID().uuidString, content: Scheduler.content(item, data), trigger: UNTimeIntervalNotificationTrigger(timeInterval: 5, repeats: false)))
            status = "Test in 5 seconds. Lock your iPhone now."
        } catch { status = error.localizedDescription }
    }
}
final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification, withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list, .sound])
    }
}
@main struct NeoPulseApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @StateObject private var store = Store()
    var body: some Scene {
        WindowGroup { RootView().environmentObject(store).preferredColorScheme(.dark) }
    }
}
let accents: [String: Color] = ["Purple": .purple, "Green": .green, "Blue": .blue, "Orange": .orange, "Pink": .pink, "Yellow": .yellow, "Gray": .gray]
struct RootView: View {
    @EnvironmentObject var store: Store
    var body: some View {
        TabView {
            TaskList().tabItem { Label("Tasks", systemImage: "list.bullet") }
            GroupsView().tabItem { Label("Categories", systemImage: "folder") }
            SettingsView().tabItem { Label("Settings", systemImage: "gearshape") }
        }.tint(.purple)
        .alert("Neo Pulse", isPresented: Binding(get: { !store.status.isEmpty }, set: { if !$0 { store.status = "" } })) {
            Button("OK") { store.status = "" }
        } message: { Text(store.status) }
    }
}
struct TaskList: View {
    @EnvironmentObject var store: Store
    @State private var filter: UUID?
    @State private var editing: TaskItem?
    var items: [TaskItem] { store.data.tasks.filter { filter == nil || $0.group == filter } }
    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label("\(store.data.tasks.filter { Scheduler.active($0, store.data) }.count) active", systemImage: "bell.badge")
                    Spacer()
                    Label(store.data.quiet ? "Sleep on" : "Sleep off", systemImage: "moon")
                }.font(.subheadline).foregroundStyle(.secondary).padding(.horizontal)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack {
                        chip("All", nil)
                        ForEach(store.data.groups) { g in chip(g.icon + " " + g.name, g.id) }
                    }.padding(.horizontal)
                }
                if items.isEmpty {
                    Spacer()
                    Image(systemName: "bell.badge").font(.system(size: 45)).foregroundStyle(.purple)
                        .frame(maxWidth: .infinity)
                    Text("No reminders yet").font(.title2.bold()).frame(maxWidth: .infinity)
                    Button("Create a reminder") { editing = TaskItem(group: filter) }.frame(maxWidth: .infinity)
                    Spacer()
                } else {
                    List {
                        ForEach(items) { t in
                            HStack(spacing: 12) {
                                Text(t.icon).font(.title2).frame(width: 44, height: 44).background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(t.title).font(.headline)
                                    Text("Every \(t.minutes) min · " + (store.data.groups.first { $0.id == t.group }?.name ?? "Uncategorized")).font(.caption).foregroundStyle(.secondary)
                                    if t.enabled && !Scheduler.active(t, store.data) { Text("Category paused").font(.caption2).foregroundStyle(.orange) }
                                }.frame(maxWidth: .infinity, alignment: .leading)
                                Toggle("", isOn: Binding(get: { t.enabled }, set: { val in
                                    var d = store.data
                                    if let i = d.tasks.firstIndex(where: { $0.id == t.id }) { d.tasks[i].enabled = val; Task { await store.apply(d) } }
                                })).labelsHidden().disabled(store.busy)
                            }.contentShape(Rectangle()).onTapGesture { editing = t }
                            .swipeActions(edge: .leading) { Button { Task { await store.test(t) } } label: { Label("Send", systemImage: "paperplane") }.tint(.purple) }
                            .swipeActions { Button(role: .destructive) {
                                var d = store.data; d.tasks.removeAll { $0.id == t.id }; Task { await store.apply(d) }
                            } label: { Label("Delete", systemImage: "trash") } }
                        }
                    }.listStyle(.insetGrouped)
                }
            }
            .navigationTitle("Neo Pulse")
            .toolbar { Button { editing = TaskItem(group: filter) } label: { Image(systemName: "plus.circle.fill").font(.title2) }.disabled(store.busy) }
            .sheet(item: $editing) { t in TaskEditor(item: t).modifier(StatusAlert()) }
        }
    }
    func chip(_ label: String, _ id: UUID?) -> some View {
        Button { filter = id } label: { Text(label).font(.subheadline).padding(.horizontal, 14).padding(.vertical, 9).background(filter == id ? Color.purple : Color.gray.opacity(0.2), in: Capsule()).foregroundStyle(.white) }.buttonStyle(.plain)
    }
}
struct TaskEditor: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) var dismiss
    @State var item: TaskItem
    @State private var isCustom = false
    let intervals = [1,5,10,15,20,30,45,60,90,120,180,240,360,720,1440]
    let icons = ["🔔","💧","☕","💻","📚","🎯","💼","🏃","❤️","💊","🏭","🧠","⭐","📝","💰","🍎","🧘","🎮","🕒","✅","📱","🚶","🌙","🔥"]
    var body: some View {
        NavigationStack {
            Form {
                Section("Task") {
                    TextField("Name", text: $item.title)
                    TextField("Optional note", text: $item.note, axis: .vertical)
                    Picker("Category", selection: $item.group) {
                        Text("Uncategorized").tag(UUID?.none)
                        ForEach(store.data.groups) { g in Text(g.icon + " " + g.name).tag(Optional(g.id)) }
                    }
                    Toggle("Enabled", isOn: $item.enabled)
                }
                Section("Icon") {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 6)) {
                        ForEach(icons, id: \.self) { icon in
                            Button { item.icon = icon } label: {
                                Text(icon).font(.title2).frame(maxWidth: .infinity).padding(6)
                                    .background(item.icon == icon ? Color.purple.opacity(0.5) : Color.clear, in: RoundedRectangle(cornerRadius: 8))
                            }.buttonStyle(.plain)
                        }
                    }
                }
                Section("Repeat every") {
                    Toggle("Custom interval", isOn: $isCustom)
                    if isCustom {
                        TextField("Minutes (1–1440)", value: $item.minutes, format: .number).keyboardType(.numberPad)
                    } else {
                        Picker("Interval", selection: $item.minutes) {
                            ForEach(intervals, id: \.self) { n in Text(n >= 60 && n % 60 == 0 ? "\(n/60) hr" : "\(n) min").tag(n) }
                        }
                    }
                    if store.data.quiet { Text("Reminders repeat during your waking hours, anchored to wake time.").font(.caption).foregroundStyle(.secondary) }
                }
                Section {
                    Button("Send test in 5 seconds") { Task { await store.test(item) } }.disabled(item.title.isEmpty)
                }
            }.navigationTitle("Reminder").navigationBarTitleDisplayMode(.inline)
                .onAppear { isCustom = !intervals.contains(item.minutes) }
                .onChange(of: isCustom) { custom in if !custom && !intervals.contains(item.minutes) { item.minutes = 60 } }
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") {
                            var d = store.data
                            if let i = d.tasks.firstIndex(where: { $0.id == item.id }) { d.tasks[i] = item } else { d.tasks.append(item) }
                            Task { await store.apply(d); if store.status.isEmpty { dismiss() } }
                        }.disabled(item.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !(1...1440).contains(item.minutes) || store.busy)
                    }
                }
        }
    }
}
struct GroupsView: View {
    @EnvironmentObject var store: Store
    @State private var editing: Group?
    var body: some View {
        NavigationStack {
            List {
                ForEach(store.data.groups) { g in
                    HStack {
                        Text(g.icon).font(.title2)
                        VStack(alignment: .leading) {
                            Text(g.name).font(.headline).foregroundStyle(accents[g.color] ?? .purple)
                            Text("\(store.data.tasks.filter { $0.group == g.id }.count) tasks").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Toggle("", isOn: Binding(get: { g.enabled }, set: { val in
                            var d = store.data
                            if let i = d.groups.firstIndex(where: { $0.id == g.id }) { d.groups[i].enabled = val; Task { await store.apply(d) } }
                        })).labelsHidden().disabled(store.busy)
                    }.contentShape(Rectangle()).onTapGesture { editing = g }
                    .swipeActions { Button(role: .destructive) {
                        var d = store.data; d.groups.removeAll { $0.id == g.id }
                        for i in d.tasks.indices where d.tasks[i].group == g.id { d.tasks[i].group = nil; if !g.enabled { d.tasks[i].enabled = false } }
                        Task { await store.apply(d) }
                    } label: { Label("Delete", systemImage: "trash") } }
                }
            }.navigationTitle("Categories")
                .toolbar { Button { editing = Group(name: "") } label: { Image(systemName: "plus.circle.fill").font(.title2) }.disabled(store.busy) }
                .sheet(item: $editing) { g in GroupEditor(group: g).modifier(StatusAlert()) }
        }
    }
}
struct GroupEditor: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) var dismiss
    @State var group: Group
    var body: some View {
        NavigationStack {
            Form {
                TextField("Category name", text: $group.name)
                TextField("Icon (emoji)", text: $group.icon)
                Picker("Color", selection: $group.color) { ForEach(accents.keys.sorted(), id: \.self) { k in Text(k).foregroundStyle(accents[k] ?? .purple).tag(k) } }
                Toggle("Enabled", isOn: $group.enabled)
            }.navigationTitle("Category").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") {
                            var d = store.data
                            if let i = d.groups.firstIndex(where: { $0.id == group.id }) { d.groups[i] = group } else { d.groups.append(group) }
                            Task { await store.apply(d); if store.status.isEmpty { dismiss() } }
                        }.disabled(group.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || store.busy)
                    }
                }
        }
    }
}
struct SettingsView: View {
    @EnvironmentObject var store: Store
    @State private var draft = StateData()
    var body: some View {
        NavigationStack {
            Form {
                Section("Sleep mode") {
                    Toggle("Pause during sleep", isOn: $draft.quiet)
                    if draft.quiet {
                        DatePicker("Bedtime", selection: time(\.bed), displayedComponents: .hourAndMinute)
                        DatePicker("Wake up", selection: time(\.wake), displayedComponents: .hourAndMinute)
                        Text("No scheduled reminders from bedtime until wake-up. Reminders start at wake-up, then repeat on the chosen interval.").font(.caption).foregroundStyle(.secondary)
                    }
                    Toggle("Notification sound", isOn: $draft.sound)
                    Button("Save settings") {
                        var d = store.data; d.quiet = draft.quiet; d.bed = draft.bed; d.wake = draft.wake; d.sound = draft.sound
                        Task { await store.apply(d) }
                    }.disabled(store.busy)
                }
                Section("Notifications") {
                    Button("Send test notification") { Task { await store.test() } }
                    LabeledContent("Scheduled slots", value: "\(store.count)/\(Scheduler.limit)")
                    Text("With sleep mode, each daily reminder time needs a separate iOS schedule. Very short intervals or many active tasks may exceed the limit. Use longer intervals, pause a group, or turn sleep mode off.").font(.caption).foregroundStyle(.secondary)
                }
                Section("Huawei Band") {
                    Text("Enable Share System Notifications under iPhone Bluetooth > your band, and allow Neo Pulse notifications in iPhone Settings. In Huawei Health, enable app notifications, then lock your phone and send a test.")
                }
            }.navigationTitle("Settings").onAppear { draft = store.data }.onChange(of: store.data.tasks) { _ in draft = store.data }.onChange(of: store.data.groups) { _ in draft = store.data }
        }
    }
    func time(_ kp: WritableKeyPath<StateData, Int>) -> Binding<Date> {
        Binding(get: {
            Calendar.current.date(bySettingHour: draft[keyPath: kp] / 60, minute: draft[keyPath: kp] % 60, second: 0, of: Date()) ?? Date()
        }, set: { date in
            let c = Calendar.current.dateComponents([.hour, .minute], from: date)
            draft[keyPath: kp] = (c.hour ?? 0) * 60 + (c.minute ?? 0)
        })
    }
}

struct StatusAlert: ViewModifier {
    @EnvironmentObject var store: Store
    func body(content: Content) -> some View {
        content.alert("Neo Pulse", isPresented: Binding(get: { !store.status.isEmpty }, set: { if !$0 { store.status = "" } })) {
            Button("OK") { store.status = "" }
        } message: { Text(store.status) }
    }
}
