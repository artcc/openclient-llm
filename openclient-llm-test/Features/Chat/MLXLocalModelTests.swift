//
//  MLXLocalModelTests.swift
//  openclient-llm-test
//
//  Created by Arturo Carretero Calvo on 13/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import MLXLMCommon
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
        XCTAssertFalse(try supportsTools(embedded: json + "<|tool_call_start|><|tool_call_end|>"))
    }

    func test_resolve_jsonSidecar_usesTransformersPrecedenceAndChecksRuntimeAgreement() throws {
        let configured = try XCTUnwrap(resolve(jsonSidecar: ["chat_template": xml]))
        XCTAssertEqual(try configured.runtimeFormat(nil), .xmlFunction)
        XCTAssertEqual(try configured.runtimeFormat(.qwen35), .qwen35)
        XCTAssertThrowsError(try configured.runtimeFormat(.json))
        XCTAssertNil(try resolve(embedded: json, jsonSidecar: ["chat_template": xml]))
        XCTAssertNil(try resolve(embedded: json, jsonSidecar: ["other": xml]))
        XCTAssertNil(try resolve(embedded: json, jsonSidecar: ["chat_template": "{{ messages }}"]))
        XCTAssertEqual(try resolve(sidecar: json, jsonSidecar: ["chat_template": xml])?.format, .json)
    }

    func test_supportsTools_withoutTokenizerConfig_requiresCompatibleSidecar() throws {
        let directory = URL.temporaryDirectory.appending(component: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        XCTAssertFalse(MLXLocalModel.supportsTools(in: directory))
        let sidecar = directory.appending(component: "chat_template.json")
        try JSONEncoder().encode(["chat_template": json]).write(to: sidecar)
        XCTAssertTrue(MLXLocalModel.supportsTools(in: directory))
        try xml.write(to: directory.appending(component: "chat_template.jinja"), atomically: true, encoding: .utf8)
        XCTAssertEqual(MLXToolTemplate.resolve(in: directory)?.format, .xmlFunction)
    }

    func test_resolve_namedTemplates_selectsToolUseOrDefaultAndRejectsDuplicateNames() throws {
        let standard = ["name": "default", "template": json]
        let tools = ["name": "tool_use", "template": xml]
        let plain = ["name": "tool_use", "template": "{{ messages }}"]
        XCTAssertEqual(try resolve(named: [standard, tools])?.format, .xmlFunction)
        XCTAssertEqual(try resolve(named: [standard])?.format, .json)
        XCTAssertNil(try resolve(named: [standard, plain]))
        XCTAssertNil(try resolve(named: [standard, tools, plain]))
        XCTAssertNil(try resolve(named: [tools]))
        XCTAssertNil(try resolve(named: [standard, tools], parser: "json"))
    }

    func test_resolve_framedDialects_requireMatchingDefinitionsCallsAndResults() throws {
        let examples: [(ToolCallFormat, String)] = [
            (.glm4, "<tool_call><arg_key></arg_key><arg_value></arg_value></tool_call>"),
            (.miniCPM5, #"<function name="lookup"><param name="city"></param></function>"#),
            (.gemma, "<start_function_declaration><end_function_declaration><start_function_call>call:"
                + "<escape><end_function_call><start_function_response><end_function_response>"),
            (.gemma4, #"<|tool><tool|><|tool_call>call:<|"|><tool_call|><|tool_response><tool_response|>"#),
            (.lfm2, "<|tool_list_start|><|tool_list_end|><|tool_call_start|><|tool_call_end|>"
                + "<|tool_response_start|><|tool_response_end|>"),
            (.lfm2, #"{{ "<|im_start|>" + message.role }}<|tool_call_start|><|tool_call_end|><|im_end|>"#),
            (.kimiK2, "<|tool_calls_section_begin|><|tool_call_begin|>{{ tool_call.id }}<|tool_call_argument_begin|>"
                + "<|tool_call_end|><|tool_calls_section_end|>{{ message.tool_call_id }}"),
            (.mistral, "[AVAILABLE_TOOLS][/AVAILABLE_TOOLS][TOOL_CALLS][ARGS][TOOL_RESULTS][/TOOL_RESULTS]")
        ]
        for (format, syntax) in examples {
            let source = template(call: syntax + "{{ tool_call['name'] }}{{ tool_call['arguments'] }}")
            let selected = try XCTUnwrap(resolve(embedded: source), format.rawValue)
            XCTAssertEqual(try selected.runtimeFormat(format), format)
            if format == .lfm2, !syntax.contains("<|tool_list_start|>") {
                XCTAssertEqual(try selected.runtimeFormat(nil), .lfm2)
            }
            XCTAssertThrowsError(try selected.runtimeFormat(.json))
            XCTAssertNil(try resolve(embedded: source.replacingOccurrences(of: "message.tool_calls", with: "")))
        }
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
        try resolve(embedded: embedded, sidecar: sidecar, parser: parser) != nil
    }

    private func resolve(
        embedded: String? = nil, named: [[String: String]]? = nil,
        sidecar: String? = nil, jsonSidecar: [String: String]? = nil, parser: String? = nil
    ) throws -> MLXToolTemplate? {
        let directory = URL.temporaryDirectory.appending(component: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        var config: [String: Any] = [:]
        config["chat_template"] = embedded
        if let named { config["chat_template"] = named }
        config["tool_parser_type"] = parser
        let data = try JSONSerialization.data(withJSONObject: config)
        try data.write(to: directory.appending(component: "tokenizer_config.json"))
        try sidecar?.write(to: directory.appending(component: "chat_template.jinja"), atomically: true, encoding: .utf8)
        if let jsonSidecar {
            try JSONEncoder().encode(jsonSidecar).write(to: directory.appending(component: "chat_template.json"))
        }
        return MLXToolTemplate.resolve(in: directory)
    }
}
