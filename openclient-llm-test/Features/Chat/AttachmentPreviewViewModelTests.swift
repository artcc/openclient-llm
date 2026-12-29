//
//  AttachmentPreviewViewModelTests.swift
//  openclient-llm-test
//
//  Created by Arturo Carretero Calvo on 29/12/2026.
//  Copyright © 2026 Arturo Carretero Calvo. All rights reserved.
//

import XCTest
@testable import openclient_llm

@MainActor
final class AttachmentPreviewViewModelTests: XCTestCase {
    func test_load_transientPDF_usesInMemoryBytes() async {
        let repository = MockAttachmentRepository()
        repository.loadError = CocoaError(.fileReadNoSuchFile)
        let sut = AttachmentPreviewViewModel(loadAttachmentUseCase: LoadAttachmentUseCase(repository: repository))
        let data = Data("private".utf8)

        await sut.load(.init(
            type: .pdf, fileName: "file.pdf", mimeType: "application/pdf", fileRelativePath: "", transientData: data
        ))

        XCTAssertEqual(sut.state, .loaded(data))
    }

    func test_load_missingAttachmentAfterSuccess_replacesPreviewWithFailure() async {
        let repository = MockAttachmentRepository()
        repository.loadedData = Data([1])
        let sut = AttachmentPreviewViewModel(loadAttachmentUseCase: LoadAttachmentUseCase(repository: repository))
        await sut.load(.init(type: .image, fileName: "a.png", mimeType: "image/png", fileRelativePath: "a.png"))
        XCTAssertEqual(sut.state, .loaded(Data([1])))

        repository.loadError = CocoaError(.fileReadNoSuchFile)
        await sut.load(.init(type: .image, fileName: "b.png", mimeType: "image/png", fileRelativePath: "b.png"))

        XCTAssertEqual(sut.state, .failed)
    }
}
