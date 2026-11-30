import Testing
import GRDB
@testable import GRDBDemo

struct PlayerListModelTests {
    
    
    @Test(.timeLimit(.minutes(1)))
    @MainActor func observation_grabs_current_database_state() async throws {
        
        let appDatabase = try makeEmptyTestDatabase()
        var player = Player(name: "Arthur", score: 1000)
        try appDatabase.savePlayer(&player)
        let model = PlayerListModel(appDatabase: appDatabase)
        
        
        model.observePlayers()
        
        
        try await pollUntil { model.players.count == 1 }
    }
    
    @Test(.timeLimit(.minutes(1)))
    @MainActor func observation_grabs_database_changes() async throws {
        
        let appDatabase = try makeEmptyTestDatabase()
        var player1 = Player(name: "Arthur", score: 1000)
        try appDatabase.savePlayer(&player1)
        let model = PlayerListModel(appDatabase: appDatabase)
        model.observePlayers()
        try await pollUntil { model.players.count == 1 }
        
        
        var player2 = Player(name: "Barbara", score: 800)
        try appDatabase.savePlayer(&player2)
        
        
        try await pollUntil { model.players.count == 2 }
    }
    
    @Test
    @MainActor func test_deleteAllPlayers_deletes_players_in_the_database() async throws {
        
        let appDatabase = try makeEmptyTestDatabase()
        var player = Player(name: "Arthur", score: 1000)
        try appDatabase.savePlayer(&player)
        let model = PlayerListModel(appDatabase: appDatabase)
        
        
        try model.deleteAllPlayers()
        
        
        let playerCount = try await appDatabase.reader.read { db in
            try Player.fetchCount(db)
        }
        #expect(playerCount == 0)
    }
    
    
    private func makeEmptyTestDatabase() throws -> AppDatabase {
        let dbQueue = try DatabaseQueue(configuration: AppDatabase.makeConfiguration())
        return try AppDatabase(dbQueue)
    }
    
    
    private func pollUntil(condition: @escaping @MainActor () async -> Bool) async throws {
        try await confirmation { confirmation in
            while true {
                if await condition() {
                    confirmation()
                    return
                } else {
                    try await Task.sleep(for: .seconds(0.01))
                }
            }
        }
    }
}
