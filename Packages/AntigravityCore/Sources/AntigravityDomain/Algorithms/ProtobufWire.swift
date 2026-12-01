import Foundation

public enum ProtobufWireError: LocalizedError, Equatable, Sendable {
    case incompleteData
    case varintOverflow
    case unknownWireType(UInt8)
    case topicEntryNotFound
    case invalidBase64

    public var errorDescription: String? {
        switch self {
        case .incompleteData: return "Protobuf 数据不完整"
        case .varintOverflow: return "Protobuf varint 溢出"
        case .unknownWireType(let wt): return "未知 Protobuf wire type: \(wt)"
        case .topicEntryNotFound: return "未找到 unified-state topic entry"
        case .invalidBase64: return "Base64 解码失败"
        }
    }
}

/// 严格对齐 Antigravity `antigravityUnifiedStateSync` 结构的纯 Swift Protobuf Wire 编解码器。
public enum ProtobufWire: Sendable {
    // MARK: - Primitive Wire Operations

    public static func encodeVarint(_ value: UInt64) -> Data {
        var v = value
        var bytes: [UInt8] = []
        while v >= 0x80 {
            bytes.append(UInt8((v & 0x7F) | 0x80))
            v >>= 7
        }
        bytes.append(UInt8(v))
        return Data(bytes)
    }

    public static func readVarint(in data: Data, offset: Int) throws -> (UInt64, Int) {
        var result: UInt64 = 0
        var shift: UInt64 = 0
        var pos = offset

        while true {
            guard pos < data.count else { throw ProtobufWireError.incompleteData }
            guard shift < 64 else { throw ProtobufWireError.varintOverflow }
            let byte = data[data.index(data.startIndex, offsetBy: pos)]
            result |= UInt64(byte & 0x7F) << shift
            pos += 1
            if (byte & 0x80) == 0 {
                return (result, pos)
            }
            shift += 7
        }
    }

    public static func skipField(in data: Data, offset: Int, wireType: UInt8) throws -> Int {
        let end: Int
        switch wireType {
        case 0:
            let (_, next) = try readVarint(in: data, offset: offset)
            end = next
        case 1:
            end = offset + 8
        case 2:
            let (len, contentStart) = try readVarint(in: data, offset: offset)
            guard len <= UInt64(Int.max) else { throw ProtobufWireError.varintOverflow }
            end = contentStart + Int(len)
        case 5:
            end = offset + 4
        default:
            throw ProtobufWireError.unknownWireType(wireType)
        }
        guard end <= data.count else { throw ProtobufWireError.incompleteData }
        return end
    }

    public static func encodeLenDelimField(fieldNumber: UInt32, payload: Data) -> Data {
        let tag = UInt64((fieldNumber << 3) | 2)
        var out = encodeVarint(tag)
        out.append(encodeVarint(UInt64(payload.count)))
        out.append(payload)
        return out
    }

    public static func encodeStringField(fieldNumber: UInt32, value: String) -> Data {
        encodeLenDelimField(fieldNumber: fieldNumber, payload: Data(value.utf8))
    }

    public static func encodeVarintField(fieldNumber: UInt32, value: UInt64) -> Data {
        let tag = UInt64((fieldNumber << 3) | 0)
        var out = encodeVarint(tag)
        out.append(encodeVarint(value))
        return out
    }

    // MARK: - Field Search

    public static func findField(in data: Data, fieldNumber targetField: UInt32) throws -> Data? {
        var offset = 0
        while offset < data.count {
            guard let (tag, nextOffset) = try? readVarint(in: data, offset: offset) else { break }
            let wireType = UInt8(tag & 0x07)
            let fieldNum = UInt32(tag >> 3)
            if fieldNum == targetField && wireType == 2 {
                let (len, contentStart) = try readVarint(in: data, offset: nextOffset)
                let end = contentStart + Int(len)
                guard end <= data.count else { throw ProtobufWireError.incompleteData }
                let sIdx = data.index(data.startIndex, offsetBy: contentStart)
                let eIdx = data.index(data.startIndex, offsetBy: end)
                return Data(data[sIdx..<eIdx])
            }
            offset = try skipField(in: data, offset: nextOffset, wireType: wireType)
        }
        return nil
    }

    public static func findAllFields(in data: Data, fieldNumber targetField: UInt32) throws -> [Data] {
        var results: [Data] = []
        var offset = 0
        while offset < data.count {
            guard let (tag, nextOffset) = try? readVarint(in: data, offset: offset) else { break }
            let wireType = UInt8(tag & 0x07)
            let fieldNum = UInt32(tag >> 3)
            if fieldNum == targetField && wireType == 2 {
                let (len, contentStart) = try readVarint(in: data, offset: nextOffset)
                let end = contentStart + Int(len)
                guard end <= data.count else { throw ProtobufWireError.incompleteData }
                let sIdx = data.index(data.startIndex, offsetBy: contentStart)
                let eIdx = data.index(data.startIndex, offsetBy: end)
                results.append(Data(data[sIdx..<eIdx]))
                offset = end
            } else {
                offset = try skipField(in: data, offset: nextOffset, wireType: wireType)
            }
        }
        return results
    }

    // MARK: - Antigravity Unified State Helpers

    public static func createOAuthInfo(
        accessToken: String,
        refreshToken: String,
        expirySeconds: Int64,
        isGcpTos: Bool,
        idToken: String?,
        email: String?
    ) -> Data {
        var resolvedGcpTos = isGcpTos
        if let email = email?.lowercased() {
            let personalDomains = ["@gmail.com", "@outlook.com", "@hotmail.com", "@qq.com", "@163.com"]
            if personalDomains.contains(where: { email.hasSuffix($0) }) && resolvedGcpTos {
                resolvedGcpTos = false
            }
        }

        var out = Data()
        out.append(encodeStringField(fieldNumber: 1, value: accessToken))
        out.append(encodeStringField(fieldNumber: 2, value: "Bearer"))
        out.append(encodeStringField(fieldNumber: 3, value: refreshToken))

        // Field 4: google.protobuf.Timestamp { seconds = 1, nanos = 2 }
        var ts = Data()
        ts.append(encodeVarintField(fieldNumber: 1, value: UInt64(max(0, expirySeconds))))
        ts.append(encodeVarintField(fieldNumber: 2, value: 0))
        out.append(encodeLenDelimField(fieldNumber: 4, payload: ts))

        if let idToken, !idToken.isEmpty {
            out.append(encodeStringField(fieldNumber: 5, value: idToken))
        }
        if resolvedGcpTos {
            out.append(encodeVarintField(fieldNumber: 6, value: 1))
        }
        return out
    }

    public static func createMinimalUserStatusPayload(email: String) -> Data {
        var out = Data()
        out.append(encodeStringField(fieldNumber: 3, value: email))
        out.append(encodeStringField(fieldNumber: 7, value: email))
        return out
    }

    /// Standard Topic.data entry where row.field1 stores base64(payload)
    public static func createUnifiedTopicEntry(sentinelKey: String, payload: Data) -> Data {
        let row = encodeStringField(fieldNumber: 1, value: payload.base64EncodedString())
        var entry = encodeStringField(fieldNumber: 1, value: sentinelKey)
        entry.append(encodeLenDelimField(fieldNumber: 2, payload: row))
        return encodeLenDelimField(fieldNumber: 1, payload: entry)
    }

    /// Raw Topic.data entry where row.field1 stores raw bytes (used by authStateWithContextSentinelKey)
    public static func createUnifiedRawTopicEntry(sentinelKey: String, rawPayload: Data) -> Data {
        let row = encodeLenDelimField(fieldNumber: 1, payload: rawPayload)
        var entry = encodeStringField(fieldNumber: 1, value: sentinelKey)
        entry.append(encodeLenDelimField(fieldNumber: 2, payload: row))
        return encodeLenDelimField(fieldNumber: 1, payload: entry)
    }

    public static func createUnifiedStateEntryBase64(sentinelKey: String, payload: Data) -> String {
        createUnifiedTopicEntry(sentinelKey: sentinelKey, payload: payload).base64EncodedString()
    }

    public static func removeUnifiedTopicEntry(from topicData: Data, targetKey: String) throws -> Data {
        var result = Data()
        var offset = 0
        while offset < topicData.count {
            let start = offset
            let (tag, nextOffset) = try readVarint(in: topicData, offset: offset)
            let wireType = UInt8(tag & 0x07)
            let fieldNum = UInt32(tag >> 3)
            let endOffset = try skipField(in: topicData, offset: nextOffset, wireType: wireType)

            var shouldRemove = false
            if fieldNum == 1 && wireType == 2 {
                let (len, contentStart) = try readVarint(in: topicData, offset: nextOffset)
                let entryEnd = contentStart + Int(len)
                guard entryEnd <= topicData.count else { throw ProtobufWireError.incompleteData }
                let sIdx = topicData.index(topicData.startIndex, offsetBy: contentStart)
                let eIdx = topicData.index(topicData.startIndex, offsetBy: entryEnd)
                let entryData = Data(topicData[sIdx..<eIdx])
                if let keyBytes = try? findField(in: entryData, fieldNumber: 1),
                   let keyStr = String(data: keyBytes, encoding: .utf8),
                   keyStr == targetKey {
                    shouldRemove = true
                }
            }

            if !shouldRemove {
                let sIdx = topicData.index(topicData.startIndex, offsetBy: start)
                let eIdx = topicData.index(topicData.startIndex, offsetBy: endOffset)
                result.append(topicData[sIdx..<eIdx])
            }
            offset = endOffset
        }
        return result
    }

    public static func decodeUnifiedStateEntry(
        base64String: String,
        preferredKey: String? = nil
    ) throws -> (sentinelKey: String, payload: Data) {
        guard let outer = Data(base64Encoded: base64String.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            throw ProtobufWireError.invalidBase64
        }

        let entries = try findAllFields(in: outer, fieldNumber: 1)
        var firstValid: (String, Data)?
        for entry in entries {
            guard let keyBytes = try findField(in: entry, fieldNumber: 1),
                  let key = String(data: keyBytes, encoding: .utf8),
                  let rowBlob = try findField(in: entry, fieldNumber: 2),
                  let rawValue = try findField(in: rowBlob, fieldNumber: 1) else {
                continue
            }

            let decodedPayload: Data
            if let str = String(data: rawValue, encoding: .utf8),
               let b64 = Data(base64Encoded: str),
               !str.trimmingCharacters(in: .whitespaces).hasPrefix("{") {
                decodedPayload = b64
            } else {
                decodedPayload = rawValue
            }

            if let preferredKey, key == preferredKey {
                return (key, decodedPayload)
            }
            if firstValid == nil {
                firstValid = (key, decodedPayload)
            }
        }

        if let firstValid {
            return firstValid
        }
        throw ProtobufWireError.topicEntryNotFound
    }
}
