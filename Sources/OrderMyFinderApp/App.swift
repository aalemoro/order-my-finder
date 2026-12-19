import AppKit
import SwiftUI

@main
struct OrderMyFinderApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
                .sheet(isPresented: $model.showsSetup) {
                    SetupSheet().environmentObject(model)
                }
                .onAppear {
                    model.look()
                    model.startTimer()
                }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1120, height: 720)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandMenu("Plan") {
                Button("Look Again") { model.look() }
                    .keyboardShortcut("r")
                Button("Undo the Last Run") { model.undo() }
                    .keyboardShortcut("z", modifiers: [.command, .shift])
                    .disabled(model.lastRun == nil)
            }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // `--screenshots FIXTURE OUTPUT` draws the screens to PNG files and quits.
        let arguments = CommandLine.arguments
        if let index = arguments.firstIndex(of: "--screenshots"), arguments.count > index + 2 {
            Screenshots.run(fixture: arguments[index + 1], output: arguments[index + 2])
            exit(0)
        }
        // Started from `swift run` there is no bundle, so ask for a Dock icon and focus.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}
