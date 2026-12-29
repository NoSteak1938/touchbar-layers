// Run: swiftc $(ls app/Sources/*.swift | grep -v main.swift) test/call/main.swift -o /tmp/t && /tmp/t
import Foundation
func check(_ ok: Bool, _ what: String) { if !ok { print("FAIL: \(what)"); exit(1) } }
let since = QuotaLogic.date("2026-12-29T00:49:00.000Z")!
let mark = #"{"type":"system","subtype":"voice_call_talk","timestamp":"2026-12-29T00:49:07.140Z"}"#
check(CallMark.isIn("cut off line}\n" + mark + "\n", since: since), "a call going on")
check(!CallMark.isIn(mark, since: since.addingTimeInterval(60)), "an earlier call does not count")
check(!CallMark.isIn(#"{"type":"user","message":"voice_call_talk","timestamp":"2026-12-29T00:49:07.140Z"}"#, since: since), "a message that only names the mark")
check(!CallMark.isIn("", since: since), "nothing said")
print("ok")
