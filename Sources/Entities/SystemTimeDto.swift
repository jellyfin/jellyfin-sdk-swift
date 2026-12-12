//
// jellyfin-sdk-swift is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Foundation

/// Contains information about the system time.
public struct SystemTimeDto: Codable, Hashable, Sendable {
    /// Gets or sets the receival time.
    public var receiveTime: Date?
    /// Gets or sets the response time.
    public var respondTime: Date?

    public init(receiveTime: Date? = nil, respondTime: Date? = nil) {
        self.receiveTime = receiveTime
        self.respondTime = respondTime
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: StringCodingKey.self)
        self.receiveTime = try values.decodeIfPresent(Date.self, forKey: "ReceiveTime")
        self.respondTime = try values.decodeIfPresent(Date.self, forKey: "RespondTime")
    }

    public func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: StringCodingKey.self)
        try values.encodeIfPresent(receiveTime, forKey: "ReceiveTime")
        try values.encodeIfPresent(respondTime, forKey: "RespondTime")
    }
}
