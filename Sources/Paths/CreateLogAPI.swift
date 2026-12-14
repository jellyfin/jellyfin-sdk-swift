//
// jellyfin-sdk-swift is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Foundation
import Get

public extension Paths {
    /// Upload a log file from a client or other service. Useful to allow developers to debug issues without invasive log collection.
    static func createLog(_ body: String? = nil) -> Request<ClientLogDocumentResponseDto> {
        Request(path: "/System/Logs", method: "POST", body: body, id: "CreateLog")
    }
}
