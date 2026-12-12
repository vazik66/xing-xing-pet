import AppKit
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let arguments = CommandLine.arguments
let testing = arguments.count==4 && arguments[1]=="--check"
do {
    let resources = testing ? URL(fileURLWithPath:arguments[2]) : Bundle.main.resourceURL!
    let renderer = try Renderer(resources)
    if testing {
        try Diagnostics.run(renderer,arguments[3])
    } else {
        let desktop=Desktop(renderer)
        app.delegate=desktop
        withExtendedLifetime(desktop) { app.run() }
    }
} catch {
    fputs("Xing Xing: \(error)\n",stderr)
    if !testing { NSAlert(error:error).runModal() }
    exit(1)
}
