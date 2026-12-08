public protocol PersistableRecord: MutablePersistableRecord {
    func willInsert(_ db: Database) throws

    func didInsert(_ inserted: InsertionSuccess)
}
