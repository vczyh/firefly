import Foundation
import IOKit.pwr_mgt

public protocol PowerAssertionControlling: AnyObject {
    func activate(allowDisplaySleep: Bool) throws
    func release()
}

public final class PowerAssertionController: PowerAssertionControlling {
    public var currentAssertionTypes: [String] { assertions.map(\.type) }
    private var assertions: [(type: String, id: IOPMAssertionID)] = []
    private let create: (String) throws -> IOPMAssertionID
    private let relinquish: (IOPMAssertionID) -> Void

    public convenience init() {
        self.init(create: { type in
            var next: IOPMAssertionID = 0
            let status = IOPMAssertionCreateWithName(type as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                                     "Firefly active session" as CFString, &next)
            guard status == kIOReturnSuccess else { throw NSError(domain: "Firefly.Power", code: Int(status)) }
            return next
        }, relinquish: { IOPMAssertionRelease($0) })
    }

    init(create: @escaping (String) throws -> IOPMAssertionID, relinquish: @escaping (IOPMAssertionID) -> Void) {
        self.create = create
        self.relinquish = relinquish
    }

    public func activate(allowDisplaySleep: Bool) throws {
        let desired = allowDisplaySleep
            ? [kIOPMAssertionTypePreventUserIdleSystemSleep, kIOPMAssertionTypePreventSystemSleep]
            : [kIOPMAssertionTypePreventUserIdleSystemSleep, kIOPMAssertionTypePreventSystemSleep, kIOPMAssertionTypePreventUserIdleDisplaySleep]
        var created: [(type: String, id: IOPMAssertionID)] = []
        do {
            for type in desired where !assertions.contains(where: { $0.type == type }) {
                created.append((type, try create(type)))
            }
        } catch {
            for assertion in created { relinquish(assertion.id) }
            throw error
        }
        let retained = assertions.filter { desired.contains($0.type) }
        let obsolete = assertions.filter { !desired.contains($0.type) }
        assertions = retained + created
        for assertion in obsolete { relinquish(assertion.id) }
    }

    public func release() {
        let active = assertions
        assertions.removeAll()
        for assertion in active { relinquish(assertion.id) }
    }

    deinit { release() }
}
