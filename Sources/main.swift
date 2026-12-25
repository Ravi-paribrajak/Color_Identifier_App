import AppKit

setvbuf(stdout, nil, _IOLBF, 0)
let args = CommandLine.arguments
if args.contains("--self-test") { exit(SelfTest.run()) }
if args.contains("--help") {
    print("""
    Soak: hold something up to your Mac and get its colour.
      (nothing)          open the app
      --demo             play a session with pretend objects, no sensor needed
      --seconds N        quit after N seconds
      --trace            print every sensor report and decision
      --doctor           what this Mac can and cannot do
      --self-test        run the tests
      --recheck          work out saved colours again with the current maths (add --save to keep the result)
      --render FOLDER    save frames of a pretend session as pictures
    """); exit(0)
}
if args.contains("--recheck") {
    let l = Library(folder: Library.home), c = l.recheck()
    for x in c { print("  \(x.old.color.hex) \(x.old.name)  ->  \(x.new.color.hex) \(x.new.name)") }
    if args.contains("--save") { l.saveRecheck(); print("saved, old list kept in colors-before-recheck.json") } else { print("\(c.count) would change, nothing saved") }
    exit(0)
}
let app = NSApplication.shared
if args.contains("--doctor") { exit(Doctor.run()) }
if let i = args.firstIndex(of: "--icon"), i + 1 < args.count { exit(MainActor.assumeIsolated { Icon.write(args[i + 1]) }) }
if args.contains("--render") { exit(MainActor.assumeIsolated { Offline.run(args) }) }
let delegate = AppDelegate(demo: args.contains("--demo"), limit: args.firstIndex(of: "--seconds").flatMap { $0 + 1 < args.count ? Double(args[$0 + 1]) : nil })
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
