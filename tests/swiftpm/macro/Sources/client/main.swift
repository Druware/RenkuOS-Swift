import Stringify

let (value, text) = #stringify(6 * 7)
print("\(text) = \(value)")
print(value == 42 && text == "6 * 7" ? "PASS" : "FAIL")
