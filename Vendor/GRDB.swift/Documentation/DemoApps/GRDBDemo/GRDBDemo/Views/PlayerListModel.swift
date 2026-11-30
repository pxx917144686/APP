import Foundation
import Observation
import GRDB







@Observable @MainActor final class PlayerListModel {
    
    enum Ordering {
        case byName
        case byScore
    }
    
    
    var ordering = Ordering.byScore {
        didSet { observePlayers() }
    }
    
    
    
    
    var players: [Player] = []
    
    private let appDatabase: AppDatabase
    @ObservationIgnored private var cancellable: AnyDatabaseCancellable?
    
    
    
    
    init(appDatabase: AppDatabase) {
        self.appDatabase = appDatabase
    }
    
    
    func observePlayers() {
        
        let observation = ValueObservation.tracking { [ordering] db in
            switch ordering {
            case .byName:
                try Player
                    .order { $0.name.collating(.localizedCaseInsensitiveCompare) }
                    .fetchAll(db)
            case .byScore:
                try Player
                    .order { [
                        $0.score.desc,
                        $0.name.collating(.localizedCaseInsensitiveCompare),
                    ] }
                    .fetchAll(db)
            }
        }
        
        
        
        cancellable = observation.start(in: appDatabase.reader, scheduling: .immediate) { error in
            
        } onChange: { [unowned self] players in
            self.players = players
        }
    }
    
    
    
    
    func deletePlayers(at offsets: IndexSet) throws {
        let playerIds = offsets.compactMap { players[$0].id }
        try appDatabase.deletePlayers(ids: playerIds)
    }
    
    
    func deleteAllPlayers() throws {
        try appDatabase.deleteAllPlayers()
    }
    
    
    func refreshPlayers() async throws  {
        try await appDatabase.refreshPlayers()
    }
    
    
    func refreshPlayersManyTimes() async throws {
        try await withThrowingTaskGroup(of: Void.self) { group in
            for _ in 0..<50 {
                group.addTask {
                    try await AppDatabase.shared.refreshPlayers()
                }
            }
            for try await _ in group { }
        }
    }
}
