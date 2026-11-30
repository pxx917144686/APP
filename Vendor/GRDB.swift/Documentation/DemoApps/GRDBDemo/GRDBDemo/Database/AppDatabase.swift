import Foundation
import GRDB
import os.log











struct AppDatabase: Sendable {
    
    
    
    private let dbWriter: any DatabaseWriter
    
    
    
    
    
    
    init(_ dbWriter: any GRDB.DatabaseWriter) throws {
        self.dbWriter = dbWriter
        try migrator.migrate(dbWriter)
    }
    
    
    
    
    private var migrator: DatabaseMigrator {
        var migrator = DatabaseMigrator()
        
#if DEBUG
        
        
        migrator.eraseDatabaseOnSchemaChange = true
#endif
        
        migrator.registerMigration("v1") { db in
            
            
            try db.create(table: "player") { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("name", .text).notNull()
                t.column("score", .integer).notNull()
            }
        }
        
        
        
        
        
        
        return migrator
    }
}



extension AppDatabase {
    
    
    
    
    
    
    static func makeConfiguration(_ config: Configuration = Configuration()) -> Configuration {
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        
        return config
    }
}





extension AppDatabase {
    
    
    func savePlayer(_ player: inout Player) throws {
        try dbWriter.write { db in
            try player.save(db)
        }
    }
    
    
    func deletePlayers(ids: [Int64]) throws {
        try dbWriter.write { db in
            _ = try Player.deleteAll(db, keys: ids)
        }
    }
    
    
    func deleteAllPlayers() throws {
        try dbWriter.write { db in
            _ = try Player.deleteAll(db)
        }
    }
    
    
    func refreshPlayers() async throws {
        try await dbWriter.write { db in
            if try Player.all().isEmpty(db) {
                
                try createRandomPlayers(db)
            } else {
                
                if Bool.random() {
                    _ = try Player.makeRandom().inserted(db) 
                }
                
                
                if Bool.random() {
                    try Player.order(sql: "RANDOM()").limit(1).deleteAll(db)
                }
                
                
                for var player in try Player.fetchAll(db) where Bool.random() {
                    try player.updateChanges(db) {
                        $0.score = Player.randomScore()
                    }
                }
            }
        }
    }
    
    
    func createRandomPlayersIfEmpty() throws {
        try dbWriter.write { db in
            if try Player.all().isEmpty(db) {
                try createRandomPlayers(db)
            }
        }
    }
    
    
    private func createRandomPlayers(_ db: Database) throws {
        for _ in 0..<8 {
            _ = try Player.makeRandom().inserted(db) 
        }
    }
}







extension AppDatabase {
    
    var reader: any GRDB.DatabaseReader {
        dbWriter
    }
}
