












import GRDB
import CoreLocation





var configuration = Configuration()
configuration.prepareDatabase { db in
    db.trace { print("SQL> \($0)") }
}
let dbQueue = try DatabaseQueue(configuration: configuration)




try dbQueue.inDatabase { db in
    try db.execute(sql: """
        CREATE TABLE place (
            id INTEGER PRIMARY KEY,
            title TEXT,
            isFavorite BOOLEAN NOT NULL,
            latitude DOUBLE NOT NULL,
            longitude DOUBLE NOT NULL
        )
        """)
    
    try db.execute(sql: """
        INSERT INTO place (title, isFavorite, latitude, longitude)
        VALUES (?, ?, ?, ?)
        """, arguments: ["Paris", true, 48.85341, 2.3488])
    let parisId = db.lastInsertedRowID
}




try! dbQueue.inDatabase { db in
    let rows = try Row.fetchCursor(db, sql: "SELECT * FROM place")
    while let row = try rows.next() {
        let title: String = row["title"]
        let isFavorite: Bool = row["isFavorite"]
        let coordinate = CLLocationCoordinate2D(
            latitude: row["latitude"],
            longitude: row["longitude"])
        print("Fetched", title, isFavorite, coordinate)
    }
    
    let placeCount = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM place")! 
    let placeTitles = try String.fetchAll(db, sql: "SELECT title FROM place") 
}




struct Place {
    var id: Int64?
    var title: String?
    var isFavorite: Bool
    var coordinate: CLLocationCoordinate2D
}


extension Place : FetchableRecord {
    init(row: Row) {
        id = row[Columns.id]
        title = row[Columns.title]
        isFavorite = row[Columns.isFavorite]
        coordinate = CLLocationCoordinate2DMake(
            row[Columns.latitude],
            row[Columns.longitude])
    }
}


extension Place : TableRecord {
    static let databaseTableName = "place"
    
    enum Columns {
        static let id = Column("id")
        static let title = Column("title")
        static let isFavorite = Column("isFavorite")
        static let latitude = Column("latitude")
        static let longitude = Column("longitude")
    }
}


extension Place : MutablePersistableRecord {
    func encode(to container: inout PersistenceContainer) throws {
        container[Columns.id] = id
        container[Columns.title] = title
        container[Columns.isFavorite] = isFavorite
        container[Columns.latitude] = coordinate.latitude
        container[Columns.longitude] = coordinate.longitude
    }
    
    mutating func didInsert(_ inserted: InsertionSuccess) {
        id = inserted.rowID
    }
}

try dbQueue.inDatabase { db in
    var berlin = Place(
        id: nil,
        title: "Berlin",
        isFavorite: false,
        coordinate: CLLocationCoordinate2DMake(52.52437, 13.41053))
    
    try berlin.insert(db)
    berlin.id 
    
    berlin.isFavorite = true
    try berlin.update(db)
    
    
    let places = try Place.fetchAll(db, sql: "SELECT * FROM place") 
    
    
    
    
    berlin = try Place.filter { $0.title == "Berlin" }.fetchOne(db)! 
    let paris = try Place.fetchOne(db, key: 1)                   
    let favoritePlaces = try Place                               
        .filter { $0.isFavorite == true }
        .order { $0.title }
        .fetchAll(db)
}
