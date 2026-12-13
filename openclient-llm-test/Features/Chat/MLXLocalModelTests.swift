//
//  MLXLocalModelTests.swift
//  openclient-llm-test
//
//  Created by Arturo Carretero Calvo on 13/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import XCTest
@testable import openclient_llm

@MainActor
final class MLXLocalModelTests: XCTestCase {
    func test_supportsTools_embeddedJSONOrSidecarXML_usesTemplateWithoutModelIdentity() throws {
        XCTAssertTrue(try supportsTools(embedded: json))
        XCTAssertTrue(try supportsTools(embedded: json, parser: "json_tools"))
        XCTAssertTrue(try supportsTools(sidecar: xml))
        XCTAssertTrue(try supportsTools(sidecar: xml, parser: "qwen3_xml"))
    }

    func test_supportsTools_missingOrConflictingTemplateEvidence_disablesTools() throws {
        XCTAssertFalse(try supportsTools(parser: "json"))
        XCTAssertFalse(try supportsTools(embedded: "{{ messages }}"))
        XCTAssertFalse(try supportsTools(embedded: json, sidecar: xml))
        XCTAssertFalse(try supportsTools(embedded: json, sidecar: "{{ messages }}"))
        XCTAssertFalse(try supportsTools(embedded: json, parser: "unknown"))
        XCTAssertFalse(try supportsTools(sidecar: xml, parser: "json"))
        XCTAssertFalse(try supportsTools(embedded: json.replacingOccurrences(of: "</tool_response>", with: "")))
        XCTAssertFalse(try supportsTools(embedded: json.replacingOccurrences(of: "message.tool_calls", with: "")))
    }

    private var json: String {
        template(call: """
        <tool_call>
        {"name":"{{ tool_call.name }}","arguments":{{ tool_call.arguments | tojson }}}
        </tool_call>
        """)
    }

    private var xml: String {
        template(call: """
        <tool_call>
        <function={{ tool_call.name }}>
        {% for key, value in tool_call.arguments|items %}<parameter={{ key }}>{{ value }}</parameter>{% endfor %}
        </function>
        </tool_call>
        """)
    }

    private func template(call: String) -> String {
        """
        {% for tool in tools %}{{ tool | tojson }}{% endfor %}
        {% for message in messages %}
        {% if message.role == "assistant" %}
        {% for tool_call in message.tool_calls %}
        {% set tool_call = tool_call.function %}
        \(call)
        {% endfor %}
        {% elif message.role == "tool" %}<tool_response>{{ message.content }}</tool_response>
        {% else %}{{ message.content }}{% endif %}
        {% endfor %}
        """
    }

    private func supportsTools(embedded: String? = nil, sidecar: String? = nil, parser: String? = nil) throws -> Bool {
        let directory = URL.temporaryDirectory.appending(component: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        var config: [String: String] = [:]
        config["chat_template"] = embedded
        config["tool_parser_type"] = parser
        try JSONEncoder().encode(config).write(to: directory.appending(component: "tokenizer_config.json"))
        try sidecar?.write(to: directory.appending(component: "chat_template.jinja"), atomically: true, encoding: .utf8)
        return MLXLocalModel.supportsTools(in: directory)
    }
}
