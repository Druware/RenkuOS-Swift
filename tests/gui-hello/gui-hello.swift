import Hello

let app = HelloApp.create("application/x-vnd.renkuos-swift-gui-hello")!
let window = HelloWindow.create("Hello from Swift")!
window.addLabel("Hello, World!")
window.show()
app.run()
