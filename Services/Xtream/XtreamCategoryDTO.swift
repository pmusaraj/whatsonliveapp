import Foundation

struct XtreamCategoryDTO: Decodable, Sendable {
    let categoryID: FlexibleString
    let categoryName: String

    enum CodingKeys: String, CodingKey {
        case categoryID = "category_id"
        case categoryName = "category_name"
    }
}
