//
//  DeepSeekBalance.swift
//  boringNotch
//
//  Fetches the remaining DeepSeek API credit and exposes it to the notch.
//  GET https://api.deepseek.com/user/balance  (Authorization: Bearer <key>)
//

import Combine
import Defaults
import Foundation

@MainActor
final class DeepSeekBalanceManager: ObservableObject {
    static let shared = DeepSeekBalanceManager()

    enum BalanceState: Equatable {
        case idle
        case loading
        case loaded(amount: Double, currency: String)
        case failed(String)
    }

    @Published private(set) var state: BalanceState = .idle
    @Published private(set) var lastUpdated: Date?

    private var timerTask: Task<Void, Never>?
    private var lowBalanceWarned = false

    private init() {}

    /// Loads the balance now and then every 10 minutes.
    func startAutoRefresh() {
        guard timerTask == nil else { return }
        timerTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refresh()
                try? await Task.sleep(for: .seconds(600))
            }
        }
    }

    func refresh() async {
        guard Defaults[.deepSeekBalanceEnabled] else { return }
        let key = Defaults[.deepSeekAPIKey].trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else {
            state = .idle
            return
        }
        if case .loaded = state {
            // Keep the old value visible while refreshing.
        } else {
            state = .loading
        }
        guard let url = URL(string: "https://api.deepseek.com/user/balance") else { return }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 15

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                state = .failed("No response")
                return
            }
            switch http.statusCode {
            case 200:
                let payload = try JSONDecoder().decode(BalanceResponse.self, from: data)
                guard let info = payload.balanceInfos.first else {
                    state = .failed("Empty balance")
                    return
                }
                let amount = Double(info.totalBalance) ?? 0
                state = .loaded(amount: amount, currency: info.currency)
                lastUpdated = Date()
                evaluateLowBalance(amount: amount, currency: info.currency)
            case 401:
                state = .failed("Invalid API key")
            default:
                state = .failed("HTTP \(http.statusCode)")
            }
        } catch {
            if case .loaded = state {
                // Keep the last known value on transient network errors.
            } else {
                state = .failed("Connection error")
            }
        }
    }

    private func evaluateLowBalance(amount: Double, currency: String) {
        let threshold = currency.uppercased() == "USD" ? 1.0 : 10.0
        if amount < threshold, !lowBalanceWarned {
            lowBalanceWarned = true
            HermesNotifyManager.shared.show(
                title: "DeepSeek bakiyesi azaliyor",
                body: "Kalan: \(formatted(amount: amount, currency: currency) ?? "")",
                subtitle: "api.deepseek.com",
                duration: 8
            )
        } else if amount >= threshold {
            lowBalanceWarned = false
        }
    }

    var shortText: String? {
        guard case .loaded(let amount, let currency) = state else { return nil }
        return formatted(amount: amount, currency: currency)
    }

    var isLow: Bool {
        guard case .loaded(let amount, let currency) = state else { return false }
        let threshold = currency.uppercased() == "USD" ? 1.0 : 10.0
        return amount < threshold
    }

    private func formatted(amount: Double, currency: String) -> String? {
        let code = currency.uppercased()
        let symbol: String
        switch code {
        case "USD": symbol = "$"
        case "CNY": symbol = "¥"
        case "TRY": symbol = "₺"
        default: symbol = code + " "
        }
        return String(format: "%@%.2f", symbol, amount)
    }

    private struct BalanceResponse: Decodable {
        let isAvailable: Bool?
        let balanceInfos: [BalanceInfo]

        enum CodingKeys: String, CodingKey {
            case isAvailable = "is_available"
            case balanceInfos = "balance_infos"
        }
    }

    private struct BalanceInfo: Decodable {
        let currency: String
        let totalBalance: String
        let grantedBalance: String?
        let toppedUpBalance: String?

        enum CodingKeys: String, CodingKey {
            case currency
            case totalBalance = "total_balance"
            case grantedBalance = "granted_balance"
            case toppedUpBalance = "topped_up_balance"
        }
    }
}
