import Foundation
import SQLiteKit
import Testing

/// A database in memory with one table of one column, of any type.
private func database() throws -> SQLiteDatabase {
    let database = try SQLiteDatabase(url: URL(filePath: ":memory:"))
    try database.execute("CREATE TABLE item(value)")
    return database
}

@Test func aDatabaseInMemoryMakesNoFile() throws {
    _ = try database()
    #expect(!FileManager.default.fileExists(atPath: URL(filePath: ":memory:").path))
}

@Test func textWithANulComesBackWhole() throws {
    let database = try database()
    let insert = try database.prepare("INSERT INTO item VALUES (?)")
    try insert.bind("a\0b", at: 1)
    try insert.step()
    #expect(try database.scalarText("SELECT value FROM item") == "a\0b")
}

@Test func emptyTextIsNotNull() throws {
    let database = try database()
    let insert = try database.prepare("INSERT INTO item VALUES (?)")
    try insert.bind("", at: 1)
    try insert.step()
    #expect(try database.scalarText("SELECT typeof(value) FROM item") == "text")
}

@Test(arguments: [Data([0, 255, 0]), Data()])
func dataComesBackAsItWas(data: Data) throws {
    let database = try database()
    let insert = try database.prepare("INSERT INTO item VALUES (?)")
    try insert.bind(data, at: 1)
    try insert.step()
    let select = try database.prepare("SELECT value FROM item")
    #expect(try select.step())
    #expect(select.data(at: 0) == data)
    #expect(!select.isNull(at: 0))
}

@Test func nothingIsNull() throws {
    let database = try database()
    let insert = try database.prepare("INSERT INTO item VALUES (?)")
    try insert.bindNull(at: 1)
    try insert.step()
    let select = try database.prepare("SELECT value FROM item")
    #expect(try select.step())
    #expect(select.isNull(at: 0))
}

@Test func aBadStatementThrows() throws {
    let database = try database()
    #expect(throws: SQLiteError.self) { try database.prepare("SELEC 1") }
}
