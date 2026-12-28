import SwiftUI
import IOKit.ps
import ServiceManagement
import UserNotifications
import OSLog

func battery() -> Reading? {
    guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
          let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
    for source in sources {
        guard let d = IOPSGetPowerSourceDescription(info,source)?.takeUnretainedValue() as? [String:Any],
              d["Type"] as? String == "InternalBattery",
              let now = d["Current Capacity"] as? Int, let max = d["Max Capacity"] as? Int,
              max > 0, (0...max).contains(now),
              let power = d["Power Source State"] as? String, ["AC Power","Battery Power"].contains(power) else { continue }
        return Reading(percent:now*100/max, ac:power=="AC Power",charging:d["Is Charging"] as? Bool ?? false)
    }
    return nil
}

@MainActor final class Controller: NSObject, NSApplicationDelegate, ObservableObject, NSMenuDelegate, UNUserNotificationCenterDelegate {
    let prefs = UserDefaults.standard
    let log = Logger(subsystem:"fr.local.AutoEco",category:"Énergie")
    @Published var reading: Reading?
    @Published var low = ProcessInfo.processInfo.isLowPowerModeEnabled
    @Published var policy = Policy()
    @Published var problem = ""
    @Published var notice = ""
    @Published var login = false
    @Published var limit = 30
    @Published var enabled = true
    @Published var offAC = true
    @Published var hiddenDock = false
    @Published var alerts = false
    var pending: Task<Void,Never>?
    var failed = false
    var busy = false
    @Published var chargeText = ""
    var chargeTimer: Timer?
    var lastIndicator: Indicator?
    var lastValue: String?
    var bar: NSStatusItem!
    var window: NSWindow!
    var source: CFRunLoopSource?
    var label: String { reading.map { "\($0.percent) %" } ?? "—" }
    var mode: String { low ? "Activé" : "Désactivé" }
    var status: String { !enabled ? "Suspendue" : policy.override ? "Choix manuel" : failed ? "Bloquée" : "Active" }
    var power: String { reading.map { $0.ac ? ($0.charging ? "En charge" : "Sur secteur") : "Sur batterie" } ?? "Batterie indisponible" }

    func applicationDidFinishLaunching(_ notification: Notification) {
        prefs.register(defaults:["limit":30,"enabled":true,"offAC":true])
        limit = min(95,max(5,prefs.integer(forKey:"limit")))
        enabled = prefs.bool(forKey:"enabled")
        offAC = prefs.bool(forKey:"offAC")
        hiddenDock = prefs.bool(forKey:"dock")
        alerts = prefs.bool(forKey:"alerts")
        UNUserNotificationCenter.current().delegate = self
        NSApp.setActivationPolicy(hiddenDock ? .accessory : .regular)
        let main = NSMenu()
        let root = main.addItem(withTitle:"AutoEco",action:nil,keyEquivalent:"")
        let appMenu = NSMenu()
        root.submenu = appMenu
        appMenu.addItem(withTitle:"Fermer",action:#selector(NSWindow.performClose(_:)),keyEquivalent:"w")
        appMenu.addItem(withTitle:"Quitter AutoEco",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
        NSApp.mainMenu = main
        bar = NSStatusBar.system.statusItem(withLength:NSStatusItem.variableLength)
        bar.menu = NSMenu()
        bar.menu?.delegate = self
        window = NSWindow(contentViewController:NSHostingController(rootView:Panel(c:self)))
        window.styleMask = [.titled,.closable,.miniaturizable]
        window.title = "AutoEco"
        window.isReleasedWhenClosed = false
        window.center()
        if !prefs.bool(forKey:"initialized") {
            prefs.set(true,forKey:"initialized")
            setLogin(true)
            show()
        } else { refreshLogin() }
        source = IOPSNotificationCreateRunLoopSource({ _ in
            Task { @MainActor in (NSApp.delegate as? Controller)?.schedule() }
        },nil)?.takeRetainedValue()
        if let source { CFRunLoopAddSource(CFRunLoopGetMain(),source,.commonModes) }
        NotificationCenter.default.addObserver(self,selector:#selector(schedule),name:.NSProcessInfoPowerStateDidChange,object:nil)
        NSWorkspace.shared.notificationCenter.addObserver(self,selector:#selector(schedule),name:NSWorkspace.didWakeNotification,object:nil)
        let timer = Timer.scheduledTimer(withTimeInterval:600,repeats:true) { _ in
            Task { @MainActor in (NSApp.delegate as? Controller)?.schedule() }
        }
        timer.tolerance = 60
        evaluate()
    }
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions { [.banner] }
    func refreshLogin() {
        let s = SMAppService.mainApp.status
        login = s == .enabled
        if s == .requiresApproval { notice = "Autorisez AutoEco dans Réglages Système › Général › Ouverture." }
    }
    func setLogin(_ on:Bool) {
        notice = ""
        do {
            if on && SMAppService.mainApp.status != .enabled { try SMAppService.mainApp.register() }
            if !on && SMAppService.mainApp.status != .notRegistered { try SMAppService.mainApp.unregister() }
        } catch { notice = "Impossible de modifier l’ouverture de session." ; log.error("\(error.localizedDescription)") }
        refreshLogin()
    }
    func save() {
        prefs.set(limit,forKey:"limit")
        prefs.set(enabled,forKey:"enabled")
        prefs.set(offAC,forKey:"offAC")
        prefs.set(alerts,forKey:"alerts")
        prefs.set(hiddenDock,forKey:"dock")
    }
    func notifySetting(_ on: Bool) {
        alerts = on
        save()
        guard on else { return }
        Task {
            if (try? await UNUserNotificationCenter.current().requestAuthorization(options:[.alert])) != true {
                alerts = false
                notice = "Notifications refusées dans Réglages Système."
                save()
            }
        }
    }
    @objc func schedule() {
        pending?.cancel()
        pending = Task {
            do { try await Task.sleep(for:.milliseconds(350)) } catch { return }
            evaluate()
        }
    }
    @objc func resume() {
        enabled = true
        apply()
    }
    func apply() {
        save()
        failed = false
        problem = ""
        policy.override = false
        evaluate(resume:true)
    }
    func evaluate(resume:Bool=false) {
        guard !busy else { return }
        let old = low
        low = ProcessInfo.processInfo.isLowPowerModeEnabled
        reading = battery()
        let wanted = policy.decide(reading,actual:low,enabled:enabled,limit:limit,offOnAC:offAC,resume:resume,external:old != low)
        updateIndicator()
        if let wanted, !failed { change(wanted) }
    }
    func change(_ on:Bool) {
        guard !busy,let r = reading, battery() == r, ProcessInfo.processInfo.isLowPowerModeEnabled != on else { schedule(); return }
        busy = true
        let p = Process()
        p.executableURL = URL(fileURLWithPath:"/usr/bin/sudo")
        p.arguments = ["-n","/usr/bin/pmset",r.ac ? "-c" : "-b","lowpowermode",on ? "1" : "0"]
        p.standardInput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        p.terminationHandler = { process in
            let ok = process.terminationStatus == 0
            Task { @MainActor in
                if ok { try? await Task.sleep(for:.milliseconds(900)) }
                self.finish(r,on,ok)
            }
        }
        do { try p.run() } catch { finish(r,on,false) }
    }
    func finish(_ r:Reading,_ on:Bool,_ ok:Bool) {
        busy = false
        low = ProcessInfo.processInfo.isLowPowerModeEnabled
        if battery()?.ac == r.ac {
            failed = !ok || low != on
            problem = !ok ? "Commande refusée. Vérifiez l’autorisation de pmset." : failed ? "Le changement n’a pas été confirmé par macOS." : ""
            if failed { log.error("\(self.problem,privacy:.public)") }
            else if alerts {
                let content = UNMutableNotificationContent()
                content.title = "Mode économie d’énergie " + (on ? "activé" : "désactivé")
                content.body = "\(power) · \(label)"
                UNUserNotificationCenter.current().add(UNNotificationRequest(identifier:UUID().uuidString,content:content,trigger:nil))
            }
        }
        evaluate()
    }
    @objc func manual() {
        evaluate()
        guard !busy,reading != nil else { return }
        policy.override = true
        failed = false
        change(!low)
    }
    @objc func toggle() { enabled.toggle(); apply() }
    @objc func show() {
        refreshLogin()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps:true)
        schedule()
    }
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool)->Bool { show(); return true }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication)->Bool { false }
    func menuNeedsUpdate(_ menu:NSMenu) {
        evaluate()
        menu.removeAllItems()
        func item(_ title:String,_ action:Selector? = nil) {
            let i = menu.addItem(withTitle:title,action:action,keyEquivalent:"")
            i.target = self
        }
        item("\(label) · \(power)")
        if !chargeText.isEmpty { item("Charge nette · " + chargeText) }
        item("Économie d’énergie · \(mode)")
        item("Seuil · \(limit) %")
        item("Automatisation · \(status)")
        menu.addItem(.separator())
        item((low ? "Désactiver" : "Activer") + " temporairement l’économie",busy || reading == nil ? nil : #selector(manual))
        item(enabled ? "Suspendre" : "Reprendre",#selector(toggle))
        if enabled && (policy.override || failed) { item("Reprendre maintenant",#selector(resume)) }
        menu.addItem(.separator())
        item("Réglages…",#selector(show))
        item("Quitter AutoEco",#selector(quit))
    }
    @objc func quit() { NSApp.terminate(nil) }
}

struct Panel: View {
    @ObservedObject var c: Controller
    var body: some View {
        VStack(spacing:0) {
            HStack(spacing:18) {
                ZStack(alignment:.leading) {
                    RoundedRectangle(cornerRadius:10).stroke(.secondary,lineWidth:3)
                    Capsule().fill(.secondary).frame(width:5,height:16).offset(x:94)
                    if let n = c.reading?.percent {
                        RoundedRectangle(cornerRadius:6).fill(n < 20 ? Color.orange : Color.green).frame(width:80*CGFloat(n)/100,height:34).padding(5)
                    }
                }.frame(width:90,height:44)
                VStack(alignment:.leading) {
                    Text(c.label).font(.system(size:32,weight:.semibold,design:.rounded))
                    Text(c.power).foregroundStyle(.secondary)
                    if !c.chargeText.isEmpty {
                        Label(c.chargeText,systemImage:"bolt.fill").font(.callout).monospacedDigit()
                            .help("Puissance nette estimée de la batterie · 1 barre sous 20 W, 2 dès 20 W, 3 dès 45 W")
                    }
                }
                Spacer()
                VStack(alignment:.trailing,spacing:6) {
                    Text("Économie d’énergie").foregroundStyle(.secondary)
                    Label(c.mode,systemImage:c.low ? "leaf.fill" : "leaf").font(.headline).foregroundStyle(c.low ? Color.green : Color.primary)
                }
            }.padding(.horizontal,24).padding(.top,18)
            Form {
                Section {
                    Toggle(isOn:Binding(get:{c.enabled},set:{_ in c.toggle()})) {
                        Text("Automatisation").fontWeight(.medium)
                        Text(c.status)
                    }
                    VStack {
                        HStack { Text("Activer en dessous de"); Spacer(); Text("\(c.limit) %").monospacedDigit().bold() }
                        Slider(value:Binding(get:{Double(c.limit)},set:{c.limit=Int($0)}),in:5...95,step:1,onEditingChanged:{ if !$0 { c.apply() } }).accessibilityLabel("Seuil")
                    }
                    Toggle("Désactiver sur secteur",isOn:Binding(get:{c.offAC},set:{c.offAC=$0;c.apply()}))
                    if c.failed || c.policy.override {
                        HStack {
                            Text(c.failed ? c.problem : "Choix manuel jusqu’au prochain changement de niveau ou de source.").foregroundStyle(.secondary)
                            Spacer()
                            Button("Reprendre"){c.resume()}
                        }
                    }
                }
                Section("Général") {
                    Toggle("Lancer à l’ouverture de session",isOn:Binding(get:{c.login},set:c.setLogin))
                    Toggle("Afficher les notifications",isOn:Binding(get:{c.alerts},set:c.notifySetting))
                    Toggle("Masquer l’icône du Dock",isOn:Binding(get:{c.hiddenDock},set:{c.hiddenDock=$0;c.save();NSApp.setActivationPolicy($0 ? .accessory : .regular);c.show()}))
                    if !c.notice.isEmpty { Text(c.notice).foregroundStyle(.orange) }
                }
            }.formStyle(.grouped).toggleStyle(.switch).tint(.green)
            HStack {
                Button("Restaurer les réglages par défaut") {
                    c.limit=30;c.enabled=true;c.offAC=true;c.hiddenDock=false;c.alerts=false
                    NSApp.setActivationPolicy(.regular)
                    c.setLogin(true);c.apply()
                }
                Spacer()
                Button("Quitter"){c.quit()}
                Button("Fermer"){c.window.close()}.keyboardShortcut(.defaultAction)
            }.padding([.horizontal,.bottom],20)
        }.frame(width:500,height:590)
    }
}
@main struct AutoEco {
    @MainActor static func main() {
        let app = NSApplication.shared
        let instances = NSRunningApplication.runningApplications(withBundleIdentifier:"fr.local.AutoEco")
        if let other = instances.first(where:{$0.processIdentifier != getpid()}) {
            other.activate(options:[])
            return
        }
        let controller = Controller()
        app.delegate = controller
        withExtendedLifetime(controller){ app.run() }
    }
}

func chargeWatts() -> Double? {
    let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
    guard service != 0 else { return nil }
    defer { IOObjectRelease(service) }
    func number(_ key: String) -> NSNumber? {
        IORegistryEntryCreateCFProperty(service,key as CFString,kCFAllocatorDefault,0)?.takeRetainedValue() as? NSNumber
    }
    guard number("IsCharging")?.boolValue == true,
          let voltage = number("Voltage"),
          let current = number("InstantAmperage") ?? number("Amperage") else { return nil }
    return Indicator.watts(mV:voltage.intValue,mA:current.int64Value > 0 ? current.intValue : -1)
}

extension Controller {
    func updateIndicator() {
        let charging = reading?.charging == true
        if charging && chargeTimer == nil {
            let timer = Timer.scheduledTimer(withTimeInterval:15,repeats:true) { [weak self] _ in
                Task { @MainActor in self?.evaluate() }
            }
            timer.tolerance = 3
            chargeTimer = timer
        } else if !charging {
            chargeTimer?.invalidate()
            chargeTimer = nil
        }
        let watts = charging ? chargeWatts() : nil
        let formatted = watts.map { $0.formatted(.number.locale(Locale(identifier:"fr_FR")).precision(.fractionLength(1))) + " W" }
        chargeText = charging ? (formatted ?? "Mesure indisponible") : ""
        let indicator = Indicator.select(low:low,charging:charging,watts:watts)
        bar.isVisible = indicator != .hidden
        guard let button = bar.button else { return }
        button.toolTip = ["AutoEco",label,power,chargeText,"Économie : " + mode,status].filter{!$0.isEmpty}.joined(separator:" · ")
        guard indicator != lastIndicator || formatted != lastValue else { return }
        lastIndicator = indicator
        lastValue = formatted
        button.title = formatted.map { " " + $0 } ?? ""
        button.imagePosition = formatted == nil ? .imageOnly : .imageLeading
        button.font = .monospacedDigitSystemFont(ofSize:12,weight:.medium)
        switch indicator {
        case .hidden: button.image = nil
        case .leaf:
            let image = NSImage(size:NSSize(width:19,height:19),flipped:false) { rect in
                NSImage(systemSymbolName:"leaf.fill",accessibilityDescription:nil)?.draw(in:rect)
                NSColor.systemGreen.setFill()
                rect.fill(using:.sourceIn)
                return true
            }
            image.isTemplate = false
            image.accessibilityDescription = "AutoEco · Économie active"
            button.image = image
        case .charging(let level):
            let image = NSImage(size:NSSize(width:level == 0 ? 13 : 25,height:18),flipped:false) { _ in
                NSColor.black.setFill()
                let bolt = NSBezierPath()
                bolt.move(to:NSPoint(x:8,y:17))
                for (x,y) in [(0,7),(5,7),(3,1),(12,11),(7,11)] {
                    bolt.line(to:NSPoint(x:x,y:y))
                }
                bolt.close()
                bolt.fill()
                for i in 0..<level {
                    NSBezierPath(roundedRect:NSRect(x:13+4*i,y:2,width:3,height:5+4*i),xRadius:1,yRadius:1).fill()
                }
                return true
            }
            image.isTemplate = true
            image.accessibilityDescription = "AutoEco · En charge"
            button.image = image
        }
    }
}
