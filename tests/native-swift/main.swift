// Uses the Greeter module from libGreeter.so (built from greeter/ by cases.sh f).
import Greeter
import Glibc

let text = Greeter(Planet.allCases).greeting()
print(text)
guard text == "Hello, Mercury, Venus and Earth!" else { print("FAIL"); exit(1) }
print("PASS")
