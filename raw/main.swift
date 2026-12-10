import Foundation
// usage: raw <featureIdHex> <fnHex> [paramHex...]   (multiple commands separated by ';' as separate args)
guard let dev = HIDPPDevice.find() else { print("no device"); exit(1) }
try dev.open()
var cmds: [[String]] = [[]]
for a in CommandLine.arguments.dropFirst() { if a == ";" { cmds.append([]) } else { cmds[cmds.count-1].append(a) } }
for c in cmds {
  if c.first == "wait", c.count == 2 { Thread.sleep(forTimeInterval: Double(c[1])!); continue }
  guard c.count >= 2 else { continue }
  let fid = UInt16(c[0], radix: 16)!, fn = UInt8(c[1], radix: 16)!
  let params = c.dropFirst(2).map { UInt8($0, radix: 16)! }
  guard let idx = try dev.featureIndex(fid) else { print("feature \(c[0]) unsupported"); continue }
  do { print("\(c.joined(separator: " ")) -> \(hex(try dev.request(featureIndex: idx, function: fn, params: params)))") }
  catch { print("\(c.joined(separator: " ")) -> ERROR \(error.localizedDescription)") }
}
dev.close()
