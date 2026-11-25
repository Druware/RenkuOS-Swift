// Calls C++ (exception.cpp) that throws and catches a C++ exception on its own side.
import CxxNative

print("10 / 2: \(checkedDivide(10, 2))")
print("1 / 0: \(checkedDivide(1, 0))")
print("caught: \(String(cString: lastErrorMessage()))")
print("7 / 7: \(checkedDivide(7, 7))")
