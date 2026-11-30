

public struct JoinAssociation<Origin, Destination> {
    public var _sqlAssociation: _SQLAssociation
    
    
    init(
        to relation: SQLRelation,
        condition: SQLAssociationCondition)
    {
        _sqlAssociation = _SQLAssociation(
            key: .inflected(relation.source.tableName),
            condition: condition,
            relation: relation,
            cardinality: .toOne)
    }
}

extension JoinAssociation: AssociationToOne {
    public typealias OriginRowDecoder = Origin
    public typealias RowDecoder = Destination
}
