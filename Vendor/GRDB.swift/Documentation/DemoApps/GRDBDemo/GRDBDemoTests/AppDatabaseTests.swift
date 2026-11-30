import Testing
import GRDB
@testable import GRDBDemo

struct AppDatabaseTests {
    @Test func insert() throws {
        
        let appDatabase = try makeEmptyTestDatabase()
        
        
        var insertedPlayer = Player(name: "Arthur", score: 1000)
        try appDatabase.savePlayer(&insertedPlayer)
        
        
        #expect(insertedPlayer.id != nil)
        
        
        let fetchedPlayer = try appDatabase.reader.read(Player.fetchOne)
        #expect(fetchedPlayer == insertedPlayer)
    }
    
    @Test func update() throws {
        
        let appDatabase = try makeEmptyTestDatabase()
        var insertedPlayer = Player(name: "Arthur", score: 1000)
        try appDatabase.savePlayer(&insertedPlayer)
        
        
        var updatedPlayer = insertedPlayer
        updatedPlayer.name = "Barbara"
        updatedPlayer.score = 0
        try appDatabase.savePlayer(&updatedPlayer)
        
        
        let fetchedPlayer = try appDatabase.reader.read(Player.fetchOne)
        #expect(fetchedPlayer == updatedPlayer)
    }
    
    @Test func deleteAll() throws {
        
        let appDatabase = try makeEmptyTestDatabase()
        var player = Player(name: "Arthur", score: 1000)
        try appDatabase.savePlayer(&player)
        
        
        try appDatabase.deleteAllPlayers()
        
        
        let count = try appDatabase.reader.read(Player.fetchCount(_:))
        #expect(count == 0)
    }
    
    
    private func makeEmptyTestDatabase() throws -> AppDatabase {
        let dbQueue = try DatabaseQueue(configuration: AppDatabase.makeConfiguration())
        return try AppDatabase(dbQueue)
    }
}
