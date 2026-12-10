import AppKit
import Foundation

// The Objective-C interface and allowlist mapping are adapted from MenuTuck.
// https://github.com/acchuang/MenuTuck/blob/main/Sources/MenuTuck/MenuBarHider.swift
//
// MIT License
// Copyright (c) 2026 acchuang
//
// Permission is hereby granted, free of charge, to any person obtaining a copy
// of this software and associated documentation files (the "Software"), to deal
// in the Software without restriction, including without limitation the rights
// to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
// copies of the Software, and to permit persons to whom the Software is
// furnished to do so, subject to the following conditions:
//
// The above copyright notice and this permission notice shall be included in all
// copies or substantial portions of the Software.
//
// THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
// IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
// FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
// AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
// LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
// OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
// SOFTWARE.

@objc private protocol VisibilityConfiguration: NSObjectProtocol {
    init?(allowedSystemItems: [NSNumber], allowedBundleIdentifiers: [String])
}

@objc private protocol VisibilityAssertion: NSObjectProtocol {
    init?()
    func activate(withConfiguration configuration: AnyObject, completionHandler: @escaping (NSError?) -> Void)
    func invalidate()
}

@MainActor
final class MenuBarVisibility {
    private struct Runtime {
        let configuration: VisibilityConfiguration.Type
        let assertion: VisibilityAssertion.Type

        static func load() -> Self? {
            let framework = "/System/Library/PrivateFrameworks/MenuBarClientCore.framework/MenuBarClientCore"
            // Leave this framework loaded for the lifetime of the Objective-C objects it defines.
            guard dlopen(framework, RTLD_NOW | RTLD_LOCAL) != nil,
                  let configurationClass = NSClassFromString("MBAssessmentModeConfiguration"),
                  let assertionClass = NSClassFromString("MBAssessmentModeAssertion"),
                  class_getInstanceMethod(configurationClass, NSSelectorFromString("initWithAllowedSystemItems:allowedBundleIdentifiers:")) != nil,
                  class_getInstanceMethod(assertionClass, NSSelectorFromString("init")) != nil,
                  class_getInstanceMethod(assertionClass, #selector(VisibilityAssertion.activate(withConfiguration:completionHandler:))) != nil,
                  class_getInstanceMethod(assertionClass, #selector(VisibilityAssertion.invalidate)) != nil else {
                return nil
            }

            // These private classes implement the checked Objective-C methods without adopting our protocols.
            return Self(
                configuration: unsafeBitCast(configurationClass, to: VisibilityConfiguration.Type.self),
                assertion: unsafeBitCast(assertionClass, to: VisibilityAssertion.Type.self)
            )
        }
    }

    private struct Restriction {
        let id: UUID
        let assertion: VisibilityAssertion
        var activation: CheckedContinuation<Void, any Error>?
    }

    private enum Failure: LocalizedError {
        case unavailable
        case activation(String)
        case timeout

        var errorDescription: String? {
            switch self {
            case .unavailable:
                "Эта версия macOS не поддерживает скрытие через CompBar."
            case let .activation(reason):
                "macOS не применила скрытие. \(reason)"
            case .timeout:
                "macOS не ответила на запрос скрытия. Ограничение снято."
            }
        }
    }

    private static let protectedSystemOwners: Set<String> = [
        "com.apple.MenuBarAgent",
        "com.apple.controlcenter",
        "com.apple.systemuiserver",
        "com.apple.screencaptureui",
        "com.apple.TextInputMenuAgent",
    ]

    // Keep every known MBSystemItemIdentifier on the macOS 27.2 allowlist.
    private static let systemItems = (0...15).map { NSNumber(value: $0) }
    private static let runtime = Runtime.load()

    private var restriction: Restriction?

    var unavailableReason: String? {
        Self.runtime == nil ? Failure.unavailable.errorDescription : nil
    }

    var isActive: Bool {
        guard let restriction else { return false }
        return restriction.activation == nil
    }

    func apply(hiddenBundleIDs: Set<String>, hiddenSystemItems: Set<SystemMenuItem>) async throws {
        try Task.checkCancellation()
        var protectedOwners = Self.protectedSystemOwners
        if let ownBundleID = Bundle.main.bundleIdentifier {
            protectedOwners.insert(ownBundleID)
        }

        let hiddenOwners = hiddenBundleIDs.subtracting(protectedOwners)
        showAll()
        guard !hiddenOwners.isEmpty || !hiddenSystemItems.isEmpty else { return }

        guard let runtime = Self.runtime else { throw Failure.unavailable }

        // Include running helpers we did not discover through Accessibility.
        let runningOwners = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        let visibleOwners = runningOwners.union(protectedOwners).subtracting(hiddenOwners)
        let hiddenSystemIDs = Set(hiddenSystemItems.map(\.visibilityIdentifier))
        let visibleSystemItems = Self.systemItems.filter { !hiddenSystemIDs.contains($0.intValue) }
        guard let configuration = runtime.configuration.init(
            allowedSystemItems: visibleSystemItems,
            allowedBundleIdentifiers: visibleOwners.sorted()
        ), let assertion = runtime.assertion.init() else {
            throw Failure.unavailable
        }

        let id = UUID()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (activation: CheckedContinuation<Void, any Error>) in
                restriction = Restriction(id: id, assertion: assertion, activation: activation)
                assertion.activate(withConfiguration: configuration) { [weak self] error in
                    let completion = error.map { Failure.activation($0.localizedDescription) }
                    DispatchQueue.main.async {
                        self?.finishActivation(id: id, failure: completion)
                    }
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + .seconds(3)) { [weak self] in
                    self?.finishActivation(id: id, failure: .timeout)
                }
            }
        } onCancel: { [weak self] in
            Task { @MainActor in
                if self?.restriction?.id == id {
                    self?.showAll()
                }
            }
        }
    }

    func showAll() {
        guard let previous = restriction else { return }
        restriction = nil
        previous.assertion.invalidate()
        previous.activation?.resume(throwing: CancellationError())
    }

    private func finishActivation(id: UUID, failure: Failure?) {
        guard let current = restriction, current.id == id, let activation = current.activation else { return }
        if let failure {
            restriction = nil
            current.assertion.invalidate()
            activation.resume(throwing: failure)
        } else {
            restriction?.activation = nil
            activation.resume()
        }
    }
}
