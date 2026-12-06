import Foundation

// The driving reads for the calendar (#251 PR C, design DS3.4): the days of
// mode 1 of every loaded region that drives, and one day's driven runs. Read
// apart from the walking histories, which Rewind, the recap, Share a Walk and
// the Progress charts keep reading alone (eng A14).
extension BlockMatchingActor {
    /// The driving days of `regionID` and of every other loaded region,
    /// after any pass already queued; only regions with driving are
    /// answered. A region whose day rows cannot be read is left out: the
    /// walking read (`histories(showing:)`) reports that failure.
    func drivenHistories(showing regionID: Int) async -> [Int: WalkedHistory] {
        await enqueue { actor in
            var histories: [Int: WalkedHistory] = [:]
            for id in Set(actor.stores.keys).union([regionID]) {
                guard actor.catalog.region(id: id)?.hasDriving == true,
                      let store = actor.prepareStore(regionID: id),
                      let history = try? store.history(mode: .driving)
                else { continue }
                histories[id] = history
            }
            return histories
        }
    }

    /// One day's driven runs in `regionID`, for its map (DS3.4: a driven
    /// day's map draws both layers).
    func drivenDayRuns(_ day: WalkedDayKey, regionID: Int) async -> [WalkedRun] {
        await enqueue { actor in
            (try? actor.prepareStore(regionID: regionID)?.dayRuns(day, mode: .driving)) ?? []
        }
    }
}
