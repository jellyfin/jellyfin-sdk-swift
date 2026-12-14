//
// jellyfin-sdk-swift is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Foundation
import Get

extension Paths {
    /// Gets a trick play tile image.
    public static func getTrickPlayTileImage(itemID: String, width: Int, index: Int, mediaSourceID: String? = nil) -> Request<Data> {
        Request(
            path: "/Videos/\(itemID)/TrickPlay/\(width)/\(index).jpg",
            method: "GET",
            query: makeGetTrickPlayTileImageQuery(mediaSourceID),
            id: "GetTrickPlayTileImage"
        )
    }

    private static func makeGetTrickPlayTileImageQuery(_ mediaSourceID: String?) -> [(String, String?)] {
        let encoder = URLQueryEncoder()
        encoder.encode(mediaSourceID, forKey: "mediaSourceId")
        return encoder.items
    }
}
