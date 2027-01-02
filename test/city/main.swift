// Run: swiftc $(ls app/Sources/*.swift | grep -v main.swift) test/city/main.swift -o /tmp/t && /tmp/t [folder for pictures]
import AppKit
func check(_ ok: Bool, _ what: String) { if !ok { print("FAIL: \(what)"); exit(1) } }
func wait(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
_ = NSApplication.shared
let place = { (name: String, region: String, country: String, zone: String, lat: Double) in "{\"name\":\"\(name)\",\"admin1\":\"\(region)\",\"country\":\"\(country)\",\"timezone\":\"\(zone)\",\"latitude\":\(lat),\"longitude\":-46.6}" }
let answer = { (r: [String]) in Data("{\"results\":[\(r.joined(separator: ","))]}".utf8) }

check(City.read(nil) == nil && City.read(Data("x".utf8)) == nil && City.read(Data("{\"error\":true}".utf8)) == nil, "no answer")
check(City.read(Data("{}".utf8)) == [], "no city")
let two = City.read(answer([place("San Juan", "A", "Peru", "", 1), place("San Juan", "B", "Peru", "", 2), place("San Juan", "C", "Chile", "", 3)]))!
check(two.map(\.label) == ["San Juan, A, Peru", "San Juan, B, Peru", "San Juan, Chile"], "same names \(two)")
check(City.name(ofZone: "America/Argentina/Buenos_Aires") == "Buenos Aires" && City.name(ofZone: "GMT") == nil && City.name(ofZone: "Etc/UTC") == nil, "zones")
check(City.address("São & Co+1").query(percentEncoded: true)!.hasPrefix("name=S%C3%A3o%20%26%20Co"), "address")

var asked: [String] = [], result: City??
var offline = false
func open() -> CityWindow {
    CityWindow(zone: "America/Sao_Paulo", search: { text, then in
        asked.append(text)
        if offline { then(nil); return }
        then(City.read(text == "zz" ? answer([]) : answer([place("Santos", "SP", "Brazil", "", -24), place("São Paulo", "SP", "Brazil", "America/Sao_Paulo", -23.5)])))
    }, finish: { result = $0 })
}
func picture(_ w: CityWindow, _ name: String) {
    guard CommandLine.arguments.count > 1 else { return }
    let v = w.window.contentView!.superview!, rep = v.bitmapImageRepForCachingDisplay(in: v.bounds)!
    v.cacheDisplay(in: v.bounds, to: rep)
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1] + "/\(name).png"))
}
func type(_ w: CityWindow, _ text: String) { w.field.stringValue = text; w.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification)) }

var w = open()
check(asked == ["Sao Paulo"] && w.field.stringValue == "São Paulo, Brazil" && w.chosen?.lat == -23.5 && w.done.isEnabled, "suggested by the time zone, not just the first")
picture(w, "city-1")
type(w, "S"); wait(0.4); check(asked.count == 1 && !w.done.isEnabled, "one letter is not a search, and nothing is chosen")
type(w, "Sa"); type(w, "San"); wait(0.5)
check(asked == ["Sao Paulo", "San"] && w.list.numberOfRows == 2 && w.list.selectedRow == 0 && w.chosen == nil, "one search after the last key \(asked)")
check(w.window.frame.height > 196, "room for the list"); picture(w, "city-3")
let press = { (s: Selector) in w.control(w.field, textView: NSTextView(), doCommandBy: s) }
let down = #selector(NSResponder.moveDown(_:)), up = #selector(NSResponder.moveUp(_:)), enter = #selector(NSResponder.insertNewline(_:))
check(press(down) && press(down) && w.list.selectedRow == 1 && press(up) && press(up) && w.list.selectedRow == 0, "the arrows stop at the ends")
check(press(enter) && w.chosen?.label == "Santos, Brazil" && w.field.stringValue == "Santos, Brazil" && w.window.frame.height == 196, "picked from the list")
check(!press(enter), "a second Return is for Done")
type(w, "zz"); wait(0.5); check(w.chosen == nil && w.note.stringValue.hasPrefix("No city"), "not found"); picture(w, "city-2")
offline = true; type(w, "Rio"); wait(0.5); check(w.note.stringValue.hasPrefix("No connection"), "offline"); offline = false
type(w, "San"); wait(0.5); _ = press(down); _ = press(enter); w.done.performClick(nil)
check(result??.label == "São Paulo, Brazil", "done")
result = nil; w = open(); w.window.contentView!.subviews.compactMap { $0 as? NSButton }.first { $0.title == "Skip" }!.performClick(nil)
check(result != nil && result! == nil, "skip")
offline = true; w = open(); check(w.field.stringValue == "" && !w.done.isEnabled, "no suggestion offline")

// The corner without a place: the time alone, and no forecast page.
let c = MiniStatusView(press: { _ in })
c.show(page: 0); c.update(["tempC": MonitorField(value: 20)]); let wide = c.fittingSize.width
c.update([:]); check(c.fittingSize.width < wide - 20, "only the time, \(wide) -> \(c.fittingSize.width)")
print("ok")
