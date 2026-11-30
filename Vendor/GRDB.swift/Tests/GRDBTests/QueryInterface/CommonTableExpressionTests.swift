import XCTest
import GRDB

class CommonTableExpressionTests: GRDBTestCase {
    func testInitializers() {
        
        func acceptRowCTE(_ cte: CommonTableExpression<Row>) { }
        do {
            let cte = CommonTableExpression(named: "foo", sql: "")
            acceptRowCTE(cte)
        }
        do {
            let cte = CommonTableExpression(named: "foo", literal: "")
            acceptRowCTE(cte)
        }
        do {
            let cte = CommonTableExpression(named: "foo", request: SQLRequest<Void>(""))
            acceptRowCTE(cte)
        }
        
        
        struct S { }
        _ = CommonTableExpression<S>(named: "foo", sql: "")
        _ = CommonTableExpression<S>(named: "foo", literal: "")
        _ = CommonTableExpression<S>(named: "foo", request: SQLRequest<Void>(""))
    }
    
    func testQuery() throws {
        struct T: TableRecord {
            enum Columns {
                static let id = Column("id")
            }
        }
        
        try makeDatabaseQueue().write { db in
            try db.create(table: "t") { t in
                t.autoIncrementedPrimaryKey("id")
            }
            
            
            do {
                let cte = CommonTableExpression(
                    named: "cte",
                    sql: "SELECT ?",
                    arguments: ["O'Brien"])
                let request = T.all()
                    .with(cte)
                try assertEqualSQL(db, request, """
                    WITH "cte" AS (SELECT 'O''Brien') \
                    SELECT * FROM "t"
                    """)
            }
            
            
            do {
                let cte = CommonTableExpression(
                    named: "cte",
                    literal: "SELECT \("O'Brien")")
                let request = T.all()
                    .with(cte)
                try assertEqualSQL(db, request, """
                    WITH "cte" AS (SELECT 'O''Brien') \
                    SELECT * FROM "t"
                    """)
            }
            
            
            do {
                let cteRequest = T.all()
                let cte = CommonTableExpression(named: "cte", request: cteRequest)
                let request = T.all()
                    .with(cte)
                try assertEqualSQL(db, request, """
                    WITH "cte" AS (SELECT * FROM "t") \
                    SELECT * FROM "t"
                    """)
            }
            
            
            do {
                let cteRequest: SQLRequest<Int> = "SELECT \("O'Brien")"
                let cte = CommonTableExpression(named: "cte", request: cteRequest)
                let request = T.all()
                    .with(cte)
                try assertEqualSQL(db, request, """
                    WITH "cte" AS (SELECT 'O''Brien') \
                    SELECT * FROM "t"
                    """)
            }
            
            
            do {
                let cte = CommonTableExpression(named: "cte", request: T.all())
                let request = T.all()
                    .with(cte)
                    .including(optional: T.association(to: cte, on: { (left, right) in left["id"] > right["id"] }))
                try assertEqualSQL(db, request, """
                    WITH "cte" AS (SELECT * FROM "t") \
                    SELECT "t".*, "cte".* \
                    FROM "t" \
                    LEFT JOIN "cte" ON "t"."id" > "cte"."id"
                    """)
            }
            do {
                let cte = CommonTableExpression<T>(named: "cte", request: T.all())
                let request = T.all()
                    .with(cte)
                    .including(optional: T.association(to: cte, on: { $0.id > $1.id }))
                try assertEqualSQL(db, request, """
                    WITH "cte" AS (SELECT * FROM "t") \
                    SELECT "t".*, "cte".* \
                    FROM "t" \
                    LEFT JOIN "cte" ON "t"."id" > "cte"."id"
                    """)
            }
            
            
            do {
                let cte = CommonTableExpression(
                    named: "cte",
                    literal: "SELECT 1 as id")
                let request = T.all()
                    .with(cte)
                    .including(required: T.association(to: cte, on: { (left, right) in left["id"] == right["id"] }))
                try assertEqualSQL(db, request, """
                    WITH "cte" AS (SELECT 1 as id) \
                    SELECT "t".*, "cte".* \
                    FROM "t" \
                    JOIN "cte" ON "t"."id" = "cte"."id"
                    """)
            }
            do {
                let cte = CommonTableExpression(
                    named: "cte",
                    literal: "SELECT 1 as id")
                let request = T.all()
                    .with(cte)
                    .including(required: T.association(to: cte, on: { $0.id == $1["id"] }))
                try assertEqualSQL(db, request, """
                    WITH "cte" AS (SELECT 1 as id) \
                    SELECT "t".*, "cte".* \
                    FROM "t" \
                    JOIN "cte" ON "t"."id" = "cte"."id"
                    """)
            }
            
            
            do {
                let cte = CommonTableExpression(
                    named: "cte",
                    literal: "SELECT 1 AS a")
                let request = T.all()
                    .with(cte)
                    .including(required: T.association(to: cte).filter(Column("a") != nil))
                try assertEqualSQL(db, request, """
                    WITH "cte" AS (SELECT 1 AS a) \
                    SELECT "t".*, "cte".* \
                    FROM "t" \
                    JOIN "cte" ON "cte"."a" IS NOT NULL
                    """)
            }
            
            
            do {
                let cte = CommonTableExpression(
                    named: "cte",
                    columns: [],
                    literal: "SELECT 1 AS id")
                let request = T.all()
                    .with(cte)
                    .including(required: T.association(to: cte, on: { (left, right) in left["id"] == right["id"] }))
                try assertEqualSQL(db, request, """
                    WITH "cte" AS (SELECT 1 AS id) \
                    SELECT "t".*, "cte".* \
                    FROM "t" \
                    JOIN "cte" ON "t"."id" = "cte"."id"
                    """)
            }
            do {
                let cte = CommonTableExpression(
                    named: "cte",
                    columns: [],
                    literal: "SELECT 1 AS id")
                let request = T.all()
                    .with(cte)
                    .including(required: T.association(to: cte, on: { $0.id == $1["id"] }))
                try assertEqualSQL(db, request, """
                    WITH "cte" AS (SELECT 1 AS id) \
                    SELECT "t".*, "cte".* \
                    FROM "t" \
                    JOIN "cte" ON "t"."id" = "cte"."id"
                    """)
            }
            
            
            do {
                let cte = CommonTableExpression(
                    named: "cte",
                    columns: ["id", "a"],
                    literal: "SELECT 1, 2")
                let request = T.all()
                    .with(cte)
                    .including(required: T.association(to: cte, on: { (left, right) in left["id"] == right["id"] }))
                try assertEqualSQL(db, request, """
                    WITH "cte"("id", "a") AS (SELECT 1, 2) \
                    SELECT "t".*, "cte".* \
                    FROM "t" \
                    JOIN "cte" ON "t"."id" = "cte"."id"
                    """)
            }
            do {
                let cte = CommonTableExpression(
                    named: "cte",
                    columns: ["id", "a"],
                    literal: "SELECT 1, 2")
                let request = T.all()
                    .with(cte)
                    .including(required: T.association(to: cte, on: { $0.id == $1["id"] }))
                try assertEqualSQL(db, request, """
                    WITH "cte"("id", "a") AS (SELECT 1, 2) \
                    SELECT "t".*, "cte".* \
                    FROM "t" \
                    JOIN "cte" ON "t"."id" = "cte"."id"
                    """)
            }
            
            
            do {
                let cte = CommonTableExpression(
                    named: "cte",
                    literal: "SELECT \("O'Brien")")
                let request = T.all()
                    .with(cte)
                    .including(required: T.association(to: cte))
                try assertEqualSQL(db, request, """
                    WITH "cte" AS (SELECT 'O''Brien') \
                    SELECT "t".*, "cte".* \
                    FROM "t" \
                    JOIN "cte"
                    """)
            }
            
            
            do {
                let cte = CommonTableExpression(named: "cte", request: T.all())
                let request = T.all()
                    .with(cte)
                    .joining(required: T.association(to: cte, on: { (left, right) in left["id"] > right["id"] }))
                try assertEqualSQL(db, request, """
                    WITH "cte" AS (SELECT * FROM "t") \
                    SELECT "t".* \
                    FROM "t" \
                    JOIN "cte" ON "t"."id" > "cte"."id"
                    """)
            }
            do {
                let cte = CommonTableExpression<T>(named: "cte", request: T.all())
                let request = T.all()
                    .with(cte)
                    .joining(required: T.association(to: cte, on: { $0.id > $1.id }))
                try assertEqualSQL(db, request, """
                    WITH "cte" AS (SELECT * FROM "t") \
                    SELECT "t".* \
                    FROM "t" \
                    JOIN "cte" ON "t"."id" > "cte"."id"
                    """)
            }
            
            
            do {
                let cte = CommonTableExpression(named: "cte", request: T.all())
                let request = T.all()
                    .with(cte)
                    .including(required: T.association(to: cte).filter(Column("id") > 0))
                try assertEqualSQL(db, request, """
                    WITH "cte" AS (SELECT * FROM "t") \
                    SELECT "t".*, "cte".* \
                    FROM "t" \
                    JOIN "cte" ON "cte"."id" > 0
                    """)
            }
            
            
            do {
                let cte = CommonTableExpression(named: "cte", request: T.all())
                let request = T.all()
                    .with(cte)
                    .including(required: T.association(to: cte).order(Column("id")))
                try assertEqualSQL(db, request, """
                    WITH "cte" AS (SELECT * FROM "t") \
                    SELECT "t".*, "cte".* \
                    FROM "t" \
                    JOIN "cte" \
                    ORDER BY "cte"."id"
                    """)
            }
            
            
            do {
                let cte = CommonTableExpression(named: "cte", request: T.all())
                let alias = TableAlias()
                let request = T.all()
                    .with(cte)
                    .including(required: T.association(to: cte).aliased(alias))
                    .filter(alias[Column("id")] > 0)
                try assertEqualSQL(db, request, """
                    WITH "cte" AS (SELECT * FROM "t") \
                    SELECT "t".*, "cte".* \
                    FROM "t" \
                    JOIN "cte" \
                    WHERE "cte"."id" > 0
                    """)
            }
            
            
            do {
                let cte = CommonTableExpression(named: "cte", request: T.all())
                let request = T.all()
                    .with(cte)
                    .including(required: T.association(to: cte, on: { (left, right) in left["id"] > right["id"] }))
                    .including(required: T.association(to: cte, on: { (left, right) in left["id"] > right["id"] }))
                try assertEqualSQL(db, request, """
                    WITH "cte" AS (SELECT * FROM "t") \
                    SELECT "t".*, "cte".* \
                    FROM "t" \
                    JOIN "cte" ON "t"."id" > "cte"."id"
                    """)
            }
            do {
                let cte = CommonTableExpression<T>(named: "cte", request: T.all())
                let request = T.all()
                    .with(cte)
                    .including(required: T.association(to: cte, on: { $0.id > $1.id }))
                    .including(required: T.association(to: cte, on: { $0.id > $1.id }))
                try assertEqualSQL(db, request, """
                    WITH "cte" AS (SELECT * FROM "t") \
                    SELECT "t".*, "cte".* \
                    FROM "t" \
                    JOIN "cte" ON "t"."id" > "cte"."id"
                    """)
            }
            
            
            do {
                let cte = CommonTableExpression(named: "cte", request: T.all())
                let request = T.all()
                    .with(cte)
                    .including(required: T.association(to: cte, on: { (left, right) in left["id"] > right["id"] }))
                    .including(required: T.association(to: cte, on: { (left, right) in left["id"] + right["id"] == 1 }))
                try assertEqualSQL(db, request, """
                    WITH "cte" AS (SELECT * FROM "t") \
                    SELECT "t".*, "cte".* \
                    FROM "t" \
                    JOIN "cte" ON ("t"."id" + "cte"."id") = 1
                    """)
            }
            do {
                let cte = CommonTableExpression<T>(named: "cte", request: T.all())
                let request = T.all()
                    .with(cte)
                    .including(required: T.association(to: cte, on: { $0.id > $1.id }))
                    .including(required: T.association(to: cte, on: { $0.id + $1.id == 1 }))
                try assertEqualSQL(db, request, """
                    WITH "cte" AS (SELECT * FROM "t") \
                    SELECT "t".*, "cte".* \
                    FROM "t" \
                    JOIN "cte" ON ("t"."id" + "cte"."id") = 1
                    """)
            }
            
            
            do {
                let cte = CommonTableExpression(named: "cte", request: T.all())
                let request = T.all()
                    .with(cte)
                    .including(required: T.association(to: cte, on: { (left, right) in left["id"] > right["id"] }).forKey("a"))
                    .including(required: T.association(to: cte, on: { (left, right) in left["id"] < right["id"] }).forKey("b"))
                try assertEqualSQL(db, request, """
                    WITH "cte" AS (SELECT * FROM "t") \
                    SELECT "t".*, "cte1".*, "cte2".* \
                    FROM "t" \
                    JOIN "cte" "cte1" ON "t"."id" > "cte1"."id" \
                    JOIN "cte" "cte2" ON "t"."id" < "cte2"."id"
                    """)
            }
            do {
                let cte = CommonTableExpression<T>(named: "cte", request: T.all())
                let request = T.all()
                    .with(cte)
                    .including(required: T.association(to: cte, on: { $0.id > $1.id }).forKey("a"))
                    .including(required: T.association(to: cte, on: { $0.id < $1.id }).forKey("b"))
                try assertEqualSQL(db, request, """
                    WITH "cte" AS (SELECT * FROM "t") \
                    SELECT "t".*, "cte1".*, "cte2".* \
                    FROM "t" \
                    JOIN "cte" "cte1" ON "t"."id" > "cte1"."id" \
                    JOIN "cte" "cte2" ON "t"."id" < "cte2"."id"
                    """)
            }
            
            
            do {
                enum CTE1 { }
                enum CTE2 { }
                let cte1 = CommonTableExpression<CTE1>(named: "cte1", request: T.all())
                let cte2 = CommonTableExpression<CTE2>(
                    named: "cte2",
                    literal: "SELECT \("O'Brien")")
                let assoc1 = T.association(to: cte1)
                let assoc2 = cte1.association(to: cte2)
                for assoc3 in [
                    cte2.association(to: T.self),
                    cte2.association(to: Table("t")),
                ] {
                    let request = T.all()
                        .with(cte1)
                        .with(cte2)
                        .including(required: assoc1.including(required: assoc2.including(required: assoc3)))
                    try assertEqualSQL(db, request, """
                        WITH \
                        "cte1" AS (SELECT * FROM "t"), \
                        "cte2" AS (SELECT 'O''Brien') \
                        SELECT "t1".*, "cte1".*, "cte2".*, "t2".* \
                        FROM "t" "t1" \
                        JOIN "cte1" \
                        JOIN "cte2" \
                        JOIN "t" "t2"
                        """)
                }
            }
            
            
            do {
                let cte = CommonTableExpression(named: "cte", request: T.all())
                let request = T.all()
                    .with(cte)
                    .annotated(with: cte.all())
                try assertEqualSQL(db, request, """
                    WITH "cte" AS (SELECT * FROM "t") \
                    SELECT *, (SELECT * FROM "cte") FROM "t"
                    """)
            }
            
            
            do {
                let cte = CommonTableExpression(named: "cte", request: T.all())
                let request = T.all()
                    .with(cte)
                    .filter(cte.contains(Column("id")))
                try assertEqualSQL(db, request, """
                    WITH "cte" AS (SELECT * FROM "t") \
                    SELECT * \
                    FROM "t" \
                    WHERE "id" IN "cte"
                    """)
            }
            
            
            do {
                let cte = CommonTableExpression(named: "cte", request: T.all())
                let request = T.all()
                    .with(cte)
                    .annotated(with: cte.all().filter(Column("id") > 1))
                try assertEqualSQL(db, request, """
                    WITH "cte" AS (SELECT * FROM "t") \
                    SELECT *, (SELECT * FROM "cte" WHERE "id" > 1) \
                    FROM "t"
                    """)
            }
            
            
            do {
                let cte = CommonTableExpression(named: "cte", request: T.all())
                let request = cte.all().with(cte)
                try assertEqualSQL(db, request, """
                    WITH "cte" AS (SELECT * FROM "t") \
                    SELECT * FROM "cte"
                    """)
            }
        }
    }
    
    func testFetchFromCTE() throws {
        try makeDatabaseQueue().read { db in
            do {
                
                let answer = CommonTableExpression(
                    named: "answer",
                    sql: "SELECT 42 AS value")
                let row = try answer.all().with(answer).fetchOne(db)
                XCTAssertEqual(row, ["value": 42])
            }
            do {
                struct Answer: Decodable, FetchableRecord, Equatable {
                    var value: Int
                }
                let cte = CommonTableExpression<Answer>(
                    named: "answer",
                    sql: "SELECT 42 AS value")
                let answer = try cte.all().with(cte).fetchOne(db)
                XCTAssertEqual(answer, Answer(value: 42))
            }
        }
    }
    
    func testCTEAsSubquery() throws {
        try makeDatabaseQueue().write { db in
            struct Player: Decodable, FetchableRecord, TableRecord {
                var id: Int64
                var score: Int
            }
            try db.create(table: "player") { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("score", .integer)
            }
            let answer = CommonTableExpression(
                named: "answer",
                sql: "SELECT 42 AS value")
            let request = Player
                .filter(Column("score") == answer.all())
                .with(answer)
            try assertEqualSQL(db, request, """
                WITH "answer" AS (SELECT 42 AS value) \
                SELECT * \
                FROM "player" \
                WHERE "score" = (SELECT * FROM "answer")
                """)
        }
    }
    
    func testChatWithLatestMessage() throws {
        struct Chat: Codable, FetchableRecord, PersistableRecord, Equatable {
            var id: Int64
        }
        struct Post: Codable, FetchableRecord, PersistableRecord, Equatable {
            var id: Int64
            var chatID: Int64
            var date: Int 
        }
        struct ChatInfo: Decodable, FetchableRecord, Equatable {
            var chat: Chat
            var latestPost: Post?
        }
        try makeDatabaseQueue().write { db in
            try db.create(table: "chat") { t in
                t.autoIncrementedPrimaryKey("id")
            }
            try db.create(table: "post") { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("chatID", .integer).notNull().references("chat")
                t.column("date", .datetime).notNull()
            }
            
            try Chat(id: 1).insert(db)
            try Post(id: 1, chatID: 1, date: 1).insert(db)
            try Post(id: 2, chatID: 1, date: 2).insert(db)
            try Post(id: 3, chatID: 1, date: 3).insert(db)

            try Chat(id: 2).insert(db)
            try Post(id: 4, chatID: 2, date: 3).insert(db)
            try Post(id: 5, chatID: 2, date: 2).insert(db)
            try Post(id: 6, chatID: 2, date: 1).insert(db)
            
            try Chat(id: 3).insert(db)
            
            
            
            
            
            let latestPostRequest = Post
                .annotated(with: max(Column("date")))
                .group(Column("chatID"))
            
            let latestPostCTE = CommonTableExpression(
                named: "latestPost",
                request: latestPostRequest)
            
            let latestPost = Chat.association(to: latestPostCTE, on: { chat, latestPost in
                chat[Column("id")] == latestPost[Column("chatID")]
            })
            
            let request = Chat
                .with(latestPostCTE)
                .including(optional: latestPost)
                .orderByPrimaryKey()
                .asRequest(of: ChatInfo.self)
            
            try assertEqualSQL(db, request, """
                WITH "latestPost" AS (SELECT *, MAX("date") FROM "post" GROUP BY "chatID") \
                SELECT "chat".*, "latestPost".* \
                FROM "chat" \
                LEFT JOIN "latestPost" ON "chat"."id" = "latestPost"."chatID" \
                ORDER BY "chat"."id"
                """)
            
            let chatInfos = try request.fetchAll(db)
            XCTAssertEqual(chatInfos, [
                ChatInfo(chat: Chat(id: 1), latestPost: Post(id: 3, chatID: 1, date: 3)),
                ChatInfo(chat: Chat(id: 2), latestPost: Post(id: 4, chatID: 2, date: 3)),
                ChatInfo(chat: Chat(id: 3), latestPost: nil),
            ])
        }
    }
    
    func testRecursiveCounter() throws {
        try makeDatabaseQueue().read { db in
            func counterRequest(range: ClosedRange<Int>) -> QueryInterfaceRequest<Int> {
                let counter = CommonTableExpression<Int>(
                    recursive: true,
                    named: "counter",
                    columns: ["x"],
                    literal: """
                        VALUES(\(range.lowerBound)) \
                        UNION ALL \
                        SELECT x+1 FROM counter WHERE x < \(range.upperBound)
                        """)
                return counter.all().with(counter)
            }
            
            try assertEqualSQL(db, counterRequest(range: 0...10), """
                WITH RECURSIVE \
                "counter"("x") AS (VALUES(0) UNION ALL SELECT x+1 FROM counter WHERE x < 10) \
                SELECT * FROM "counter"
                """)
            
            try XCTAssertEqual(counterRequest(range: 0...10).fetchAll(db), Array(0...10))
            try XCTAssertEqual(counterRequest(range: 3...7).fetchAll(db), Array(3...7))
        }
    }
    
    func testInterpolation() throws {
        try makeDatabaseQueue().read { db in
            do {
                let cte = CommonTableExpression(
                    named: "cte",
                    literal: "SELECT \("O'Brien")")
                let request: SQLRequest<Void> = """
                    WITH \(definitionFor: cte) \
                    SELECT * FROM \(cte)
                    """
                try assertEqualSQL(db, request, """
                    WITH "cte" AS (SELECT 'O''Brien') \
                    SELECT * FROM "cte"
                    """)
            }
            do {
                let cte = CommonTableExpression(
                    named: "cte",
                    literal: "SELECT \("O'Brien")")
                let request: SQLRequest<Void> = """
                    WITH \(definitionFor: cte) \
                    \(cte.all())
                    """
                try assertEqualSQL(db, request, """
                    WITH "cte" AS (SELECT 'O''Brien') \
                    SELECT * FROM "cte"
                    """)
            }
            do {
                let cte = CommonTableExpression(
                    named: "cte",
                    columns: [],
                    literal: "SELECT \("O'Brien")")
                let request: SQLRequest<Void> = """
                    WITH \(definitionFor: cte) \
                    SELECT * FROM \(cte)
                    """
                try assertEqualSQL(db, request, """
                    WITH "cte" AS (SELECT 'O''Brien') \
                    SELECT * FROM "cte"
                    """)
            }
            do {
                let cte = CommonTableExpression(
                    named: "cte",
                    columns: ["name"],
                    literal: "SELECT \("O'Brien")")
                let request: SQLRequest<Void> = """
                    WITH \(definitionFor: cte) \
                    SELECT * FROM \(cte)
                    """
                try assertEqualSQL(db, request, """
                    WITH "cte"("name") AS (SELECT 'O''Brien') \
                    SELECT * FROM "cte"
                    """)
            }
            do {
                let cte = CommonTableExpression(
                    named: "cte",
                    columns: ["name", "score"],
                    literal: "SELECT \("O'Brien"), 12")
                let request: SQLRequest<Void> = """
                    WITH \(definitionFor: cte) \
                    SELECT * FROM \(cte)
                    """
                try assertEqualSQL(db, request, """
                    WITH "cte"("name", "score") AS (SELECT 'O''Brien', 12) \
                    SELECT * FROM "cte"
                    """)
            }
        }
    }
    
    func testUpdate() throws {
        try makeDatabaseQueue().write { db in
            try db.create(table: "t") { t in
                t.column("a")
            }
            
            struct T: Encodable, PersistableRecord { }
            let cte = CommonTableExpression(named: "cte", sql: "SELECT 1")
            
            try T.with(cte).updateAll(db, Column("a").set(to: cte.all()))
            XCTAssertEqual(lastSQLQuery, """
                WITH "cte" AS (SELECT 1) UPDATE "t" SET "a" = (SELECT * FROM "cte")
                """)
        }
    }
    
    func testDelete() throws {
        try makeDatabaseQueue().write { db in
            try db.create(table: "t") { t in
                t.column("a")
            }
            
            struct T: Encodable, PersistableRecord { }
            let cte = CommonTableExpression(named: "cte", sql: "SELECT 1")
            
            try T.with(cte)
                .filter(cte.contains(Column("a")))
                .deleteAll(db)
            XCTAssertEqual(lastSQLQuery, """
                WITH "cte" AS (SELECT 1) \
                DELETE FROM "t" \
                WHERE "a" IN "cte"
                """)
        }
    }
    
    func testAssociation() throws {
        try makeDatabaseQueue().write { db in
            try db.create(table: "team") { t in
                t.autoIncrementedPrimaryKey("id")
            }
            try db.create(table: "player") { t in
                t.autoIncrementedPrimaryKey("id")
                t.belongsTo("team")
            }
            try db.create(table: "award") { t in
                t.autoIncrementedPrimaryKey("id")
                t.belongsTo("player")
            }
            struct Team: TableRecord { }
            struct Player: TableRecord {
                static let team = belongsTo(Team.self)
            }
            struct Award: TableRecord {
                static let player = belongsTo(Player.self)
                static let team = hasOne(Team.self, through: player, using: Player.team)
            }

            do {
                
                let cte = CommonTableExpression(named: "cte", sql: "SELECT 1")
                let request = Award
                    .joining(optional: Award.player.with(cte))
                _ = try Row.fetchAll(db, request)
                XCTAssertEqual(lastSQLQuery, """
                    WITH "cte" AS (SELECT 1) \
                    SELECT "award".* \
                    FROM "award" \
                    LEFT JOIN "player" ON "player"."id" = "award"."playerId"
                    """)
            }

            do {
                
                let cte = CommonTableExpression(named: "cte", sql: "SELECT 1")
                let request = Award
                    .joining(optional: Award.team.with(cte))
                _ = try Row.fetchAll(db, request)
                XCTAssertEqual(lastSQLQuery, """
                    WITH "cte" AS (SELECT 1) \
                    SELECT "award".* \
                    FROM "award" \
                    LEFT JOIN "player" ON "player"."id" = "award"."playerId" \
                    LEFT JOIN "team" ON "team"."id" = "player"."teamId"
                    """)
            }

            do {
                
                let cte = CommonTableExpression(named: "cte", sql: "SELECT 1")
                let team = Award.hasOne(Team.self, through: Award.player.with(cte), using: Player.team)
                let request = Award
                    .joining(optional: team)
                _ = try Row.fetchAll(db, request)
                XCTAssertEqual(lastSQLQuery, """
                    WITH "cte" AS (SELECT 1) \
                    SELECT "award".* \
                    FROM "award" \
                    LEFT JOIN "player" ON "player"."id" = "award"."playerId" \
                    LEFT JOIN "team" ON "team"."id" = "player"."teamId"
                    """)
            }
            
            do {
                
                let cte1 = CommonTableExpression(named: "cte1", sql: "SELECT 1")
                let cte2 = CommonTableExpression(named: "cte2", sql: "SELECT 2")
                let request = Award
                    .with(cte1)
                    .joining(optional: Award.player.with(cte2))
                _ = try Row.fetchAll(db, request)
                XCTAssertEqual(lastSQLQuery, """
                    WITH "cte1" AS (SELECT 1), \
                    "cte2" AS (SELECT 2) \
                    SELECT "award".* \
                    FROM "award" \
                    LEFT JOIN "player" ON "player"."id" = "award"."playerId"
                    """)
            }
            
            do {
                
                
                do {
                    
                    let cte1 = CommonTableExpression(named: "cte", sql: "SELECT 1")
                    let cte2 = CommonTableExpression(named: "cte", sql: "SELECT 2")
                    let request = Award
                        .with(cte1)
                        .joining(optional: Award.player.with(cte2))
                    _ = try Row.fetchAll(db, request)
                    XCTAssertEqual(lastSQLQuery, """
                        WITH "cte" AS (SELECT 2) \
                        SELECT "award".* \
                        FROM "award" \
                        LEFT JOIN "player" ON "player"."id" = "award"."playerId"
                        """)
                }
                
                do {
                    
                    let cte1 = CommonTableExpression(named: "cte", sql: "SELECT 1")
                    let cte2 = CommonTableExpression(named: "cte", sql: "SELECT 2")
                    let request = Award
                        .joining(optional: Award.player.with(cte1))
                        .joining(optional: Award.team.with(cte2))
                    _ = try Row.fetchAll(db, request)
                    XCTAssertEqual(lastSQLQuery, """
                        WITH "cte" AS (SELECT 2) \
                        SELECT "award".* \
                        FROM "award" \
                        LEFT JOIN "player" ON "player"."id" = "award"."playerId" \
                        LEFT JOIN "team" ON "team"."id" = "player"."teamId"
                        """)
                }
                
                do {
                    
                    let cte1 = CommonTableExpression(named: "cte", sql: "SELECT 1")
                    let cte2 = CommonTableExpression(named: "cte", sql: "SELECT 2")
                    let request = Award
                        .joining(optional: Award.team.with(cte1))
                        .joining(optional: Award.player.with(cte2))
                    _ = try Row.fetchAll(db, request)
                    
                    
                    
                    XCTAssertEqual(lastSQLQuery, """
                        WITH "cte" AS (SELECT 1) \
                        SELECT "award".* \
                        FROM "award" \
                        LEFT JOIN "player" ON "player"."id" = "award"."playerId" \
                        LEFT JOIN "team" ON "team"."id" = "player"."teamId"
                        """)
                }
                
                do {
                    
                    let cte1 = CommonTableExpression(named: "cte", sql: "SELECT 1")
                    let cte2 = CommonTableExpression(named: "cte", sql: "SELECT 2")
                    let request = Award
                        .joining(optional: Award.player.forKey("player1").with(cte1))
                        .joining(optional: Award.player.forKey("player2").with(cte2))
                    _ = try Row.fetchAll(db, request)
                    XCTAssertEqual(lastSQLQuery, """
                        WITH "cte" AS (SELECT 2) \
                        SELECT "award".* \
                        FROM "award" \
                        LEFT JOIN "player" "player1" ON "player1"."id" = "award"."playerId" \
                        LEFT JOIN "player" "player2" ON "player2"."id" = "award"."playerId"
                        """)
                }
            }
        }
    }
    
    
    func testIssue1275() throws {
        try makeDatabaseQueue().read { db in
            do {
                
                
                let cte1 = CommonTableExpression(named: "cte1", sql: "SELECT * FROM cte2")
                let cte2 = CommonTableExpression(named: "cte2", sql: "SELECT 1 AS a")
                let association = cte1.association(to: cte2)
                let request = cte1.all().with(cte1).with(cte2).including(required: association)
                _ = try request.asRequest(of: Row.self).fetchOne(db)
            } catch let error as DatabaseError {
                XCTAssertEqual(error.resultCode, .SQLITE_ERROR)
                XCTAssertEqual(error.message, """
                Can't compute the number of columns in the "cte1" common table expression: \
                no such table: cte2. Check the syntax of the SQL definition, \
                or provide the explicit list of selected columns with the \
                `columns` parameter in the CommonTableExpression initializer.
                """)
            }
            
            do {
                
                let cte1 = CommonTableExpression(named: "cte1", columns: ["a"], sql: "SELECT * FROM cte2")
                let cte2 = CommonTableExpression(named: "cte2", sql: "SELECT 1 AS a")
                let association = cte1.association(to: cte2)
                let request = cte1.all().with(cte1).with(cte2).including(required: association)
                _ = try request.asRequest(of: Row.self).fetchOne(db)
            }
            
            do {
                
                let cte1 = CommonTableExpression(named: "cte1", request: Table("cte2").select(Column("a")))
                let cte2 = CommonTableExpression(named: "cte2", sql: "SELECT 1 AS a")
                let association = cte1.association(to: cte2)
                let request = cte1.all().with(cte1).with(cte2).including(required: association)
                _ = try request.asRequest(of: Row.self).fetchOne(db)
            }
        }
    }
}
