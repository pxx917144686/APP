import GRDB

private struct Player: TableRecord { }

private func fetchCount(_ writer: any DatabaseWriter) async throws -> Int {
    
    
    try await writer.read(Player.fetchCount)
}
