import SwiftUI
import SwiftTerm
import AppKit

// MARK: - App Delegate

class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)

        // Set dock icon from icns file next to the binary
        let binaryDir = Bundle.main.executableURL?.deletingLastPathComponent().path ?? "."
        let candidates = [
            "\(binaryDir)/SonaWorkers.icns",
            "\(binaryDir)/../SonaWorkers.icns",
            Bundle.main.path(forResource: "SonaWorkers", ofType: "icns"),
        ].compactMap { $0 }

        for path in candidates {
            if let icon = NSImage(contentsOfFile: path) {
                NSApp.applicationIconImage = icon
                break
            }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        return true
    }
}

// MARK: - Worker Model

class Worker: ObservableObject, Identifiable {
    let id: String
    let label: String

    @Published var status: WorkerStatus = .starting
    @Published var eventsHandled: Int = 0

    let terminalView: LocalProcessTerminalView
    var coordinator: WorkerCoordinator?

    init(label: String) {
        self.id = "worker-\(Date().timeIntervalSince1970.description.replacingOccurrences(of: ".", with: "").suffix(10))"
        self.label = label
        self.terminalView = LocalProcessTerminalView(frame: NSRect(x: 0, y: 0, width: 900, height: 600))
    }

    func startProcess() {
        let coord = WorkerCoordinator(worker: self)
        self.coordinator = coord
        terminalView.processDelegate = coord
        coord.terminalView = terminalView
        coord.startProcess()
    }

    enum WorkerStatus: String {
        case starting = "Starting"
        case idle = "Idle"
        case busy = "Busy"
        case offline = "Offline"
        case restarting = "Restarting"

        var color: SwiftUI.Color {
            switch self {
            case .starting, .restarting: return .yellow
            case .idle: return .green
            case .busy: return .orange
            case .offline: return .red
            }
        }
    }
}

// MARK: - Worker Manager

class WorkerManager: ObservableObject {
    @Published var workers: [Worker] = []
    @Published var selectedWorkerId: String?

    private var healthTimer: Timer?

    init() {
        for _ in 0..<Config.initialWorkerCount {
            addWorker()
        }
        if Config.healthEndpoint != nil {
            startHealthPolling()
        }
    }

    func addWorker() {
        let index = workers.count + 1
        let worker = Worker(label: "Worker \(index)")
        workers.append(worker)
        selectedWorkerId = worker.id
        DispatchQueue.main.async {
            worker.startProcess()
        }
    }

    func removeWorker(_ worker: Worker) {
        guard workers.count > 1 else { return }
        workers.removeAll { $0.id == worker.id }
        if selectedWorkerId == worker.id {
            selectedWorkerId = workers.first?.id
        }
    }

    func restartWorker(_ worker: Worker) {
        worker.status = .restarting
        worker.coordinator?.restart()
    }

    private func startHealthPolling() {
        healthTimer = Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] _ in
            self?.pollHealth()
        }
    }

    private func pollHealth() {
        guard let endpoint = Config.healthEndpoint,
              let url = URL(string: endpoint) else { return }

        URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
            guard let data = data,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let serverWorkers = json["workers"] as? [[String: Any]] else { return }

            DispatchQueue.main.async {
                for worker in self?.workers ?? [] {
                    if let match = serverWorkers.first(where: { $0["workerId"] as? String == worker.id }) {
                        let serverStatus = match["status"] as? String ?? "offline"
                        switch serverStatus {
                        case "idle": worker.status = .idle
                        case "busy": worker.status = .busy
                        case "offline": break
                        default: break
                        }
                    }
                }
            }
        }.resume()
    }

    deinit {
        healthTimer?.invalidate()
    }
}

// MARK: - App Entry Point

@main
struct SonaWorkersApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @StateObject private var manager = WorkerManager()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(manager)
                .frame(minWidth: 1000, minHeight: 600)
        }
    }
}

// MARK: - Content View (Sidebar + Terminal)

struct ContentView: View {
    @EnvironmentObject var manager: WorkerManager

    var body: some View {
        NavigationSplitView {
            SidebarView()
        } detail: {
            TerminalContainerView()
                .environmentObject(manager)
        }
    }
}

// MARK: - Sidebar

struct SidebarView: View {
    @EnvironmentObject var manager: WorkerManager

    var body: some View {
        List(selection: $manager.selectedWorkerId) {
            ForEach(manager.workers) { worker in
                WorkerRow(worker: worker)
                    .tag(worker.id)
                    .contextMenu {
                        Button("Restart") { manager.restartWorker(worker) }
                        if manager.workers.count > 1 {
                            Button("Remove", role: .destructive) { manager.removeWorker(worker) }
                        }
                    }
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom) {
            HStack {
                Button(action: { manager.addWorker() }) {
                    Label("Add Worker", systemImage: "plus")
                        .font(.caption)
                }
                .buttonStyle(.borderless)
                Spacer()
                Text("\(manager.workers.count) worker\(manager.workers.count == 1 ? "" : "s")")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .navigationTitle("Workers")
    }
}

struct WorkerRow: View {
    @ObservedObject var worker: Worker

    var body: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(worker.status.color)
                .frame(width: 8, height: 8)
            VStack(alignment: .leading, spacing: 2) {
                Text(worker.label)
                    .font(.system(.body, design: .monospaced))
                Text(worker.status.rawValue)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if worker.eventsHandled > 0 {
                Text("\(worker.eventsHandled)")
                    .font(.caption)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(.quaternary)
                    .clipShape(Capsule())
            }
        }
        .padding(.vertical, 4)
    }
}

// MARK: - Terminal Container (keeps all terminals alive, toggles visibility)

struct TerminalContainerView: NSViewRepresentable {
    @EnvironmentObject var manager: WorkerManager

    func makeNSView(context: Context) -> NSView {
        let container = NSView()
        container.wantsLayer = true
        return container
    }

    func updateNSView(_ container: NSView, context: Context) {
        for worker in manager.workers {
            if worker.terminalView.superview != container {
                worker.terminalView.frame = container.bounds
                worker.terminalView.autoresizingMask = [.width, .height]
                container.addSubview(worker.terminalView)
            }
        }

        for subview in container.subviews {
            if let termView = subview as? LocalProcessTerminalView,
               !manager.workers.contains(where: { $0.terminalView === termView }) {
                termView.removeFromSuperview()
            }
        }

        for worker in manager.workers {
            worker.terminalView.isHidden = (worker.id != manager.selectedWorkerId)
        }
    }
}

// MARK: - Worker Coordinator (Process Lifecycle)

class WorkerCoordinator: NSObject, LocalProcessTerminalViewDelegate {
    weak var terminalView: LocalProcessTerminalView?
    let worker: Worker
    private var autoRestartEnabled = true
    private var contextWatchTimer: Timer?

    init(worker: Worker) {
        self.worker = worker
    }

    func startContextWatch() {
        contextWatchTimer?.invalidate()
        contextWatchTimer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            self?.checkForContextLimit()
        }
    }

    private func checkForContextLimit() {
        guard let view = terminalView else { return }
        let terminal = view.getTerminal()
        let rows = terminal.rows
        var screenText = ""
        for row in max(0, rows - 5)..<rows {
            if let line = terminal.getLine(row: row) {
                screenText += line.translateToString() + "\n"
            }
        }
        if screenText.contains("Context limit reached") || screenText.contains("/compact or /clear") {
            print("[\(worker.label)] Context limit detected — auto-sending /compact")
            view.send(txt: "/compact\r")
        }
    }

    func startProcess() {
        guard let view = terminalView else { return }

        let env = Config.buildEnvironment(workerId: worker.id)

        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.worker.status = .starting

            // Clear terminal buffer before (re)starting so old sessions don't stack
            let terminal = view.getTerminal()
            terminal.resetToInitialState()

            view.startProcess(
                executable: Config.claudeBinary,
                args: Config.buildArgs(),
                environment: env,
                currentDirectory: Config.workingDirectory
            )

            if Config.channelServer != nil {
                self.scheduleAutoConfirm()
            }
            self.startContextWatch()
        }
    }

    func restart() {
        autoRestartEnabled = true
        worker.status = .restarting
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
            self?.startProcess()
        }
    }

    func scheduleAutoConfirm() {
        // Auto-confirm development channels warning and workspace trust prompts
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
            self?.terminalView?.send(txt: "\r")
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 4.0) { [weak self] in
            self?.terminalView?.send(txt: "\r")
        }
    }

    // MARK: - LocalProcessTerminalViewDelegate

    func sizeChanged(source: LocalProcessTerminalView, newCols: Int, newRows: Int) {}

    func setTerminalTitle(source: LocalProcessTerminalView, title: String) {
        DispatchQueue.main.async {
            NSApp.mainWindow?.title = "SonaWorkers — \(self.worker.label)"
        }
    }

    func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}

    func processTerminated(source: TerminalView, exitCode: Int32?) {
        print("[\(worker.label)] Process exited with code: \(exitCode ?? -1)")
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.worker.status = .offline

            if self.autoRestartEnabled {
                print("[\(self.worker.label)] Auto-restarting in 3s...")
                self.worker.status = .restarting
                DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) { [weak self] in
                    self?.startProcess()
                }
            }
        }
    }
}
