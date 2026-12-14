import AppIntents

// The entity the generated share_shopping_list intent takes (`OuroActions.swift`, core's shopping fixture). The
// generator names an entity and leaves it to the app, so the gallery defines it as core's apple/actions-check does.

public struct HouseholdMemberEntity: AppEntity {
    public static let typeDisplayRepresentation: TypeDisplayRepresentation = "Household member"
    public static let defaultQuery = HouseholdMemberQuery()
    public let id: String
    public init(id: String) { self.id = id }
    public var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(id)") }
}

public struct HouseholdMemberQuery: EntityQuery {
    public init() {}
    public func entities(for identifiers: [String]) async throws -> [HouseholdMemberEntity] { identifiers.map(HouseholdMemberEntity.init(id:)) }
}
