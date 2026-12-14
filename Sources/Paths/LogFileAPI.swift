//
// jellyfin-sdk-swift is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Foundation
import Get

@available(*, deprecated, message: "Deprecated")
public extension Paths {
    /// Upload a document.
    static func logFile(_ body: String? = nil) -> Request<ClientLogDocumentResponseDto> {
        Request(path: "/ClientLog/Document", method: "POST", body: body, id: "LogFile")
    }
}
