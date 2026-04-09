import Foundation
import FoundationXML

public struct XMLNode: Sendable {
    public let name: String
    public let attributes: [String: String]
    public let text: String
    public let children: [XMLNode]
}

private final class MutableXMLNode {
    let name: String
    let attributes: [String: String]
    var textFragments: [String] = []
    var children: [MutableXMLNode] = []

    init(name: String, attributes: [String: String]) {
        self.name = name
        self.attributes = attributes
    }

    func freeze() -> XMLNode {
        XMLNode(
            name: name,
            attributes: attributes,
            text: textFragments.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines),
            children: children.map { $0.freeze() }
        )
    }
}

private final class XMLTreeParser: NSObject, XMLParserDelegate {
    private var stack: [MutableXMLNode] = []
    private var root: MutableXMLNode?

    func parse(data: Data) throws -> XMLNode {
        let parser = XMLParser(data: data)
        parser.delegate = self

        guard parser.parse() else {
            let reason = parser.parserError?.localizedDescription ?? "unknown XML parser error"
            throw ExitCodeError("Unable to parse XML: \(reason)")
        }

        guard let root else {
            throw ExitCodeError("Unable to parse XML: document was empty.")
        }

        return root.freeze()
    }

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        let node = MutableXMLNode(name: elementName, attributes: attributeDict)
        stack.append(node)
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        stack.last?.textFragments.append(string)
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        guard let node = stack.popLast() else { return }

        if let parent = stack.last {
            parent.children.append(node)
        } else {
            root = node
        }
    }
}

public enum XMLDocumentLoader {
    public static func load(from path: String) throws -> XMLNode {
        let url = URL(fileURLWithPath: path)
        let data = try Data(contentsOf: url)
        return try XMLTreeParser().parse(data: data)
    }
}
