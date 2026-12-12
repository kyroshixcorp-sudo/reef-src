// SPDX-FileCopyrightText: 2026 Alexandru Balan
// SPDX-License-Identifier: BSD-2-Clause
//
// StoreKit 2 pieces Reef's StoreKit lacks (Keynote, Pages and Numbers Creator Studio import them; most weakly, so a
// missing one is a null pointer, not a stub). This module does not import StoreKit: its container types
// (Storefront, Transaction, Product, VerificationResult, AppStore) stand for Apple's and are never exported; only the
// members below are, under StoreKit's mangled names (apple-symbols.txt, alias.py). Shapes from the macOS SDK's
// StoreKit.swiftinterface. Reef has no App Store: payments cannot be made, the storefront and subscription statuses
// never change (their update sequences wait until cancelled), and no transaction exists, so the transaction and
// renewal getters only answer neutral values.

import Foundation

public struct Storefront {}

extension Storefront {
    public struct Storefronts: AsyncSequence, Sendable {
        public typealias Element = Storefront
        public struct AsyncIterator: AsyncIteratorProtocol {
            public mutating func next() async -> Storefront? {
                await ReefWaitUntilCancelled()
                return nil
            }
        }
        public func makeAsyncIterator() -> AsyncIterator { AsyncIterator() }
    }
    public static var updates: Storefronts { Storefronts() }
}

func ReefWaitUntilCancelled() async {
    while !Task.isCancelled {
        try? await Task.sleep(nanoseconds: 3_600_000_000_000)
    }
}

public enum AppStore {
    public static var canMakePayments: Bool { false }
}

public struct Transaction {}
public struct AppTransaction {}

extension Transaction {
    public struct OwnershipType: RawRepresentable, Equatable, Hashable {
        public let rawValue: String
        public init(rawValue: String) { self.rawValue = rawValue }
    }
    public struct RevocationReason: RawRepresentable, Equatable, Hashable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }
    }
    public struct Reason: RawRepresentable, Equatable, Hashable, Sendable {
        public let rawValue: String
        public init(rawValue: String) { self.rawValue = rawValue }
        public static var purchase: Reason { Reason(rawValue: "PURCHASE") }
        public static var renewal: Reason { Reason(rawValue: "RENEWAL") }
    }
    public struct Offer: Equatable, Hashable, Sendable {
        public struct PaymentMode: RawRepresentable, Equatable, Hashable, Sendable {
            public let rawValue: String
            public init(rawValue: String) { self.rawValue = rawValue }
            public static var freeTrial: PaymentMode { PaymentMode(rawValue: "FREE_TRIAL") }
            public static var payAsYouGo: PaymentMode { PaymentMode(rawValue: "PAY_AS_YOU_GO") }
            public static var payUpFront: PaymentMode { PaymentMode(rawValue: "PAY_UP_FRONT") }
        }
        public var id: String? { nil }
        public var paymentMode: PaymentMode? { nil }
    }
    public var productType: Product.ProductType { .autoRenewable }
    public var ownershipType: OwnershipType { OwnershipType(rawValue: "PURCHASED") }
    public var appAccountToken: UUID? { nil }
    public var revocationReason: RevocationReason? { nil }
    public var purchasedQuantity: Int { 1 }
    public var jsonRepresentation: Data { Data("{}".utf8) }
    public var originalPurchaseDate: Date { Date(timeIntervalSince1970: 0) }
    public var reason: Reason { .purchase }
}

public struct Product {}

extension Product {
    public struct ProductType: RawRepresentable, Equatable, Hashable {
        public let rawValue: String
        public init(rawValue: String) { self.rawValue = rawValue }
        public static var consumable: ProductType { ProductType(rawValue: "Consumable") }
        public static var nonConsumable: ProductType { ProductType(rawValue: "Non-Consumable") }
        public static var autoRenewable: ProductType { ProductType(rawValue: "Auto-Renewable Subscription") }
        public static var nonRenewable: ProductType { ProductType(rawValue: "Non-Renewing Subscription") }
    }
    public var type: ProductType { .autoRenewable }

    public struct SubscriptionInfo {
        public struct RenewalState: RawRepresentable, Equatable, Hashable {
            public let rawValue: Int
            public init(rawValue: Int) { self.rawValue = rawValue }
            public var localizedDescription: String {
                switch rawValue {
                case 1: return "Subscribed"
                case 2: return "Expired"
                case 3: return "In Billing Retry Period"
                case 4: return "In Grace Period"
                case 5: return "Revoked"
                default: return "Unknown"
                }
            }
        }
        public struct RenewalInfo {
            public struct ExpirationReason: RawRepresentable, Equatable, Hashable {
                public let rawValue: Int
                public init(rawValue: Int) { self.rawValue = rawValue }
            }
            public var currentProductID: String { "" }
            public var signedDate: Date { Date(timeIntervalSince1970: 0) }
            public var expirationReason: ExpirationReason? { nil }
            public var jsonRepresentation: Data { Data("{}".utf8) }
            public var autoRenewPreference: String? { nil }
        }
        public struct Status {}
    }
}

extension Product.SubscriptionInfo.Status {
    public struct Statuses: AsyncSequence {
        public typealias Element = Product.SubscriptionInfo.Status
        public struct AsyncIterator: AsyncIteratorProtocol {
            public mutating func next() async -> Product.SubscriptionInfo.Status? {
                await ReefWaitUntilCancelled()
                return nil
            }
        }
        public func makeAsyncIterator() -> AsyncIterator { AsyncIterator() }
    }
    public static var updates: Statuses { Statuses() }
}

public enum VerificationResult<SignedType> {
    case verified(SignedType)
}

extension VerificationResult where SignedType == Transaction {
    public var jwsRepresentation: String { "" }
}
extension VerificationResult where SignedType == AppTransaction {
    public var jwsRepresentation: String { "" }
}
