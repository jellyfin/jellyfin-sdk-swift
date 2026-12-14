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
    /// Gets an image tiles playlist for trick play.
    public static func getTrickPlayHlsPlaylist(itemID: String, width: Int, mediaSourceID: String? = nil) -> Request<Data> {
        Request(
            path: "/Videos/\(itemID)/TrickPlay/\(width)/tiles.m3u8",
            method: "GET",
            query: makeGetTrickPlayHlsPlaylistQuery(mediaSourceID),
            id: "GetTrickPlayHlsPlaylist"
        )
    }

    private static func makeGetTrickPlayHlsPlaylistQuery(_ mediaSourceID: String?) -> [(String, String?)] {
        let encoder = URLQueryEncoder()
        encoder.encode(mediaSourceID, forKey: "mediaSourceId")
        return encoder.items
    }
}
