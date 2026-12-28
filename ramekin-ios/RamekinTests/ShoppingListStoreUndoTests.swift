import CoreData
import XCTest
@testable import Ramekin

// MARK: - Undo and history

extension ShoppingListStoreTests {
    func testUndoCheckPreservesLaterEditsAndNeverResurrectsDeletedItems() throws {
        let (stack, defaults) = makeStorage()
        defer { defaults.removePersistentDomain(forName: defaultsSuiteName) }
        let store = ShoppingListStore(
            coreDataStack: stack,
            userDefaults: defaults,
            initialAccountKey: firstAccount,
            automaticallySync: false
        )
        store.addItem(name: "Milk")
        let row = try XCTUnwrap(store.items.first)
        let undo = try XCTUnwrap(store.toggleChecked(row))
        XCTAssertTrue(row.isChecked)
        store.updateItem(row, amount: "2")
        store.restore(undo)
        XCTAssertFalse(row.isChecked)
        XCTAssertEqual(row.amount, "2")
        let another = try XCTUnwrap(store.toggleChecked(row))
        _ = store.deleteItem(row)
        store.restore(another)
        XCTAssertTrue(store.items.isEmpty)
    }

    func testUndoBatchKeepsOriginalAndEditedItem() throws {
        let (stack, defaults) = makeStorage()
        defer { defaults.removePersistentDomain(forName: defaultsSuiteName) }
        let store = ShoppingListStore(
            coreDataStack: stack,
            userDefaults: defaults,
            initialAccountKey: firstAccount,
            automaticallySync: false
        )
        store.addItem(name: "Milk", amount: "1", note: "whole")
        let original = try XCTUnwrap(store.items.first)
        store.updateItem(original, name: "Oat milk", amount: "2", note: "", aisle: "Other")
        let ids = try store.addItemsFromRecipe(
            ingredients: [("Oat milk", "2"), ("Sugar", nil)], recipeId: UUID(), recipeTitle: "Coffee"
        )
        XCTAssertEqual(store.items.count, 3)
        store.undoRecipeAddition(ids)
        XCTAssertEqual(store.items.map(\.id), [original.id])
        XCTAssertEqual(original.item, "Oat milk")
        XCTAssertEqual(original.amount, "2")
        XCTAssertEqual(original.note, "")
        XCTAssertEqual(original.categoryOverride, "Other")
    }

    func testUndoingASyncedClearRestoresTheItemsAsTheyWere() async throws {
        let (stack, defaults) = makeStorage()
        defer { defaults.removePersistentDomain(forName: defaultsSuiteName) }
        var requests: [SyncShoppingListRequest] = []
        var responses: [SyncShoppingListResponse] = []
        let store = ShoppingListStore(
            coreDataStack: stack,
            userDefaults: defaults,
            initialAccountKey: firstAccount,
            automaticallySync: false,
            syncItems: {
                requests.append($0)
                return responses.removeFirst()
            }
        )
        store.addItem(name: "Milk")
        let id = try XCTUnwrap(store.items.first?.id)
        responses.append(Self.response(
            results: [.applied], changes: [Self.serverChange(id: id, item: "Milk", isChecked: true)]
        ))
        await store.syncWithServer()

        let undo = try XCTUnwrap(store.clearChecked())
        XCTAssertEqual(undo.message, "Cleared 1 item")
        responses.append(Self.response(results: [.applied], deleted: [id]))
        await store.syncWithServer()
        XCTAssertTrue(store.items.isEmpty)

        store.restore(undo)
        XCTAssertEqual(store.items.map(\.item), ["Milk"])
        XCTAssertEqual(store.items.first?.isChecked, true)
        responses.append(Self.response(
            results: [.applied], changes: [Self.serverChange(id: id, item: "Milk", isChecked: true, changeSeq: 3)]
        ))
        await store.syncWithServer()

        let restore = try XCTUnwrap(requests.last?.ops?.first)
        XCTAssertEqual(restore.op, .restore)
        XCTAssertEqual(restore.id, id)
        XCTAssertEqual(restore.fields?.item, "Milk")
        XCTAssertEqual(restore.fields?.isChecked, true)
        // Every field is sent, and "" clears an empty one.
        XCTAssertEqual(restore.fields?.amount, "")
        XCTAssertEqual(store.items.first?.syncStatusEnum, .synced)
        XCTAssertEqual(store.items.first?.changeSeq, 3)
    }

    func testUndoingADeleteInFlightSendsTheRestoreNext() async throws {
        let (stack, defaults) = makeStorage()
        defer { defaults.removePersistentDomain(forName: defaultsSuiteName) }
        var requests: [SyncShoppingListRequest] = []
        var responses: [SyncShoppingListResponse] = []
        var duringSync: (() -> Void)?
        let store = ShoppingListStore(
            coreDataStack: stack,
            userDefaults: defaults,
            initialAccountKey: firstAccount,
            automaticallySync: false,
            syncItems: { request in
                requests.append(request)
                duringSync?()
                duringSync = nil
                return responses.removeFirst()
            }
        )
        store.addItem(name: "Eggs")
        let id = try XCTUnwrap(store.items.first?.id)
        responses.append(Self.response(results: [.applied], changes: [Self.serverChange(id: id, item: "Eggs")]))
        await store.syncWithServer()

        let undo = try XCTUnwrap(store.deleteItem(try XCTUnwrap(store.items.first)))
        XCTAssertEqual(undo.message, "Deleted Eggs")
        duringSync = { store.restore(undo) }
        // The delete's own tombstone doesn't drop the restored row.
        responses.append(Self.response(results: [.applied], deleted: [id]))
        await store.syncWithServer()

        XCTAssertEqual(store.items.map(\.item), ["Eggs"])
        XCTAssertEqual(store.items.first?.syncStatusEnum, .pendingRestore)
        responses.append(Self.response(
            results: [.applied], changes: [Self.serverChange(id: id, item: "Eggs", changeSeq: 3)]
        ))
        await store.syncWithServer()
        XCTAssertEqual(requests.last?.ops?.map(\.op), [.restore])
        XCTAssertEqual(store.items.first?.syncStatusEnum, .synced)
    }

    func testUndoingADeleteThatComesBackGoneStillSendsTheRestore() async throws {
        let (stack, defaults) = makeStorage()
        defer { defaults.removePersistentDomain(forName: defaultsSuiteName) }
        var requests: [SyncShoppingListRequest] = []
        var responses: [SyncShoppingListResponse] = []
        var duringSync: (() -> Void)?
        let store = ShoppingListStore(
            coreDataStack: stack,
            userDefaults: defaults,
            initialAccountKey: firstAccount,
            automaticallySync: false,
            syncItems: { request in
                requests.append(request)
                duringSync?()
                duringSync = nil
                return responses.removeFirst()
            }
        )
        // Added and deleted offline: the server never saw the create, so
        // the delete is gone. Undo was tapped while it was in flight.
        store.addItem(name: "Jam")
        let id = try XCTUnwrap(store.items.first?.id)
        let undo = try XCTUnwrap(store.deleteItem(try XCTUnwrap(store.items.first)))
        duringSync = { store.restore(undo) }
        responses.append(Self.response(results: [.gone], deleted: [id]))
        await store.syncWithServer()

        XCTAssertEqual(store.items.map(\.item), ["Jam"])
        responses.append(Self.response(
            results: [.applied], changes: [Self.serverChange(id: id, item: "Jam", changeSeq: 2)]
        ))
        await store.syncWithServer()
        let restore = try XCTUnwrap(requests.last?.ops?.first)
        XCTAssertEqual(restore.op, .restore)
        XCTAssertEqual(restore.fields?.item, "Jam")
        XCTAssertEqual(store.items.first?.syncStatusEnum, .synced)
    }

    func testUndoingADeleteMadeWhileAGoneUpdateWasInFlightStillSendsTheRestore() async throws {
        let (stack, defaults) = makeStorage()
        defer { defaults.removePersistentDomain(forName: defaultsSuiteName) }
        var requests: [SyncShoppingListRequest] = []
        var responses: [SyncShoppingListResponse] = []
        var duringSync: (() -> Void)?
        let store = ShoppingListStore(
            coreDataStack: stack,
            userDefaults: defaults,
            initialAccountKey: firstAccount,
            automaticallySync: false,
            syncItems: { request in
                requests.append(request)
                duringSync?()
                duringSync = nil
                return responses.removeFirst()
            }
        )
        store.addItem(name: "Rice")
        let id = try XCTUnwrap(store.items.first?.id)
        responses.append(Self.response(results: [.applied], changes: [Self.serverChange(id: id, item: "Rice")]))
        await store.syncWithServer()

        // Deleted on another device, so this update comes back gone; it was
        // deleted and undone here while the update was in flight.
        let rice = try XCTUnwrap(store.items.first)
        store.updateItem(rice, note: "basmati")
        duringSync = {
            if let undo = store.deleteItem(rice) { store.restore(undo) }
        }
        responses.append(Self.response(results: [.gone], deleted: [id]))
        await store.syncWithServer()

        XCTAssertEqual(store.items.map(\.item), ["Rice"])
        responses.append(Self.response(
            results: [.applied], changes: [Self.serverChange(id: id, item: "Rice", changeSeq: 4)]
        ))
        await store.syncWithServer()
        XCTAssertEqual(requests.last?.ops?.map(\.op), [.restore])
        XCTAssertEqual(store.items.first?.syncStatusEnum, .synced)
    }

    func testUndoingAnUnsentDeleteSendsOnlyTheRestore() async throws {
        let (stack, defaults) = makeStorage()
        defer { defaults.removePersistentDomain(forName: defaultsSuiteName) }
        var requests: [SyncShoppingListRequest] = []
        let store = ShoppingListStore(
            coreDataStack: stack,
            userDefaults: defaults,
            initialAccountKey: firstAccount,
            automaticallySync: false,
            syncItems: {
                requests.append($0)
                return Self.response(results: [.applied])
            }
        )
        // Added offline, so its create may never reach the server: the
        // restore carries the item to create it from.
        store.addItem(name: "Bread")
        let undo = try XCTUnwrap(store.deleteItem(try XCTUnwrap(store.items.first)))
        store.restore(undo)

        await store.syncWithServer()

        let restore = try XCTUnwrap(requests.first?.ops)
        XCTAssertEqual(restore.map(\.op), [.restore])
        XCTAssertEqual(restore.first?.fields?.item, "Bread")
        XCTAssertEqual(store.items.first?.syncStatusEnum, .synced)
    }

    func testUndoingAHistoryEntryGoesThroughTheServerThenSyncs() async throws {
        let (stack, defaults) = makeStorage()
        defer { defaults.removePersistentDomain(forName: defaultsSuiteName) }
        var undone: [UUID] = []
        var syncs = 0
        let entryId = UUID()
        let store = ShoppingListStore(
            coreDataStack: stack,
            userDefaults: defaults,
            initialAccountKey: firstAccount,
            automaticallySync: false,
            syncItems: { _ in
                syncs += 1
                return Self.response()
            },
            undoHistoryEntry: {
                undone.append($0)
                return ShoppingListHistoryEntry(createdAt: Date(), id: UUID(), summary: "Restored milk", undoesId: $0)
            }
        )

        try await store.undo(entry: entryId)

        XCTAssertEqual(undone, [entryId])
        XCTAssertEqual(syncs, 1)
    }

    func testAHistoryUndoDuringASyncSyncsAgainAfterIt() async throws {
        let (stack, defaults) = makeStorage()
        defer { defaults.removePersistentDomain(forName: defaultsSuiteName) }
        var syncs = 0
        var duringSync: (() async -> Void)?
        let store = ShoppingListStore(
            coreDataStack: stack,
            userDefaults: defaults,
            initialAccountKey: firstAccount,
            automaticallySync: false,
            syncItems: { _ in
                syncs += 1
                let during = duringSync
                duringSync = nil
                await during?()
                return Self.response()
            },
            undoHistoryEntry: {
                ShoppingListHistoryEntry(createdAt: Date(), id: UUID(), summary: "Restored milk", undoesId: $0)
            }
        )
        // The undo lands after the sync read the server, so that sync's
        // response predates it.
        duringSync = { try? await store.undo(entry: UUID()) }

        await store.syncWithServer()

        XCTAssertEqual(syncs, 2)
    }
}
