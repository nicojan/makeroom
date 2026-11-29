import Foundation

public enum LibraryFilter: String, Codable, Sendable { case all, personal, shared }

public enum ShowFilter: String, Codable, CaseIterable, Sendable {
    case everything, videos, photos, livePhotos, screenRecordings, screenshots
}

public enum DateFilter: Codable, Hashable, Sendable {
    case anyTime, lastDays(Int), lastYear, olderThanYears(Int), years(from: Int, to: Int)
}

/// `me` is personal plus shared-by-me.
public enum AddedBy: String, Codable, Sendable { case anyone, me, others }

public enum FavouriteFilter: String, Codable, Sendable { case include, exclude, only }

public enum StoredFilter: String, Codable, Sendable { case anywhere, cloudOnly, onDevice }

public enum StatusFilter: String, Codable, Sendable { case hideKept, showKept, keptOnly, onListOnly }

public enum SortOrder: String, Codable, Sendable { case sizeDesc, sizeAsc, dateNewest, dateOldest, lengthDesc }

public enum Grouping: Codable, Hashable, Sendable {
    case none, year(heaviestFirst: Bool), month(heaviestFirst: Bool)
}
