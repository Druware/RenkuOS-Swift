// FoundationXML (libxml2) on RenkuOS: XMLParser with a delegate (elements, attributes,
// characters, a parse error), XMLDocument with XPath queries and XML output. Prints one line per
// check, then PASS and exits 0, or FAIL and 1.
import Foundation
import FoundationXML

var failures = 0
func check(_ name: String, _ ok: Bool, _ detail: @autoclosure () -> String = "") {
	print("\(ok ? "ok  " : "FAIL") \(name)\(ok ? "" : ": \(detail())")")
	if !ok { failures += 1 }
}

let xml = """
<?xml version="1.0" encoding="UTF-8"?>
<packages arch="arm64">
  <package name="libxml2" version="2.15.3"><dep>zlib</dep><dep>libiconv</dep></package>
  <package name="curl" version="8.23.0"><dep>openssl3</dep></package>
</packages>
"""

final class Delegate: NSObject, XMLParserDelegate {
	var started: [String] = []
	var names: [String] = []
	var deps = ""
	var inDep = false
	var ended = 0
	var error: Error?
	func parser(_ parser: XMLParser, didStartElement element: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String] = [:]) {
		started.append(element)
		if let name = attributes["name"] { names.append(name) }
		inDep = element == "dep"
	}
	func parser(_ parser: XMLParser, foundCharacters string: String) { if inDep { deps += string + " " } }
	func parser(_ parser: XMLParser, didEndElement element: String, namespaceURI: String?, qualifiedName: String?) { ended += 1; inDep = false }
	func parser(_ parser: XMLParser, parseErrorOccurred parseError: Error) { error = parseError }
}

let delegate = Delegate()
let parser = XMLParser(data: Data(xml.utf8))
parser.delegate = delegate
check("XMLParser.parse", parser.parse(), "\(String(describing: parser.parserError))")
check("elements", delegate.started == ["packages", "package", "dep", "dep", "package", "dep"], "\(delegate.started)")
check("attributes", delegate.names == ["libxml2", "curl"], "\(delegate.names)")
check("characters", delegate.deps == "zlib libiconv openssl3 ", delegate.deps)
check("end elements", delegate.ended == 6, "\(delegate.ended)")

let bad = Delegate()
let badParser = XMLParser(data: Data("<a><b></a>".utf8))
badParser.delegate = bad
check("malformed XML fails", !badParser.parse() && bad.error != nil)

do {
	let doc = try XMLDocument(xmlString: xml)
	check("root element", doc.rootElement()?.name == "packages")
	check("root attribute", doc.rootElement()?.attribute(forName: "arch")?.stringValue == "arm64")
	let versions = try doc.nodes(forXPath: "//package/@version").compactMap { $0.stringValue }
	check("XPath attributes", versions == ["2.15.3", "8.23.0"], "\(versions)")
	let curlDeps = try doc.nodes(forXPath: "/packages/package[@name='curl']/dep").compactMap { $0.stringValue }
	check("XPath predicate", curlDeps == ["openssl3"], "\(curlDeps)")
	check("XPath descendants", try doc.nodes(forXPath: "//dep").count == 3)
	let el = XMLElement(name: "package", stringValue: nil)
	el.addAttribute(XMLNode.attribute(withName: "name", stringValue: "swift") as! XMLNode)
	doc.rootElement()?.addChild(el)
	check("XPath after insert", try doc.nodes(forXPath: "//package").count == 3)
	check("xmlString", doc.rootElement()?.xmlString.contains("<package name=\"swift\"></package>") == true, doc.rootElement()?.xmlString ?? "nil")
} catch {
	check("XMLDocument", false, "\(error)")
}

print(failures == 0 ? "PASS" : "FAIL (\(failures))")
exit(failures == 0 ? 0 : 1)
