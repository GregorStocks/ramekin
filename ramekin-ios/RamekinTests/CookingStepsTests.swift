import XCTest
@testable import Ramekin

final class CookingStepsTests: XCTestCase {
    func testSharedSteps() throws {
        struct Vector: Decodable {
            let instructions: String
            let steps: [String]
        }
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "cooking-steps", withExtension: "json"))
        for vector in try JSONDecoder().decode([Vector].self, from: Data(contentsOf: url)) {
            XCTAssertEqual(cookingSteps(vector.instructions), vector.steps)
        }
    }
}
