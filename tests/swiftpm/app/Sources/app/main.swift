import Greeter

let text = Greeter(["Mercury", "Venus", "Earth"]).greeting()
print(text)
print(text == "Hello, Mercury, Venus and Earth!" ? "PASS" : "FAIL")
