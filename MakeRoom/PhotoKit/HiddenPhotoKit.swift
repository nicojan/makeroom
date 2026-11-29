import Foundation
import Photos

struct Capabilities: Equatable, Sendable {
    let fileSize: Bool
    let libraryScope: Bool
    let contributedByMe: Bool
    let locallyAvailable: Bool
    let cloudPhotosFlag: Bool
}

/// The only place that touches undocumented PhotoKit keys. Every key is capability-checked
/// and every private call runs inside `MRTry`, which turns NSExceptions into nil results.
enum HiddenPhotoKit {
    private static let fileSizeKey = "fileSize"
    private static let locallyAvailableKey = "locallyAvailable"
    private static let cloudPhotosKey = "isCloudPhotoLibraryEnabled"
    #if !MAKEROOM_SIZES_ONLY
    private static let libraryScopeKey = "participatesInLibraryScope"
    private static let contributedByMeKey = "includeOnlyContentContributedByCurrentUser"
    #endif

    // MARK: Generic helpers

    nonisolated static func supports(_ object: NSObject, key: String) -> Bool {
        guard let first = key.first else { return false }
        let isKey = "is" + first.uppercased() + key.dropFirst()
        return object.responds(to: NSSelectorFromString(key))
            || object.responds(to: NSSelectorFromString(isKey))
    }

    nonisolated static func value(of object: NSObject, key: String) -> Any? {
        guard supports(object, key: key) else { return nil }
        var result: Any?
        let exception = MRTry { result = object.value(forKey: key) }
        return exception == nil ? result : nil
    }

    // MARK: Typed accessors

    nonisolated static func fileSize(_ resource: PHAssetResource) -> Int64? {
        fileSize(from: value(of: resource, key: fileSizeKey))
    }

    /// Negative sizes (e.g. a UInt64 wrap) mean unknown, never a real size.
    nonisolated static func fileSize(from raw: Any?) -> Int64? {
        guard let size = (raw as? NSNumber)?.int64Value, size >= 0 else { return nil }
        return size
    }

    nonisolated static func isLocallyAvailable(_ resource: PHAssetResource) -> Bool? {
        (value(of: resource, key: locallyAvailableKey) as? NSNumber)?.boolValue
    }

    nonisolated static func isInSharedLibrary(_ asset: PHAsset) -> Bool? {
        #if MAKEROOM_SIZES_ONLY
        return nil
        #else
        (value(of: asset, key: libraryScopeKey) as? NSNumber)?.boolValue
        #endif
    }

    /// Local identifiers of assets the current user contributed. The private option, the fetch
    /// and the enumeration all run inside `MRTry`; nil when unsupported or anything raises.
    nonisolated static func contributedByMeIDs(base: PHFetchOptions) -> Set<String>? {
        #if MAKEROOM_SIZES_ONLY
        return nil
        #else
        guard supportsSetter(base, key: contributedByMeKey),
              let copy = base.copy() as? PHFetchOptions else { return nil }
        var ids = Set<String>()
        let exception = MRTry {
            copy.setValue(true, forKey: contributedByMeKey)
            PHAsset.fetchAssets(with: copy).enumerateObjects { asset, _, _ in
                ids.insert(asset.localIdentifier)
            }
        }
        return exception == nil ? ids : nil
        #endif
    }

    nonisolated static func isCloudPhotosEnabled() -> Bool? {
        (value(of: PHPhotoLibrary.shared(), key: cloudPhotosKey) as? NSNumber)?.boolValue
    }

    // MARK: Capabilities

    nonisolated static func capabilities() -> Capabilities {
        let resource = PHAssetResource.self
        return Capabilities(
            fileSize: classResponds(resource, key: fileSizeKey),
            libraryScope: libraryScopeSupported(),
            contributedByMe: contributedByMeSupported(),
            locallyAvailable: classResponds(resource, key: locallyAvailableKey),
            cloudPhotosFlag: supports(PHPhotoLibrary.shared(), key: cloudPhotosKey))
    }

    // MARK: Private

    private nonisolated static func classResponds(_ cls: NSObject.Type, key: String) -> Bool {
        guard let first = key.first else { return false }
        let isKey = "is" + first.uppercased() + key.dropFirst()
        return cls.instancesRespond(to: NSSelectorFromString(key))
            || cls.instancesRespond(to: NSSelectorFromString(isKey))
    }

    /// The `set<Key>:` selector must exist; a getter alone is not enough to write the key.
    private nonisolated static func supportsSetter(_ object: NSObject, key: String) -> Bool {
        guard let first = key.first else { return false }
        let setter = "set" + first.uppercased() + key.dropFirst() + ":"
        return object.responds(to: NSSelectorFromString(setter))
    }

    private nonisolated static func libraryScopeSupported() -> Bool {
        #if MAKEROOM_SIZES_ONLY
        return false
        #else
        classResponds(PHAsset.self, key: libraryScopeKey)
        #endif
    }

    private nonisolated static func contributedByMeSupported() -> Bool {
        #if MAKEROOM_SIZES_ONLY
        return false
        #else
        supportsSetter(PHFetchOptions(), key: contributedByMeKey)
        #endif
    }
}
