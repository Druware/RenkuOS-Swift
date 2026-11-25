import CRing

var ring = cring()
cring_init(&ring)
for value in 1...6 { cring_push(&ring, Int32(value)) }
// 3 + 4 + 5 + 6: the ring keeps the last CRING_CAPACITY values.
let sum = cring_sum(&ring)
print("sum: \(sum), capacity: \(CRING_CAPACITY), pushes: \(cring_pushes_on_this_thread())")
print(sum == 18 && CRING_CAPACITY == 4 && cring_pushes_on_this_thread() == 6 ? "PASS" : "FAIL")
