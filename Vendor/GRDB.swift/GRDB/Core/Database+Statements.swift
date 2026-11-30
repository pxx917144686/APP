
#if GRDBCIPHER 
import SQLCipher
#elseif GRDBFRAMEWORK 
import SQLite3
#elseif GRDBCUSTOMSQLITE 
#elseif SQLCipher
import SQLCipher
#else 
import GRDBSQLite
#endif

import Foundation

extension Database {
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public func makeStatement(sql: String) throws -> Statement {
        try makeStatement(sql: sql, prepFlags: 0)
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public func makeStatement(literal sqlLiteral: SQL) throws -> Statement {
        let (sql, arguments) = try sqlLiteral.build(self)
        let statement = try makeStatement(sql: sql)
        if arguments.isEmpty == false {
            
            try statement.setArguments(arguments)
        }
        return statement
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    func makeStatement(sql: String, prepFlags: CUnsignedInt) throws -> Statement {
        let statements = SQLStatementCursor(database: self, sql: sql, arguments: nil, prepFlags: prepFlags)
        guard let statement = try statements.next() else {
            throw DatabaseError(
                resultCode: .SQLITE_ERROR,
                message: "empty statement",
                sql: sql)
        }
        do {
            guard try statements.next() == nil else {
                throw DatabaseError(
                    resultCode: .SQLITE_MISUSE,
                    message: """
                    Multiple statements found. To execute multiple statements, use \
                    Database.execute(sql:) or Database.allStatements(sql:) instead.
                    """,
                    sql: sql)
            }
        } catch {
            
            
            throw DatabaseError(
                resultCode: .SQLITE_MISUSE,
                message: """
                    Multiple statements found. To execute multiple statements, use \
                    Database.execute(sql:) or Database.allStatements(sql:) instead.
                    """,
                sql: sql)
        }
        return statement
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public func cachedStatement(sql: String) throws -> Statement {
        try publicStatementCache.statement(sql)
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public func cachedStatement(literal sqlLiteral: SQL) throws -> Statement {
        let (sql, arguments) = try sqlLiteral.build(self)
        let statement = try cachedStatement(sql: sql)
        if arguments.isEmpty == false {
            
            try statement.setArguments(arguments)
        }
        return statement
    }
    
    
    func internalCachedStatement(sql: String) throws -> Statement {
        try internalStatementCache.statement(sql)
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public func allStatements(sql: String, arguments: StatementArguments? = nil)
    throws -> SQLStatementCursor
    {
        SQLStatementCursor(database: self, sql: sql, arguments: arguments)
    }

    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public func allStatements(literal sqlLiteral: SQL) throws -> SQLStatementCursor {
        let context = SQLGenerationContext(self)
        let sql = try sqlLiteral.sql(context)
        let arguments = context.arguments.isEmpty
            ? nil               
            : context.arguments 
        return SQLStatementCursor(database: self, sql: sql, arguments: arguments)
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public func execute(sql: String, arguments: StatementArguments = StatementArguments()) throws {
        try execute(literal: SQL(sql: sql, arguments: arguments))
    }
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    
    public func execute(literal sqlLiteral: SQL) throws {
        let statements = try allStatements(literal: sqlLiteral)
        while let statement = try statements.next() {
            try statement.execute()
        }
    }
}


public class SQLStatementCursor {
    private let database: Database
    private let cString: ContiguousArray<CChar>
    private let prepFlags: CUnsignedInt
    private let initialArgumentCount: Int?
    
    
    private var offset: Int 
    private var arguments: StatementArguments? 
    
    init(database: Database, sql: String, arguments: StatementArguments?, prepFlags: CUnsignedInt = 0) {
        self.database = database
        self.cString = sql.utf8CString
        self.prepFlags = prepFlags
        self.initialArgumentCount = arguments?.values.count
        self.offset = 0
        self.arguments = arguments
    }
}



@available(*, unavailable)
extension SQLStatementCursor: Sendable { }

extension SQLStatementCursor: Cursor {
    public func next() throws -> Statement? {
        guard offset < cString.count - 1  else {
            
            try checkArgumentsAreEmpty()
            return nil
        }
        
        return try cString.withUnsafeBufferPointer { buffer in
            let baseAddress = buffer.baseAddress! 
            
            
            var statementEnd: UnsafePointer<CChar>?
            let statement = try Statement(
                database: database,
                statementStart: baseAddress + offset,
                statementEnd: &statementEnd,
                prepFlags: prepFlags)
            
            
            offset = statementEnd! - baseAddress 
            
            guard let statement else {
                
                try checkArgumentsAreEmpty()
                return nil
            }
            
            if arguments != nil {
                
                let bindings = try arguments!.extractBindings(
                    forStatement: statement,
                    allowingRemainingValues: true)
                
                
                statement.setUncheckedArguments(StatementArguments(bindings))
            }
            
            return statement
        }
    }
    
    
    
    private func checkArgumentsAreEmpty() throws {
        if let arguments,
           let initialArgumentCount,
           arguments.values.isEmpty == false
        {
            throw DatabaseError(
                resultCode: .SQLITE_MISUSE,
                message: "wrong number of statement arguments: \(initialArgumentCount)")
        }
    }
}

extension Database {
    
    @usableFromInline
    func statementWillExecute(_ statement: Statement) throws {
        
        
        try checkForAbortedTransaction(sql: statement.sql, arguments: statement.arguments)
        
        
        
        
        
        try checkForSuspensionViolation(from: statement)
        
        
        try registerAccess(to: statement.databaseRegion)
        
        
        observationBroker?.statementWillExecute(statement)
    }
    
    
    
    @usableFromInline
    func statementDidExecute(_ statement: Statement) throws {
        if statement.invalidatesDatabaseSchemaCache {
            clearSchemaCache()
        }
        
        checkForAutocommitTransition()
        
        
        try observationBroker?.statementDidExecute(statement)
    }
    
    
    @usableFromInline
    func statementDidFail(_ statement: Statement, withResultCode resultCode: CInt) throws -> Never {
        
        
        
        
        
        internalStatementCache.remove(statement)
        publicStatementCache.remove(statement)
        
        checkForAutocommitTransition()
        
        
        
        
        let message = lastErrorMessage
        let arguments = statement.arguments
        
        
        
        
        
        
        try observationBroker?.statementDidFail(statement)
        
        switch ResultCode(rawValue: resultCode) {
        case .SQLITE_INTERRUPT, .SQLITE_ABORT:
            
            
            try suspensionMutex.load().checkCancellation()
        default:
            break
        }
        
        
        throw DatabaseError(
            resultCode: resultCode,
            message: message,
            sql: statement.sql,
            arguments: arguments,
            publicStatementArguments: configuration.publicStatementArguments)
    }
    
    
    func statementCompilationDidFail(
        at statementStart: UnsafePointer<CChar>,
        withResultCode resultCode: CInt
    ) throws -> Never {
        switch ResultCode(rawValue: resultCode) {
        case .SQLITE_INTERRUPT, .SQLITE_ABORT:
            
            
            try suspensionMutex.load().checkCancellation()
        default:
            break
        }
        
        
        throw DatabaseError(
            resultCode: resultCode,
            message: lastErrorMessage,
            sql: String(cString: statementStart))
    }
    
    private func checkForAutocommitTransition() {
        if sqlite3_get_autocommit(sqliteConnection) == 0 {
            if autocommitState == .on {
                
                
                
                
                transactionDateResult = Result { try configuration.transactionClock.now(self) }
            }
            autocommitState = .off
        } else {
            if autocommitState == .off {
                
                transactionDateResult = nil
            }
            autocommitState = .on
        }
    }
}


struct StatementCache {
    unowned let db: Database
    private var statements: [String: Statement] = [:]
    
    init(database: Database) {
        self.db = database
    }
    
    mutating func statement(_ sql: String) throws -> Statement {
        if let statement = statements[sql] {
            return statement
        }
        
        
        
        
        
        
        
        let statement = try db.makeStatement(sql: sql, prepFlags: CUnsignedInt(SQLITE_PREPARE_PERSISTENT))
        statements[sql] = statement
        return statement
    }
    
    mutating func clear() {
        statements = [:]
    }
    
    mutating func remove(_ statement: Statement) {
        statements.removeFirst { $0.value === statement }
    }
    
    mutating func removeAll(where shouldBeRemoved: (Statement) -> Bool) {
        statements = statements.filter { (_, statement) in !shouldBeRemoved(statement) }
    }
}
